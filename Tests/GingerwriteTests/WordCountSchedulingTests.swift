import XCTest

@testable import Gingerwrite

// Hold each computation at an explicit suspension point so coalescing and stale
// results can be tested without depending on document size or CPU speed.
private actor ControlledCounter {
    private(set) var requests: [String] = []
    private var continuation: CheckedContinuation<Int, Never>?

    func count(_ text: String) async -> Int {
        requests.append(text)
        return await withCheckedContinuation { continuation = $0 }
    }

    func complete(with count: Int) {
        let pending = continuation
        continuation = nil
        pending?.resume(returning: count)
    }
}

@MainActor
final class WordCountSchedulingTests: XCTestCase {
    private func waitUntil(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !(await condition()), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        let satisfied = await condition()
        XCTAssertTrue(satisfied, "Word-count worker did not reach the expected state")
    }

    func testBurstsCountOnlyTheLatestPendingGeneration() async throws {
        let counter = ControlledCounter()
        let store = LibraryStore(
            url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let editor = SaveCoordinator(store: store, countWords: { await counter.count($0) })
        // All edits happen before the worker gets a main-actor turn.
        for index in 0..<100 { editor.edit("first burst \(index)") }
        try await waitUntil { await counter.requests.count == 1 }
        let first = await counter.requests
        XCTAssertEqual(first, ["first burst 99"])
        for index in 0..<100 { editor.edit("second burst \(index)") }
        let duringCount = await counter.requests
        XCTAssertEqual(duringCount, first, "Only one computation may be in flight")
        await counter.complete(with: 999)
        try await waitUntil { await counter.requests.count == 2 }
        XCTAssertEqual(editor.liveCount, 0, "The superseded result must not be published")
        let requests = await counter.requests
        XCTAssertEqual(requests, ["first burst 99", "second burst 99"])
        await counter.complete(with: 3)
        try await waitUntil { editor.liveCount == 3 }
    }

    func testChapterSwitchDropsQueuedCountsAndRejectsOldResults() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await store.createNovel(title: "N")
        let first = try await store.loadChapter(id: store.load().chapters[0].id)
        let nextID = try await store.addChapter(actID: first.summary.actID)
        let next = try await store.save(chapterID: nextID, body: "next chapter", expectedRevision: 0)
        let counter = ControlledCounter()
        let editor = SaveCoordinator(store: store, countWords: { await counter.count($0) })
        editor.open(first)
        editor.edit("old chapter")
        try await waitUntil { await counter.requests.count == 1 }
        editor.edit("obsolete queued text")
        let saved = await editor.flush()
        XCTAssertTrue(saved)
        editor.open(next)
        editor.edit("latest chapter text")
        await counter.complete(with: 999)
        try await waitUntil { await counter.requests.count == 2 }
        XCTAssertEqual(editor.liveCount, 2, "Opening a chapter invalidates counts from the previous session")
        let requests = await counter.requests
        XCTAssertEqual(requests, ["old chapter", "latest chapter text"])
        await counter.complete(with: 3)
        try await waitUntil { editor.liveCount == 3 }
        _ = await editor.flush()
    }
}
