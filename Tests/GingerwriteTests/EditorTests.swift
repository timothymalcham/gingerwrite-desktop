import AppKit
import XCTest

@testable import Gingerwrite

@MainActor
final class EditorTests: XCTestCase {
    func testSelectionChangesReportUTF16LocationWithoutRecordingComposition() {
        var selections: [NSRange] = []
        let editor = NativeEditor(
            chapterID: "chapter", chapterTitle: "Chapter", initialBody: "", size: 17,
            spelling: false, correction: false, isEditable: true, focusMode: false,
            exitFocusMode: {}, focusActivity: {}, changed: { _, _ in }, compositionChanged: { _ in },
            selectionChanged: { selections.append($0) })
        let coordinator = NativeEditor.Coordinator(editor)
        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        textView.string = "🌙\nNext paragraph"
        textView.setSelectedRange(NSRange(location: 3, length: 4))
        let notification = Notification(name: NSTextView.didChangeSelectionNotification, object: textView)
        coordinator.textViewDidChangeSelection(notification)
        XCTAssertEqual(selections, [NSRange(location: 3, length: 4)])
        textView.setMarkedText(
            "に", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: textView.selectedRange())
        coordinator.textViewDidChangeSelection(notification)
        XCTAssertEqual(selections.count, 1)
    }

    func testTextChangesReportFocusActivity() {
        var activityCount = 0
        var changedBody = ""
        let editor = NativeEditor(
            chapterID: "chapter", chapterTitle: "Chapter", initialBody: "", size: 17, spelling: true,
            correction: false,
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
        for fontName in FontRegistration.bundledFonts {
            XCTAssertNotNil(NSFont(name: fontName, size: 18), "Missing bundled font \(fontName)")
        }
        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        EditorConfiguration.apply(to: textView, size: 17, spelling: true, correction: false)
        XCTAssertNotNil(textView.textLayoutManager)
        XCTAssertEqual(textView.writingToolsBehavior, .none)
        XCTAssertEqual(textView.inlinePredictionType, .no)
        XCTAssertFalse(textView.isAutomaticSpellingCorrectionEnabled)
        XCTAssertFalse(textView.isGrammarCheckingEnabled)
        XCTAssertTrue(textView.isRichText)
        XCTAssertFalse(textView.usesFontPanel)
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

    func testWindowUndoAndRedoRouteToActiveManuscriptChapter() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(url: folder.appendingPathComponent("Library.sqlite"))
        let coordinator = WindowCloseGuard.Coordinator(model: model)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled],
            backing: .buffered, defer: false)
        coordinator.attach(window)

        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        EditorConfiguration.apply(to: textView, size: 18, spelling: false, correction: false)
        window.contentView?.addSubview(textView)
        window.makeFirstResponder(textView)

