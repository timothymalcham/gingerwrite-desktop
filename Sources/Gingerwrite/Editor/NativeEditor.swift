import AppKit
import SwiftUI

final class ManuscriptTextView: NSTextView {
    var pendingSelection: NSRange?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        let selection = pendingSelection
        pendingSelection = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            self.textLayoutManager?.textViewportLayoutController.layoutViewport()
            if let selection {
                self.scrollRangeToVisible(selection)
            }
            if self.isEditable && window.attachedSheet == nil {
                window.makeFirstResponder(self)
            }
        }
    }

    private let chapterUndoManager = UndoManager()
    override var undoManager: UndoManager? { chapterUndoManager }

    @objc func undo(_ sender: Any?) {
        chapterUndoManager.undo()
    }

    @objc func redo(_ sender: Any?) {
        chapterUndoManager.redo()
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(undo(_:)) {
            if let menuItem = item as? NSMenuItem {
                menuItem.title = chapterUndoManager.undoMenuItemTitle
            }
            return chapterUndoManager.canUndo
        }
        if item.action == #selector(redo(_:)) {
            if let menuItem = item as? NSMenuItem {
                menuItem.title = chapterUndoManager.redoMenuItemTitle
            }
            return chapterUndoManager.canRedo
        }
        return super.validateUserInterfaceItem(item)
    }
    let actHeading = NSTextField(wrappingLabelWithString: "")
    private(set) var manuscriptSize = EditorTypography.defaultPointSize
    private var applyingTypography = false
    private let dropCapView = DropCapView()
    var dropCapFrameForTesting: NSRect { dropCapView.frame }
    private var dropCapLine: CTLine?
    private var dropCapFont: NSFont?
    private var dropCapInkBounds = CGRect.zero
    private var dropCapRange = NSRange(location: NSNotFound, length: 0)
    let chapterHeading = NSTextField(wrappingLabelWithString: "")
    private var headingSize = EditorTypography.defaultPointSize
    private var headingFocusMode = false
    private var lastTypographyWidth: CGFloat = 0

    func configureHeading(title: String, actTitle: String? = nil, size: Double, focusMode: Bool) {
        if let actTitle {
            let actStyle = NSMutableParagraphStyle()
            actStyle.alignment = .center
            actHeading.attributedStringValue = NSAttributedString(
                string: actTitle.uppercased(),
                attributes: [
                    .font: EditorTypography.font(size: size * 0.68),
                    .foregroundColor: EditorialTheme.secondaryTextNSColor,
                    .kern: 2.0,
                    .paragraphStyle: actStyle,
                ])
            actHeading.font = EditorTypography.font(size: size * 0.68)
            actHeading.isHidden = false
        } else {
            actHeading.stringValue = ""
            actHeading.isHidden = true
        }
        actHeading.alignment = .center
        if actHeading.superview == nil { addSubview(actHeading) }
        headingSize = size
        headingFocusMode = focusMode
        let headingFont = EditorTypography.headingFont(size: size * 1.85)
        let titleStyle = NSMutableParagraphStyle()
        titleStyle.alignment = .center
        chapterHeading.attributedStringValue = NSAttributedString(
            string: title,
            attributes: [
                .font: headingFont,
                .foregroundColor: EditorialTheme.primaryTextNSColor,
                .kern: -0.25,
                .paragraphStyle: titleStyle,
            ])
        chapterHeading.font = headingFont
        chapterHeading.alignment = .center
        chapterHeading.isSelectable = false
        chapterHeading.setAccessibilityLabel("Chapter title")
        setAccessibilityLabel(
            [actTitle, "Chapter manuscript: \(title)"].compactMap { $0 }.joined(separator: ", "))
        if chapterHeading.superview == nil { addSubview(chapterHeading) }
        updateHeadingGeometry()
        layoutDropCap()
    }

    override func layout() {
        updateHeadingGeometry()
        let textAreaWidth = bounds.width - textContainerInset.width * 2
        if abs(textAreaWidth - lastTypographyWidth) > 0.5 {
            lastTypographyWidth = textAreaWidth
            applyManuscriptTypography(size: manuscriptSize)
        }
        super.layout()
        layoutDropCap()
    }

    private func updateHeadingGeometry() {
        guard chapterHeading.superview != nil else { return }
        let minimumInset = EditorTypography.horizontalInset(focusMode: headingFocusMode)
        let maximumWidth = EditorTypography.maximumContentWidth(size: headingSize)
        let width = min(max(1, bounds.width - minimumInset * 2), maximumWidth)
        let inset = max(minimumInset, floor((bounds.width - width) / 2))
        let height =
            chapterHeading.cell?.cellSize(
                forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
            ).height ?? headingSize * 2.2
        var top = EditorTypography.topInset(focusMode: headingFocusMode)
        if !actHeading.isHidden {
            let actHeight =
                actHeading.cell?.cellSize(
                    forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
                ).height ?? CGFloat(headingSize)
            actHeading.frame = NSRect(x: inset, y: top, width: width, height: actHeight)
            top += actHeight + headingSize
        }
        chapterHeading.frame = NSRect(x: inset, y: top, width: width, height: height)
        let bodyInset = NSSize(width: inset, height: top + height + headingSize * 3)
        if textContainerInset != bodyInset { textContainerInset = bodyInset }
    }

    // These attributes are presentation only; the stored manuscript remains exact plain text.
    func applyManuscriptTypography(size: Double) {
        manuscriptSize = size
        lastTypographyWidth = bounds.width - textContainerInset.width * 2
        guard !hasMarkedText(), !applyingTypography, let storage = textStorage else { return }
        applyingTypography = true
        defer { applyingTypography = false }
        let bodyFont = EditorTypography.font(size: size)
        let bodyStyle = EditorTypography.paragraph(size: size)
        let flushStyle = EditorTypography.flushParagraph(size: size)
        let emptyStyle = EditorTypography.emptyLineParagraph(size: size)
        let text = string as NSString
        let whole = NSRange(location: 0, length: text.length)
        storage.beginEditing()
        storage.addAttributes(
            [
                .font: bodyFont, .paragraphStyle: bodyStyle,
                .foregroundColor: EditorialTheme.primaryTextNSColor, .kern: 0.0,
            ], range: whole)
        storage.removeAttribute(.baselineOffset, range: whole)
        textContainer?.exclusionPaths = []
        dropCapLine = nil
        dropCapFont = nil
        dropCapInkBounds = .zero
        dropCapRange = NSRange(location: NSNotFound, length: 0)
        if text.length > 0 {
            // Traditional book typography: chapter opening and post-scene-break paragraphs are flush left;
            // blank scene-break lines use zero lineSpacing with equivalent spacing-before so the caret
            // stays at the font's natural height.
            var cursor = 0
            var previousWasBlank = true
            while cursor < text.length {
                let paragraphRange = text.paragraphRange(for: NSRange(location: cursor, length: 0))
                if Self.isBlankParagraph(in: text, range: paragraphRange) {
                    storage.addAttribute(.paragraphStyle, value: emptyStyle, range: paragraphRange)
                    previousWasBlank = true
                } else if previousWasBlank {
                    storage.addAttribute(.paragraphStyle, value: flushStyle, range: paragraphRange)
                    previousWasBlank = false
                }
                cursor = NSMaxRange(paragraphRange)
            }
            let firstParagraph = text.paragraphRange(for: NSRange(location: 0, length: 0))
            let openingText = text.substring(with: firstParagraph).trimmingCharacters(in: .newlines)
            let linePadding = textContainer?.lineFragmentPadding ?? 5
            let availableWidth = bounds.width - textContainerInset.width * 2 - linePadding * 2
            let singleLineHeight = NSLayoutManager().defaultLineHeight(for: bodyFont)
            let wrappedHeight: CGFloat =
                availableWidth > 1
                ? (openingText as NSString).boundingRect(
                    with: NSSize(width: availableWidth, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin],
                    attributes: [.font: bodyFont]
                ).height
                : 0
            let spansMultipleLines = wrappedHeight > singleLineHeight * 1.3
            let letter = text.rangeOfCharacter(from: .letters, options: [], range: firstParagraph)
            if spansMultipleLines, letter.location != NSNotFound {
                let letterRange = text.rangeOfComposedCharacterSequence(at: letter.location)
                // Keep opening quotation marks before the letter in the enlarged decoration.
                let initial = NSRange(location: 0, length: NSMaxRange(letterRange))
                let character = text.substring(with: initial)
                let lineHeight = EditorTypography.lineHeight(size: size)
                let capFont = EditorTypography.font(
                    size: size * (lineHeight + bodyFont.capHeight) / bodyFont.capHeight)
                let capAttr = NSAttributedString(
                    string: character,
                    attributes: [
                        .font: capFont,
                        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                    ])
                let ctLine = CTLineCreateWithAttributedString(capAttr)
                let inkBounds = CTLineGetImageBounds(ctLine, nil)
                let capWidth = max(
                    ceil(inkBounds.width),
                    (character as NSString).size(withAttributes: [.font: capFont]).width * 0.65)
                // Keep the original composed letter in the editable buffer, but draw its enlarged
                // representation separately so its font metrics cannot stretch the body lines.
                storage.addAttribute(.foregroundColor, value: NSColor.clear, range: initial)
                var offset = initial.location
                while offset < NSMaxRange(initial) {
                    let range = text.rangeOfComposedCharacterSequence(at: offset)
                    let width = (text.substring(with: range) as NSString).size(withAttributes: [
                        .font: bodyFont
                    ]).width
                    storage.addAttribute(.kern, value: -width, range: range)
                    offset = NSMaxRange(range)
                }
                dropCapLine = ctLine
                dropCapFont = capFont
                dropCapInkBounds = inkBounds
                dropCapRange = initial
                // TextKit 2 adds lineFragmentPadding after the exclusion rect; +1pt yields a 6pt visual gap.
                textContainer?.exclusionPaths = [
                    NSBezierPath(
                        rect: NSRect(
                            x: 0, y: 0, width: linePadding + capWidth + 1, height: lineHeight * 1.5))
                ]
            }
        }
        storage.endEditing()
        updateBodyTypingAttributes()
        needsDisplay = true
    }

    private static func isBlankParagraph(in text: NSString, range: NSRange) -> Bool {
        var index = range.location
        let end = NSMaxRange(range)
        while index < end {
            let unit = text.character(at: index)
            if unit != 0x0A && unit != 0x0D && unit != 0x20 && unit != 0x09 {
                return false
            }
            index += 1
        }
        return true
    }

    private func layoutDropCap() {
        guard !hasMarkedText(), let ctLine = dropCapLine, let capFont = dropCapFont else {
            dropCapView.isHidden = true
            return
        }
        dropCapView.isHidden = false
        dropCapView.ctLine = ctLine
        dropCapView.inkBounds = dropCapInkBounds
        dropCapView.selected = NSIntersectionRange(selectedRange(), dropCapRange).length > 0

        let bodyFont = EditorTypography.font(size: manuscriptSize)
        var actualLineHeight = EditorTypography.lineHeight(size: manuscriptSize)
        var firstBaselineY = textContainerOrigin.y + bodyFont.ascender
        if let manager = textLayoutManager {
            manager.enumerateTextLayoutFragments(
                from: manager.documentRange.location, options: [.ensuresLayout]
            ) { fragment in
                if let line0 = fragment.textLineFragments.first {
                    let line0Baseline = line0.typographicBounds.minY + line0.glyphOrigin.y
                    firstBaselineY =
                        self.textContainerOrigin.y + fragment.layoutFragmentFrame.minY + line0Baseline
                    if fragment.textLineFragments.count > 1 {
                        let line1 = fragment.textLineFragments[1]
                        let line1Baseline = line1.typographicBounds.minY + line1.glyphOrigin.y
                        actualLineHeight = line1Baseline - line0Baseline
                    }
                }
                return false
            }
        }

        let padding: CGFloat = 2
        let topAboveBaseline = max(dropCapInkBounds.maxY, capFont.capHeight)
        let bottomBelowBaseline = max(0, -dropCapInkBounds.minY)
        let width = ceil(max(dropCapInkBounds.width, 1)) + padding * 2
        let height = ceil(topAboveBaseline + bottomBelowBaseline) + padding * 2
        let secondBaselineY = firstBaselineY + actualLineHeight
        let baselineFromTop = height - padding - bottomBelowBaseline

        dropCapView.padding = padding
        dropCapView.frame = NSRect(
            x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 5) - padding,
            y: secondBaselineY - baselineFromTop,
            width: width,
            height: height)
        if dropCapView.superview == nil { addSubview(dropCapView) }
        dropCapView.needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if dropCapLine != nil, !dropCapView.isHidden, dropCapView.frame.contains(point) {
            window?.makeFirstResponder(self)
            setSelectedRange(dropCapRange)
            return
        }
        super.mouseDown(with: event)
    }

    func updateBodyTypingAttributes() {
        guard !hasMarkedText() else { return }
        let text = string as NSString
        let location = min(selectedRange().location, text.length)
        let currentRange = text.paragraphRange(for: NSRange(location: location, length: 0))
        let paragraph: NSMutableParagraphStyle
        if currentRange.location == 0 {
            paragraph = EditorTypography.flushParagraph(size: manuscriptSize)
        } else {
            let previousRange = text.paragraphRange(
                for: NSRange(location: currentRange.location - 1, length: 0))
            if Self.isBlankParagraph(in: text, range: previousRange) {
                paragraph = EditorTypography.flushParagraph(size: manuscriptSize)
            } else {
                paragraph = EditorTypography.paragraph(size: manuscriptSize)
            }
        }
        typingAttributes = [
            .font: EditorTypography.font(size: manuscriptSize),
            .foregroundColor: EditorialTheme.primaryTextNSColor,
            .paragraphStyle: paragraph, .kern: 0.0,
        ]
        layoutDropCap()
    }

    override func didChangeText() {
        applyManuscriptTypography(size: manuscriptSize)
        super.didChangeText()
    }

    var compositionChanged: ((Bool) -> Void)?
    var escapePressed: (() -> Void)?

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if dropCapLine != nil, let storage = textStorage, NSMaxRange(dropCapRange) <= storage.length {
            storage.addAttributes(
                [.foregroundColor: EditorialTheme.primaryTextNSColor, .kern: 0.0], range: dropCapRange)
            dropCapLine = nil
            dropCapFont = nil
            dropCapInkBounds = .zero
            textContainer?.exclusionPaths = []
            needsDisplay = true
        }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        layoutDropCap()
        compositionChanged?(hasMarkedText())
    }

    override func unmarkText() {
        super.unmarkText()
        applyManuscriptTypography(size: manuscriptSize)
        compositionChanged?(false)
    }

    override func cancelOperation(_ sender: Any?) {
        guard !hasMarkedText(), let escapePressed else {
            super.cancelOperation(sender)
            return
        }
        escapePressed()
    }

    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
}

