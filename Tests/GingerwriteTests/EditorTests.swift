import AppKit
import XCTest

@testable import Gingerwrite

@MainActor
final class EditorTests: XCTestCase {
    func testTextChangesReportFocusActivity() {
        var activityCount = 0
        var changedBody = ""
        let editor = NativeEditor(
            chapterID: "chapter", initialBody: "", size: 17, spelling: true, correction: false,
            isEditable: true, focusMode: true, exitFocusMode: {},
            focusActivity: { activityCount += 1 },
            changed: { body, _ in changedBody = body }, compositionChanged: { _ in })
        let coordinator = NativeEditor.Coordinator(editor)
        let textView = NSTextView()
        textView.string = "Typing resumes"

        coordinator.textDidChange(
            Notification(name: NSText.didChangeNotification, object: textView))

        XCTAssertEqual(activityCount, 1)
        XCTAssertEqual(changedBody, "Typing resumes")
    }

    func testNativeEditingUndoSelectionCompositionAndTextKit() throws {
        FontRegistration.register()
        XCTAssertNotNil(NSFont(name: "DMMono-Regular", size: 17))
        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        EditorConfiguration.apply(to: textView, size: 17, spelling: true, correction: false)
        XCTAssertNotNil(textView.textLayoutManager)
        XCTAssertEqual(textView.writingToolsBehavior, .none)
        XCTAssertEqual(textView.inlinePredictionType, .no)
        XCTAssertFalse(textView.isAutomaticSpellingCorrectionEnabled)
        XCTAssertFalse(textView.isGrammarCheckingEnabled)
        XCTAssertFalse(textView.isRichText)
        textView.string = "cafe\u{301} 🌙 مرحبا"
        let initial = textView.string
        let insertionOffset = (initial as NSString).length
        textView.setSelectedRange(NSRange(location: insertionOffset, length: 0))
        textView.undoManager?.beginUndoGrouping()
        textView.insertText(" new", replacementRange: NSRange(location: insertionOffset, length: 0))
        textView.undoManager?.endUndoGrouping()
        XCTAssertEqual(textView.string, initial + " new")
        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, initial)
        textView.undoManager?.redo()
        XCTAssertEqual(textView.string, initial + " new")
        let otherTextView = ManuscriptTextView(usingTextLayoutManager: true)
        otherTextView.string = "Other chapter"
        XCTAssertFalse(otherTextView.undoManager?.canUndo ?? true)
        XCTAssertFalse(otherTextView.undoManager === textView.undoManager)
        textView.setSelectedRange(NSRange(location: 0, length: 5))
        let selection = textView.selectedRange()
        EditorConfiguration.apply(to: textView, size: 20, spelling: true, correction: false)
        XCTAssertEqual(textView.selectedRange(), selection)
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        textView.setMarkedText(
            "に", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(textView.hasMarkedText())
        textView.unmarkText()
        XCTAssertFalse(textView.hasMarkedText())
        XCTAssertNotNil(textView.textLayoutManager, "Do not fall back to TextKit 1")
    }