        XCTAssertTrue(window.undoManager === textView.undoManager)
        let undoItem = NSMenuItem(
            title: "Undo", action: #selector(ManuscriptTextView.undo(_:)), keyEquivalent: "z")
        let redoItem = NSMenuItem(
            title: "Redo", action: #selector(ManuscriptTextView.redo(_:)), keyEquivalent: "Z")
        XCTAssertFalse(textView.validateUserInterfaceItem(undoItem))
        XCTAssertFalse(textView.validateUserInterfaceItem(redoItem))

        textView.undoManager?.beginUndoGrouping()
        textView.insertText("First draft line.", replacementRange: NSRange(location: 0, length: 0))
        textView.undoManager?.endUndoGrouping()
        XCTAssertEqual(textView.string, "First draft line.")
        XCTAssertTrue(textView.validateUserInterfaceItem(undoItem))
        XCTAssertTrue(window.undoManager?.canUndo == true)

        textView.undo(nil)
        XCTAssertEqual(textView.string, "")
        XCTAssertFalse(textView.validateUserInterfaceItem(undoItem))
        XCTAssertTrue(textView.validateUserInterfaceItem(redoItem))

        textView.redo(nil)
        XCTAssertEqual(textView.string, "First draft line.")
        XCTAssertTrue(textView.validateUserInterfaceItem(undoItem))
        XCTAssertFalse(textView.validateUserInterfaceItem(redoItem))
    }

    func testEditorTypographyUsesReadableDefaults() throws {
        FontRegistration.register()
        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        EditorConfiguration.apply(
            to: textView, size: EditorTypography.defaultPointSize, spelling: true,
            correction: false)

        let font = try XCTUnwrap(textView.font)
        XCTAssertEqual(font.pointSize, CGFloat(EditorTypography.defaultPointSize))
        let paragraph = try XCTUnwrap(textView.defaultParagraphStyle)
        XCTAssertEqual(paragraph.alignment, .left)
        XCTAssertEqual(paragraph.lineHeightMultiple, 0, accuracy: 0.001)
        XCTAssertEqual(
            paragraph.lineSpacing,
            EditorTypography.lineSpacing(size: EditorTypography.defaultPointSize),
            accuracy: 0.001)
        XCTAssertEqual(
            paragraph.firstLineHeadIndent,
            EditorTypography.defaultPointSize * EditorTypography.firstLineIndentInEms,
            accuracy: 0.001)
        XCTAssertEqual(paragraph.paragraphSpacing, 0)
        XCTAssertEqual(paragraph.paragraphSpacingBefore, 0)
        XCTAssertEqual((textView.typingAttributes[.kern] as? NSNumber)?.doubleValue, 0)

        textView.string = "Sample line"
        let manager = try XCTUnwrap(textView.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        var caretHeight: CGFloat?
        if let end = manager.location(manager.documentRange.location, offsetBy: textView.string.count) {
            manager.enumerateTextSegments(in: NSTextRange(location: end), type: .selection, options: []) {
                _, frame, _, _ in
                caretHeight = frame.height
                return false
            }
        }
        XCTAssertEqual(
            try XCTUnwrap(caretHeight),
            NSLayoutManager().defaultLineHeight(for: font),
            accuracy: 1.0)

        let inset = EditorTypography.horizontalInset(focusMode: false)
        let contentWidth =
            EditorTypography.maximumEditorWidth(
                size: EditorTypography.defaultPointSize, focusMode: false) - (inset * 2)
        let characterCount =
            contentWidth / EditorTypography.averageCharacterWidth(size: EditorTypography.defaultPointSize)
        XCTAssertEqual(
            characterCount, CGFloat(EditorTypography.maximumCharactersPerLine), accuracy: 0.001)
        XCTAssertEqual(characterCount, 80, accuracy: 0.001)
        XCTAssertEqual(EditorTypography.topInset(focusMode: false), 64)
        XCTAssertEqual(EditorTypography.topInset(focusMode: true), 80)
    }

    func testReturnCreatesIndentedParagraphWithoutChangingBodyOrUndo() throws {
        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        EditorConfiguration.apply(to: textView, size: 17, spelling: false, correction: false)
        textView.string = "Opening paragraph."
        let original = textView.string
        textView.setSelectedRange(NSRange(location: (original as NSString).length, length: 0))
        textView.undoManager?.beginUndoGrouping()
        textView.insertNewline(nil)
        textView.insertText("Next paragraph.", replacementRange: textView.selectedRange())
        textView.undoManager?.endUndoGrouping()
        XCTAssertEqual(textView.string, original + "\nNext paragraph.")
        let paragraph = try XCTUnwrap(
            textView.textStorage?.attribute(
                .paragraphStyle, at: (original as NSString).length + 1,
                effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(paragraph.firstLineHeadIndent, 17 * EditorTypography.firstLineIndentInEms)
        XCTAssertEqual(paragraph.paragraphSpacing, 0)
        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, original)
        textView.undoManager?.redo()
        XCTAssertEqual(textView.string, original + "\nNext paragraph.")
    }

    func testParagraphCountRecognizesSingleReturnsAndIgnoresBlankLines() {
        XCTAssertEqual(
            ChapterAnalysis.statistics(for: "First.\nSecond.\n\nThird.\r\nFourth.", words: 4).paragraphs, 4)
    }

    func testHeadingResizesAndRenamesWithoutEditingManuscript() {
        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 760, height: 600)
        EditorConfiguration.apply(to: textView, size: 17, spelling: false, correction: false)
        textView.string = "Body stays unchanged.\n\nIntentional blank line."
        let body = textView.string
        textView.setSelectedRange(NSRange(location: 4, length: 5))
        textView.configureHeading(title: "Three Hunters", size: 17, focusMode: false)
        XCTAssertEqual(textView.chapterHeading.alignment, .center)
        XCTAssertGreaterThan(textView.chapterHeading.font!.pointSize, 17)
        XCTAssertGreaterThan(textView.textContainerInset.height, textView.chapterHeading.frame.maxY)
        let originalHeight = textView.chapterHeading.frame.height
        textView.frame.size.width = 300
        textView.configureHeading(
            title: String(repeating: "Long chapter title ", count: 5), size: 20, focusMode: true)
        XCTAssertGreaterThan(textView.chapterHeading.frame.height, originalHeight)
        XCTAssertGreaterThan(textView.textContainerInset.height, textView.chapterHeading.frame.maxY)
        XCTAssertEqual(textView.string, body)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 5))
        XCTAssertFalse(textView.undoManager?.canUndo ?? true)
        XCTAssertNotNil(textView.textLayoutManager)
    }