private final class DropCapView: NSView {
    var ctLine: CTLine?
    var inkBounds = CGRect.zero
    var padding: CGFloat = 2
    var selected = false
    override var isFlipped: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let ctLine else { return }
        if selected {
            EditorialTheme.textSelectionNSColor.setFill()
            bounds.fill()
        }
        let bottomBelowBaseline = max(0, -inkBounds.minY)
        context.saveGState()
        context.setFillColor(EditorialTheme.primaryTextNSColor.cgColor)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: padding - inkBounds.minX, y: padding + bottomBelowBaseline)
        CTLineDraw(ctLine, context)
        context.restoreGState()
    }
}

final class ManuscriptScrollView: NSScrollView {
    var focusActivity: (() -> Void)?

    override func scrollWheel(with event: NSEvent) {
        focusActivity?()
        super.scrollWheel(with: event)
    }
}

@MainActor
enum EditorTypography {
    static let defaultPointSize = 18.0
    static let lineHeightMultiple = 1.5
    static let firstLineIndentInEms = 1.25
    static let maximumCharactersPerLine = 80

    static func font(size: Double) -> NSFont {
        NSFont(name: "Spectral-Regular", size: size)
            ?? NSFont(name: "Georgia", size: size)
            ?? .systemFont(ofSize: size, weight: .regular)
    }

