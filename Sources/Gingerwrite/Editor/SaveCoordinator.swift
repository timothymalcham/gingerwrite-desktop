import Combine
import Foundation

@MainActor
final class SaveCoordinator: ObservableObject {
    @Published private(set) var chapter: Chapter?
    @Published private(set) var body = ""
    @Published private(set) var liveCount = 0
    @Published private(set) var status = "Saved"
    @Published private(set) var errorMessage: String?
    private(set) var generation = 0
    @Published private(set) var sessionID = UUID()
    private var composing = false
    private var debounce: Task<Void, Never>?
    private var maximum: Task<Void, Never>?
    private var countTask: Task<Void, Never>?
    private var pendingCount: (text: String, generation: Int)?
    private let countWords: @Sendable (String) async -> Int
    private var flushTask: Task<Bool, Never>?
    let store: LibraryStore
    var committed: ((Chapter) -> Void)?

    init(
        store: LibraryStore,
        countWords: @escaping @Sendable (String) async -> Int = { text in
            await Task.detached(priority: .userInitiated) { WordCounter.count(text) }.value
        }
    ) {
        self.store = store
        self.countWords = countWords
    }
    var isDirty: Bool { chapter.map { !TextIdentity.equal($0.body, body) } ?? false }

    func open(_ chapter: Chapter?) {
        precondition(!isDirty, "Flush the current chapter before switching")
        debounce?.cancel()
        maximum?.cancel()
        debounce = nil
        maximum = nil
        pendingCount = nil
        self.chapter = chapter
        body = chapter?.body ?? ""
        liveCount = chapter?.wordCount ?? 0
        sessionID = UUID()
        generation += 1
        composing = false
        status = "Saved"
        errorMessage = nil
    }

    func edit(_ text: String, composing: Bool = false) {
        body = text
        self.composing = composing
        generation += 1
        status = isDirty ? "Unsaved" : "Saved"
        pendingCount = (text, generation)
        startCounting()
        schedule()
    }

    private func startCounting() {
        guard countTask == nil else { return }
        countTask = Task {
            defer { countTask = nil }
            // Keep at most one in-flight count and the latest pending snapshot.
            // Opening another chapter drops pending work and invalidates the result.
            while let request = pendingCount {
                pendingCount = nil
                let count = await countWords(request.text)
                if request.generation == generation { liveCount = count }
            }
        }
    }

    func setComposition(_ value: Bool) {
        composing = value
        if !value { schedule() }
    }

    private func schedule() {
        debounce?.cancel()
        guard isDirty, !composing else { return }
        debounce = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            _ = await flush()
        }
        if maximum == nil {
            maximum = Task {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                _ = await flush()
            }
        }
    }
    @discardableResult func flush() async -> Bool {
        if let flushTask { return await flushTask.value }
        let task = Task { [self] in
            defer { flushTask = nil }
            return await commitPendingEdits()
        }
        flushTask = task
        return await task.value
    }

    private func commitPendingEdits() async -> Bool {
        // Retire expired timers even when composition defers this save, so ending
        // composition can schedule a fresh maximum interval.
        debounce?.cancel()
        maximum?.cancel()
        debounce = nil
        maximum = nil
        guard !composing else {
            status = "Finish text composition to save"
            return false
        }
        while isDirty, let chapter {
            let text = body
            status = "Saving…"
            do {
                let saved = try await store.save(
                    chapterID: chapter.id, body: text, expectedRevision: chapter.revision)
                self.chapter = saved
                errorMessage = nil
                if TextIdentity.equal(body, saved.body) { liveCount = saved.wordCount }
                committed?(saved)
            } catch {
                errorMessage = error.localizedDescription
                status = "Save failed — text retained"
                return false
            }
            if composing { return false }
        }
        status = "Saved"
        return true
    }
}