    func testOpeningParagraphAndDropCapSurviveSplitUndoAndSizeChanges() throws {
        let view = ManuscriptTextView(usingTextLayoutManager: true)
        view.frame = NSRect(x: 0, y: 0, width: 760, height: 600)
        EditorConfiguration.apply(to: view, size: 17, spelling: false, correction: false)
        let body =
            "Élan carried the story forward across the quiet valley until the first paragraph wrapped naturally onto a second line.\nThe next paragraph."
        view.string = body
        view.applyManuscriptTypography(size: 17)
        let storage = try XCTUnwrap(view.textStorage)
        func style(at offset: Int) -> NSParagraphStyle {
            storage.attribute(.paragraphStyle, at: offset, effectiveRange: nil) as! NSParagraphStyle
        }
        XCTAssertEqual(style(at: 0).firstLineHeadIndent, 0)
        XCTAssertEqual(
            style(at: (body as NSString).range(of: "The next").location).firstLineHeadIndent,
            17 * EditorTypography.firstLineIndentInEms)
        XCTAssertEqual(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, .clear)
        XCTAssertEqual((storage.attribute(.font, at: 1, effectiveRange: nil) as! NSFont).pointSize, 17)
        view.setSelectedRange(NSRange(location: 5, length: 0))
        view.undoManager?.beginUndoGrouping()
        view.insertNewline(nil)
        view.undoManager?.endUndoGrouping()
        XCTAssertEqual(style(at: 6).firstLineHeadIndent, 17 * EditorTypography.firstLineIndentInEms)
        XCTAssertTrue(view.textContainer?.exclusionPaths.isEmpty == true)
        view.undoManager?.undo()
        XCTAssertEqual(view.string, body)
        let selection = view.selectedRange()
        EditorConfiguration.apply(to: view, size: 22, spelling: false, correction: false)
        XCTAssertEqual(view.string, body)
        XCTAssertEqual(view.selectedRange(), selection)
        XCTAssertEqual(style(at: 0).firstLineHeadIndent, 0)
        XCTAssertNotNil(view.textLayoutManager)
    }