    static func headingFont(size: Double) -> NSFont {
        NSFont(name: "Spectral-Medium", size: size)
            ?? NSFont(name: "Spectral-Regular", size: size)
            ?? NSFont(name: "Georgia", size: size)
            ?? .systemFont(ofSize: size, weight: .medium)
    }

    static func averageCharacterWidth(size: Double) -> CGFloat {
        let sample = "abcdefghijklmnopqrstuvwxyz" as NSString
        return sample.size(withAttributes: [.font: font(size: size)]).width / CGFloat(sample.length)
    }

    private static let lineHeightMeasurer = NSLayoutManager()

    static func lineSpacing(size: Double) -> CGFloat {
        lineHeightMeasurer.defaultLineHeight(for: font(size: size)) * (lineHeightMultiple - 1)
    }

    static func lineHeight(size: Double) -> CGFloat {
        lineHeightMeasurer.defaultLineHeight(for: font(size: size)) * lineHeightMultiple
    }

    static func paragraph(size: Double) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineSpacing = lineSpacing(size: size)
        paragraph.firstLineHeadIndent = size * firstLineIndentInEms
        return paragraph
    }

    static func flushParagraph(size: Double) -> NSMutableParagraphStyle {
        let paragraph = paragraph(size: size)
        paragraph.firstLineHeadIndent = 0
        return paragraph
    }

    static func emptyLineParagraph(size: Double) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineSpacing = 0
        paragraph.paragraphSpacingBefore = lineSpacing(size: size)
        paragraph.firstLineHeadIndent = 0
        return paragraph
    }

    static func horizontalInset(focusMode: Bool) -> CGFloat { focusMode ? 56 : 40 }

    static func topInset(focusMode: Bool) -> CGFloat { focusMode ? 80 : 64 }

    static func maximumContentWidth(size: Double) -> CGFloat {
        averageCharacterWidth(size: size) * CGFloat(maximumCharactersPerLine)
    }

    static func maximumEditorWidth(size: Double, focusMode: Bool) -> CGFloat {
        maximumContentWidth(size: size) + (horizontalInset(focusMode: focusMode) * 2)
    }
}