    func testSaveFailureRetainsBufferThenRetryAndSwitch() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await store.createNovel(title: "N")
        let chapter = try await store.load().chapters[0]
        let coordinator = SaveCoordinator(store: store)
        coordinator.open(try await store.loadChapter(id: chapter.id))
        try await store.perform { try $0.execute("PRAGMA query_only = ON") }
        coordinator.edit("precious unsaved text")
        let failed = await coordinator.flush()
        XCTAssertFalse(failed)
        XCTAssertEqual(coordinator.body, "precious unsaved text")
        XCTAssertTrue(coordinator.isDirty)
        XCTAssertNotNil(coordinator.errorMessage)
        try await store.perform { try $0.execute("PRAGMA query_only = OFF") }
        let saved = await coordinator.flush()
        XCTAssertTrue(saved)
        XCTAssertFalse(coordinator.isDirty)
        XCTAssertEqual(coordinator.chapter?.revision, 1)
        coordinator.open(nil)
        XCTAssertEqual(coordinator.body, "")
        let reloaded = try await store.loadChapter(id: chapter.id)
        XCTAssertEqual(reloaded.body, "precious unsaved text")
    }

    func testCompositionAndConcurrentFlush() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await store.createNovel(title: "N")
        let coordinator = SaveCoordinator(store: store)
        coordinator.open(try await store.loadChapter(id: store.load().chapters[0].id))
        coordinator.edit("composition", composing: true)
        let deferred = await coordinator.flush()
        XCTAssertFalse(deferred)
        XCTAssertEqual(coordinator.chapter?.revision, 0)
        coordinator.setComposition(false)
        coordinator.edit("first")
        async let first = coordinator.flush()
        async let second = coordinator.flush()
        let results = await [first, second]
        XCTAssertTrue(results.allSatisfy { $0 })
        XCTAssertFalse(coordinator.isDirty)
    }

    func testAutosaveDebounceAndContinuousTypingMaximum() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await store.createNovel(title: "N")
        let coordinator = SaveCoordinator(store: store)
        coordinator.open(try await store.loadChapter(id: store.load().chapters[0].id))
        coordinator.edit("debounced")
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertFalse(coordinator.isDirty)
        for index in 0..<12 {
            coordinator.edit("typing \(index)")
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertGreaterThanOrEqual(coordinator.chapter?.revision ?? 0, 2)
        _ = await coordinator.flush()
    }

    func testMaximumAutosaveResumesAfterProlongedComposition() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await store.createNovel(title: "N")
        let coordinator = SaveCoordinator(store: store)
        let chapter = try await store.loadChapter(id: store.load().chapters[0].id)
        coordinator.open(chapter)
        coordinator.edit("start")
        coordinator.edit("composing", composing: true)
        try await Task.sleep(for: .milliseconds(2300))
        XCTAssertEqual(coordinator.chapter?.revision, 0, "Marked input must not be committed")
        coordinator.setComposition(false)
        for index in 0..<16 {
            coordinator.edit("committed typing \(index)")
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertGreaterThanOrEqual(
            coordinator.chapter?.revision ?? 0, 1, "Continuous typing must resume maximum-interval saves")
        let persisted = try await store.loadChapter(id: chapter.id)
        XCTAssertTrue(persisted.body.hasPrefix("committed typing"))
        _ = await coordinator.flush()
    }

    func testEditorPerformanceAndCandidateHighlight() throws {
        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        EditorConfiguration.apply(to: textView, size: 17, spelling: true, correction: false)
        textView.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        textView.textContainer?.containerSize = NSSize(width: 736, height: CGFloat.greatestFiniteMagnitude)
        let fixture = String(repeating: "The river carried the light.\n", count: 10000)
        var chapterSwitchDurations: [Double] = []
        var editDurations: [Double] = []
        for _ in 0..<20 {
            var start = ProcessInfo.processInfo.systemUptime
            textView.string = fixture
            textView.textLayoutManager?.ensureLayout(for: textView.textLayoutManager!.documentRange)
            chapterSwitchDurations.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            start = ProcessInfo.processInfo.systemUptime
            textView.insertText("a", replacementRange: NSRange(location: 0, length: 0))
            textView.displayIfNeeded()
            editDurations.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
        }
        // TextKit 2 rendering attributes decorate without changing canonical text.
        let manager = try XCTUnwrap(textView.textLayoutManager)
        let start = manager.documentRange.location
        if let highlightEnd = manager.location(start, offsetBy: 3),
            let range = NSTextRange(location: start, end: highlightEnd)
        {
            manager.setRenderingAttributes([.backgroundColor: NSColor.yellow], for: range)
            XCTAssertTrue(textView.string.hasPrefix("aThe"))
        }
        print(
            "PERFORMANCE native 50k chapter full layout p95: \(chapterSwitchDurations.sorted()[18]) ms; edit/display p95: \(editDurations.sorted()[18]) ms"
        )
        XCTAssertNotNil(textView.textLayoutManager)
    }
}
