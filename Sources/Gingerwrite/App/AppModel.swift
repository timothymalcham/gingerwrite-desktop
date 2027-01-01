import AppKit
import Combine
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    let store: LibraryStore
    let editor: SaveCoordinator
    @Published private(set) var library = Library()
    @Published private(set) var novelID: String?
    @Published var errorMessage: String?
    @Published var busy = false
    @Published var focusMode = false
    @Published var newNovelPresented = false
    @Published private(set) var now = Date()
    @Published private(set) var ready = false
    enum Selection: Equatable {
        case current
        case resume
        case first
        case novel(String)
        case chapter(String)
    }
    private var pendingSelection: Selection = .resume
    private let preferences: UserDefaults
    private let locationKey: String
    private var locations: WritingLocations
    private(set) var initialSelection = NSRange(location: 0, length: 0)
    var canEdit: Bool { ready && !busy }
    private var refreshGeneration = 0
    private var refreshTask: Task<Void, Never>?
    private var backupTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init(url: URL? = nil, preferences: UserDefaults = .standard) {
        let libraryURL =
            url
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Gingerwrite/Library.sqlite")
        self.preferences = preferences
        locationKey = "writingLocations." + libraryURL.standardizedFileURL.path
        locations =
            preferences.data(forKey: locationKey)
            .flatMap { try? JSONDecoder().decode(WritingLocations.self, from: $0) } ?? WritingLocations()
        store = LibraryStore(url: libraryURL)
        editor = SaveCoordinator(store: store)
        editor.committed = { [weak self] chapter in
            guard let self else { return }
            if let index = library.chapters.firstIndex(where: { $0.id == chapter.id }) {
                let delta = chapter.wordCount - library.chapters[index].wordCount
                let previousChapterToday = library.chapterProgress[chapter.id, default: 0]
                let updatedChapterToday = max(0, previousChapterToday + delta)
                let appliedDelta = updatedChapterToday - previousChapterToday
                library.chapters[index] = chapter.summary
                library.chapterProgress[chapter.id] = updatedChapterToday
                if let novelID {
                    library.progress[novelID, default: 0] = max(
                        0, library.progress[novelID, default: 0] + appliedDelta)
                }
            }
            refreshGeneration += 1
            Task { await self.refresh() }
        }
        observers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in await self?.refresh() }
            })
        observers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in _ = await self?.editor.flush() }
            })
    }
    var novel: Novel? { library.novels.first { $0.id == novelID } }
    var acts: [Act] { library.acts.filter { $0.novelID == novelID }.sorted { $0.position < $1.position } }

    func chapters(in act: Act) -> [ChapterSummary] {
        library.chapters.filter { $0.actID == act.id }.sorted { $0.position < $1.position }
    }
    var total: Int {
        let ids = Set(acts.map(\.id))
        let saved = library.chapters.filter { ids.contains($0.actID) }.reduce(0) { $0 + $1.wordCount }
        return saved + (editor.chapter.map { editor.liveCount - $0.wordCount } ?? 0)
    }

    func start() async {
        guard refreshTask == nil else { return }
        busy = true
        do {
            try await reconcile()
            try await store.automaticBackup()
        } catch { errorMessage = error.localizedDescription }
        busy = false
        refreshTask = Task {
            while !Task.isCancelled {
                // Wake at the selected novel's midnight, with a minute cap for clock changes.
                let calendar = GoalCalculator.calendar(
                    timeZone: novel?.timeZone ?? TimeZone.current.identifier)
                let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
                try? await Task.sleep(for: .seconds(max(1, min(60, midnight.timeIntervalSinceNow))))
                if !Task.isCancelled { await refresh() }
            }
        }
        backupTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(900))
                guard !Task.isCancelled else { return }
                do { try await store.automaticBackup() } catch {
                    errorMessage = "Automatic backup failed: \(error.localizedDescription)"
                }
            }
        }
    }

    func refresh() async {
        guard ready, !busy else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        do {
            let date = Date()
            let updatedLibrary = try await store.load(now: date)
            guard generation == refreshGeneration, ready, !busy else { return }
            now = date
            library = updatedLibrary
        } catch { errorMessage = error.localizedDescription }
    }
    // A required snapshot is never superseded by background refresh. Resolve all
    // fallible reads before publishing the library, selection, and editor session.
    private func reconcile() async throws {
        let date = Date()
        let updatedLibrary = try await store.load(now: date)
        var selectedNovelID = novelID
        var selectedChapterID = editor.chapter?.id
        switch pendingSelection {
        case .current: break
        case .resume:
            selectedNovelID = locations.lastNovelID
            selectedChapterID = selectedNovelID.flatMap { locations.novels[$0]?.chapterID }
        case .first:
            selectedNovelID = nil
            selectedChapterID = nil
        case .novel(let id):
            selectedNovelID = id
            selectedChapterID = locations.novels[id]?.chapterID
        case .chapter(let id):
            selectedChapterID = id
            if let actID = updatedLibrary.chapters.first(where: { $0.id == id })?.actID {
                selectedNovelID = updatedLibrary.acts.first(where: { $0.id == actID })?.novelID
            }
        }
        if !updatedLibrary.novels.contains(where: { $0.id == selectedNovelID }) {
            selectedNovelID = updatedLibrary.novels.first?.id
        }
        let acts = updatedLibrary.acts.filter { $0.novelID == selectedNovelID }.sorted {
            $0.position < $1.position
        }
        let chapters = acts.flatMap { act in
            updatedLibrary.chapters.filter { $0.actID == act.id }.sorted { $0.position < $1.position }
        }
        let summary =
            chapters.first { $0.id == selectedChapterID }
            ?? chapters.first
        let replaceEditor =
            pendingSelection == .first || !ready || summary?.id != editor.chapter?.id
            || summary?.revision != editor.chapter?.revision
        let document: Chapter?
        if replaceEditor, let summary {
            document = try await store.loadChapter(id: summary.id)
        } else {
            document = nil
        }
        library = updatedLibrary
        novelID = selectedNovelID
        now = date
        if replaceEditor {
            let savedLocation = selectedNovelID.flatMap { locations.novels[$0] }
            initialSelection =
                savedLocation?.chapterID == document?.id
                ? savedLocation?.selection(in: document?.body ?? "") ?? NSRange(location: 0, length: 0)
                : NSRange(location: 0, length: 0)
            editor.open(document)
        }
        ready = true
        pendingSelection = .current
        locations.lastNovelID = novelID
        if replaceEditor, let novelID {
            locations.novels[novelID] = WritingLocation(
                chapterID: editor.chapter?.id, offset: initialSelection.location,
                length: initialSelection.length)
        }
        persistLocations()
    }

    func rememberSelection(_ range: NSRange, sessionID: UUID) {
        guard ready, editor.sessionID == sessionID, let novelID, let chapter = editor.chapter else { return }
        locations.lastNovelID = novelID
        locations.novels[novelID] = WritingLocation(
            chapterID: chapter.id, offset: range.location, length: range.length)
        persistLocations()
    }

    private func persistLocations() {
        if let data = try? JSONEncoder().encode(locations) {
            preferences.set(data, forKey: locationKey)
        }
    }

    func reloadLibrary() async {
        guard !busy else { return }
        busy = true
        refreshGeneration += 1
        defer { busy = false }
        guard await editor.flush() else {
            errorMessage = editor.errorMessage ?? editor.status
            return
        }
        do {
            try await reconcile()
            errorMessage = nil
        } catch {
            ready = false
            errorMessage = error.localizedDescription
        }
    }
    // Saving and reporting an operation error does not invalidate the library.
    func withSavedEditor(_ action: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        refreshGeneration += 1
        Task {
            defer { busy = false }
            guard await editor.flush() else {
                errorMessage = editor.errorMessage ?? editor.status
                return
            }
            do { try await action() } catch { errorMessage = error.localizedDescription }
        }
    }

    func run(_ action: @escaping () async throws -> Selection) {
        withSavedEditor { [self] in
            do {
                pendingSelection = try await action()
                try await reconcile()
            } catch {
                ready = false
                throw error
            }
        }
    }

    func selectNovel(_ id: String) {
        guard ready else { return }
        run { .novel(id) }
    }

    func selectChapter(_ chapter: ChapterSummary) {
        guard ready, chapter.id != editor.chapter?.id else { return }
        run { .chapter(chapter.id) }
    }

    func adjacentChapter(_ direction: Int) {
        let orderedChapters = acts.flatMap { chapters(in: $0) }
        guard let current = orderedChapters.firstIndex(where: { $0.id == editor.chapter?.id }),
            orderedChapters.indices.contains(current + direction)
        else { return }
        selectChapter(orderedChapters[current + direction])
    }

    func presentNewNovel() {
        guard canEdit else { return }
        newNovelPresented = true
    }

    func newNovel(title: String, document: ImportedDocument? = nil) {
        guard ready else { return }
        run { [self] in .novel(try await store.createNovel(title: title, document: document)) }
    }

    func addChapter(_ act: Act) {
        guard ready else { return }
        run { [self] in .chapter(try await store.addChapter(actID: act.id)) }
    }

    func delete(_ entity: LibraryStore.Entity, id: String) {
        guard ready else { return }
        run { [self] in
            try await store.delete(entity, id: id, includingChapters: true)
            return .current
        }
    }

    func reorder(_ entity: LibraryStore.Entity, id: String, parentID: String, direction: Int) {
        guard ready else { return }
        run { [self] in
            var ids =
                entity == .acts
                ? acts.map(\.id)
                : library.chapters.filter { $0.actID == parentID }.sorted { $0.position < $1.position }.map(
                    \.id)
            guard let index = ids.firstIndex(of: id), ids.indices.contains(index + direction) else {
                return .current
            }
            ids.swapAt(index, index + direction)
            try await store.reorder(entity, parentID: parentID, ids: ids)
            return .current
        }
    }

    func exportBuffer() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Unsaved chapter.txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do { try editor.body.write(to: url, atomically: true, encoding: .utf8) } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func exportNovel() {
        guard let novel else { return }
        exportNovel(id: novel.id, title: novel.title)
    }

    func exportNovel(id: String, title: String) {
        withSavedEditor { [self] in
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "\(title).txt"
            panel.allowedContentTypes = [.plainText]
            if panel.runModal() == .OK, let url = panel.url {
                let text = try await store.exportNovel(id: id)
                try text.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    func backup() {
        withSavedEditor { [self] in
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Gingerwrite-\(Int(Date().timeIntervalSince1970)).sqlite"
            if panel.runModal() == .OK, let url = panel.url { try await store.backup(to: url) }
        }
    }

    func restore() {
        run { [self] in
            let panel = NSOpenPanel()
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            guard panel.runModal() == .OK, let url = panel.url else { return .current }
            let alert = NSAlert()
            alert.messageText = "Restore this library backup?"
            alert.informativeText =
                "This replaces the entire library. A verified copy of the current library will be preserved before restoration."
            alert.addButton(withTitle: "Restore")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return .current }
            try await store.restore(from: url)
            return .first
        }
    }
}

// UI state stays outside the authoritative manuscript database and its backups.
private struct WritingLocations: Codable {
    var lastNovelID: String?
    var novels: [String: WritingLocation] = [:]
}

private struct WritingLocation: Codable {
    var chapterID: String?
    var offset: Int
    var length: Int

    func selection(in body: String) -> NSRange {
        let count = (body as NSString).length
        let start = min(max(0, offset), count)
        return NSRange(location: start, length: min(max(0, length), count - start))
    }
}