@MainActor
enum EditorConfiguration {
    static func apply(to textView: NSTextView, size: Double, spelling: Bool, correction: Bool) {
        // Permit per-character presentation attributes; persistence and paste remain plain text.
        textView.isRichText = true
        textView.usesFontPanel = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isContinuousSpellCheckingEnabled = spelling
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = correction
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.inlinePredictionType = .no
        textView.writingToolsBehavior = .none
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.font = EditorTypography.font(size: size)
        textView.textColor = EditorialTheme.primaryTextNSColor
        textView.backgroundColor = EditorialTheme.canvasNSColor
        textView.insertionPointColor = EditorialTheme.accentNSColor
        textView.selectedTextAttributes = [
            .backgroundColor: EditorialTheme.textSelectionNSColor,
            .foregroundColor: EditorialTheme.primaryTextNSColor,
        ]
        let paragraph = EditorTypography.paragraph(size: size)
        paragraph.paragraphSpacing = 0
        paragraph.paragraphSpacingBefore = 0
        textView.defaultParagraphStyle = paragraph
        textView.textStorage?.addAttribute(
            .paragraphStyle, value: paragraph,
            range: NSRange(location: 0, length: (textView.string as NSString).length))
        textView.typingAttributes = [
            .font: textView.font!, .foregroundColor: EditorialTheme.primaryTextNSColor,
            .paragraphStyle: paragraph, .kern: 0.0,
        ]
        (textView as? ManuscriptTextView)?.applyManuscriptTypography(size: size)
    }
}