    func testShortSingleLineOpeningStaysFlushLeftWithoutDropCap() throws {
        let view = ManuscriptTextView(usingTextLayoutManager: true)
        view.frame = NSRect(x: 0, y: 0, width: 760, height: 600)
        EditorConfiguration.apply(to: view, size: 18, spelling: false, correction: false)
        view.string = "Short opening line.\nSecond paragraph."
        view.applyManuscriptTypography(size: 18)
        let storage = try XCTUnwrap(view.textStorage)
        let openingStyle = try XCTUnwrap(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(openingStyle.firstLineHeadIndent, 0)
        XCTAssertEqual(openingStyle.paragraphSpacing, 0)
        XCTAssertTrue(view.textContainer?.exclusionPaths.isEmpty == true)
        XCTAssertNotEqual(
            storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, .clear)
    }

    func testSceneBreakStartsFlushLeftAndEmptyLinesKeepNaturalCaretHeight() throws {
        let view = ManuscriptTextView(usingTextLayoutManager: true)
        view.frame = NSRect(x: 0, y: 0, width: 760, height: 600)
        EditorConfiguration.apply(to: view, size: 18, spelling: false, correction: false)
        let body = "First paragraph.\nSecond indented.\n\nNew scene flush left."
        view.string = body
        view.applyManuscriptTypography(size: 18)
        let storage = try XCTUnwrap(view.textStorage)
        let ns = body as NSString
        func style(at offset: Int) -> NSParagraphStyle {
            storage.attribute(.paragraphStyle, at: offset, effectiveRange: nil) as! NSParagraphStyle
        }
        XCTAssertEqual(style(at: 0).firstLineHeadIndent, 0)
        XCTAssertEqual(
            style(at: ns.range(of: "Second").location).firstLineHeadIndent,
            18 * EditorTypography.firstLineIndentInEms)
        let blankOffset = ns.range(of: "\n\n").location + 1
        XCTAssertEqual(style(at: blankOffset).firstLineHeadIndent, 0)
        XCTAssertEqual(style(at: blankOffset).lineSpacing, 0)
        XCTAssertEqual(style(at: ns.range(of: "New scene").location).firstLineHeadIndent, 0)

        let manager = try XCTUnwrap(view.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        var emptyCaretHeight: CGFloat?
        if let loc = manager.location(manager.documentRange.location, offsetBy: blankOffset) {
            manager.enumerateTextSegments(in: NSTextRange(location: loc), type: .selection, options: []) {
                _, frame, _, _ in
                emptyCaretHeight = frame.height
                return false
            }
        }
        XCTAssertEqual(
            try XCTUnwrap(emptyCaretHeight),
            NSLayoutManager().defaultLineHeight(for: EditorTypography.font(size: 18)),
            accuracy: 1.0)
    }

    func testDropCapKeepsComposedLetterAndClearsWhenOpeningIsDeleted() throws {
        let view = ManuscriptTextView(usingTextLayoutManager: true)
        view.frame = NSRect(x: 0, y: 0, width: 760, height: 600)
        EditorConfiguration.apply(to: view, size: 17, spelling: false, correction: false)
        view.string =
            "E\u{301}lan begins across a long opening sentence that wraps onto a second line so the drop cap activates cleanly."
        view.applyManuscriptTypography(size: 17)
        let storage = try XCTUnwrap(view.textStorage)
        XCTAssertFalse(view.textContainer?.exclusionPaths.isEmpty == true)
        XCTAssertEqual(
            storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont,
            storage.attribute(.font, at: 1, effectiveRange: nil) as? NSFont)
        view.insertText("", replacementRange: NSRange(location: 0, length: storage.length))
        XCTAssertEqual(view.string, "")
        XCTAssertTrue(view.textContainer?.exclusionPaths.isEmpty == true)
        XCTAssertEqual((view.typingAttributes[.font] as? NSFont)?.pointSize, 17)
        XCTAssertEqual((view.typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.firstLineHeadIndent, 0)
    }

    func testActLabelFollowsFirstChapterAndRenaming() {
        var library = Library()
        library.acts = [Act(id: "act", novelID: "novel", title: "Act One", position: 0)]
        let first = ChapterSummary(
            id: "one", actID: "act", title: "One", position: 2, revision: 0, wordCount: 0)
        var second = ChapterSummary(
            id: "two", actID: "act", title: "Two", position: 7, revision: 0, wordCount: 0)
        library.chapters = [second, first]
        XCTAssertEqual(library.openingActTitle(for: first), "Act One")
        XCTAssertNil(library.openingActTitle(for: second))
        second.position = 0
        library.chapters = [first, second]
        library.acts[0].title = "Winter"
        XCTAssertNil(library.openingActTitle(for: first))
        XCTAssertEqual(library.openingActTitle(for: second), "Winter")
        let view = ManuscriptTextView(usingTextLayoutManager: true)
        view.configureHeading(title: "Two", actTitle: "Winter", size: 17, focusMode: false)
        XCTAssertFalse(view.actHeading.isHidden)
        XCTAssertLessThan(view.actHeading.font!.pointSize, view.chapterHeading.font!.pointSize)
        XCTAssertLessThan(view.actHeading.frame.maxY, view.chapterHeading.frame.minY)
        view.configureHeading(title: "One", size: 17, focusMode: false)
        XCTAssertTrue(view.actHeading.isHidden)
    }

    func testOpeningLayoutProducesVisibleBodyLines() throws {
        let view = ManuscriptTextView(usingTextLayoutManager: true)
        view.frame = NSRect(x: 0, y: 0, width: 760, height: 600)
        view.textContainer?.widthTracksTextView = true
        EditorConfiguration.apply(to: view, size: 17, spelling: false, correction: false)
        view.configureHeading(title: "Chapter", actTitle: "Act One", size: 17, focusMode: false)
        view.string =
            String(repeating: "First paragraph text for layout verification. ", count: 10)
            + "\nSecond paragraph."
        view.applyManuscriptTypography(size: 17)
        view.layoutSubtreeIfNeeded()
        let manager = try XCTUnwrap(view.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout])
        { fragment in
            for line in fragment.textLineFragments where line.characterRange.length > 0 {
                XCTAssertGreaterThan(line.typographicBounds.height, 20)
            }
            return true
        }
        XCTAssertGreaterThan(manager.usageBoundsForTextContainer.height, 40)
        var line0BaselineY: CGFloat?
        var line0Height: CGFloat?
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout])
        { fragment in
            if let line0 = fragment.textLineFragments.first {
                let line0Baseline = line0.typographicBounds.minY + line0.glyphOrigin.y
                line0BaselineY =
                    view.textContainerOrigin.y + fragment.layoutFragmentFrame.minY + line0Baseline
                if fragment.textLineFragments.count > 1 {
                    let line1 = fragment.textLineFragments[1]
                    line0Height = (line1.typographicBounds.minY + line1.glyphOrigin.y) - line0Baseline
                } else {
                    line0Height = EditorTypography.lineHeight(size: 17)
                }
            }
            return false
        }
        let baselineY = try XCTUnwrap(line0BaselineY)
        let lineHeight = try XCTUnwrap(line0Height)
        let bodyFont = EditorTypography.font(size: 17)
        let expectedCapTop = baselineY - bodyFont.capHeight
        let dropCapFrame = view.dropCapFrameForTesting
        // Drop cap ink starts 2pt inside its tight frame and aligns with line 1 cap height.
        XCTAssertEqual(dropCapFrame.minY + 2, expectedCapTop, accuracy: 2.5)
        XCTAssertLessThan(dropCapFrame.maxY, baselineY + lineHeight + 10)

        // Resizing the view must keep TextKit 2's viewport laid out without blanking text.
        view.frame.size.width = 960
        view.layout()
        XCTAssertNotNil(manager.textViewportLayoutController.viewportRange)
        XCTAssertGreaterThan(manager.usageBoundsForTextContainer.height, 40)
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