struct NativeEditor: NSViewRepresentable {
    let chapterID: String
    let chapterTitle: String
    var actTitle: String? = nil
    let initialBody: String
    let size: Double
    let spelling: Bool
    let correction: Bool
    let isEditable: Bool
    let focusMode: Bool
    let exitFocusMode: () -> Void
    let focusActivity: () -> Void
    let changed: (String, Bool) -> Void
    let compositionChanged: (Bool) -> Void
    var initialSelection = NSRange(location: 0, length: 0)
    var selectionChanged: (NSRange) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = ManuscriptScrollView()
        scrollView.backgroundColor = EditorialTheme.canvasNSColor
        scrollView.drawsBackground = true
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        let textView = ManuscriptTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 760, height: 600)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.configureHeading(title: chapterTitle, actTitle: actTitle, size: size, focusMode: focusMode)
        EditorConfiguration.apply(to: textView, size: size, spelling: spelling, correction: correction)
        textView.isEditable = isEditable
        textView.string = initialBody
        textView.applyManuscriptTypography(size: size)
        let count = (initialBody as NSString).length
        let start = min(max(0, initialSelection.location), count)
        let selection = NSRange(location: start, length: min(max(0, initialSelection.length), count - start))
        textView.setSelectedRange(selection)
        textView.pendingSelection = selection
        textView.delegate = context.coordinator
        textView.compositionChanged = { composing in context.coordinator.parent.compositionChanged(composing)
        }
        textView.escapePressed = focusMode ? { context.coordinator.parent.exitFocusMode() } : nil
        scrollView.focusActivity = { context.coordinator.parent.focusActivity() }
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? ManuscriptTextView else { return }
        textView.isEditable = isEditable
        textView.configureHeading(title: chapterTitle, actTitle: actTitle, size: size, focusMode: focusMode)
        textView.escapePressed = focusMode ? { context.coordinator.parent.exitFocusMode() } : nil
        // Body changes belong exclusively to the editor. A chapter identity creates a new view.
        if textView.manuscriptSize != size || textView.isContinuousSpellCheckingEnabled != spelling
            || textView.isAutomaticSpellingCorrectionEnabled != correction
        {
            EditorConfiguration.apply(to: textView, size: size, spelling: spelling, correction: correction)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeEditor

        init(_ parent: NativeEditor) { self.parent = parent }

        func undoManager(for view: NSTextView) -> UndoManager? {
            (view as? ManuscriptTextView)?.undoManager
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            (notification.object as? ManuscriptTextView)?.updateBodyTypingAttributes()
            guard let textView = notification.object as? NSTextView, !textView.hasMarkedText() else { return }
            parent.selectionChanged(textView.selectedRange())
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.focusActivity()
            parent.changed(textView.string, textView.hasMarkedText())
            if !textView.hasMarkedText() { parent.selectionChanged(textView.selectedRange()) }
        }
    }
}

// SwiftUI TextField uses a shared field editor; explicitly opt it out too.
struct PlainField: NSViewRepresentable {
    let label: String
    @Binding var text: String
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = label
        field.setAccessibilityLabel(label)
        field.font = NSFont.systemFont(ofSize: 13)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PlainField

        init(_ parent: PlainField) { self.parent = parent }

        func controlTextDidBeginEditing(_ notification: Notification) {
            if let field = notification.object as? NSTextField,
                let editor = field.currentEditor() as? NSTextView
            {
                editor.writingToolsBehavior = .none
                editor.inlinePredictionType = .no
                editor.isAutomaticTextCompletionEnabled = false
                editor.isAutomaticSpellingCorrectionEnabled = false
                editor.isAutomaticQuoteSubstitutionEnabled = false
                editor.isAutomaticDashSubstitutionEnabled = false
                editor.isAutomaticTextReplacementEnabled = false
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { parent.text = field.stringValue }
        }
    }
}
