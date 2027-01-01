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
    let actHeading = NSTextField(wrappingLabelWithString: "")
    private(set) var manuscriptSize = 17.0
    private var applyingTypography = false
    private let dropCapView = DropCapView()
    private var dropCap: NSAttributedString?
    private var dropCapFrame = NSRect.zero
    private var dropCapRange = NSRange(location: NSNotFound, length: 0)
    let chapterHeading = NSTextField(wrappingLabelWithString: "")
    private var headingSize = 17.0
    private var headingFocusMode = false

    func configureHeading(title: String, actTitle: String? = nil, size: Double, focusMode: Bool) {
        actHeading.stringValue = actTitle ?? ""
        actHeading.isHidden = actTitle == nil
        actHeading.font = .systemFont(ofSize: size * 0.85, weight: .medium)
        actHeading.textColor = EditorialTheme.primaryTextNSColor
        actHeading.alignment = .center
        if actHeading.superview == nil { addSubview(actHeading) }
        headingSize = size
        headingFocusMode = focusMode
        chapterHeading.stringValue = title
        chapterHeading.font = .systemFont(ofSize: size * 1.8, weight: .semibold)
        chapterHeading.textColor = EditorialTheme.primaryTextNSColor
        chapterHeading.alignment = .center
        chapterHeading.isSelectable = false
        chapterHeading.setAccessibilityLabel("Chapter title")
        setAccessibilityLabel(
            [actTitle, "Chapter manuscript: \(title)"].compactMap { $0 }.joined(separator: ", "))
        if chapterHeading.superview == nil { addSubview(chapterHeading) }
        layoutHeading()
    }

    override func layout() {
        layoutHeading()
        super.layout()
        layoutDropCap()
    }

    private func layoutHeading() {
        guard chapterHeading.superview != nil else { return }
        let inset = EditorTypography.horizontalInset(focusMode: headingFocusMode)
        let width = max(1, bounds.width - inset * 2)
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
        layoutDropCap()
    }

    // These attributes are presentation only; the stored manuscript remains exact plain text.
    func applyManuscriptTypography(size: Double) {
        manuscriptSize = size
        guard !hasMarkedText(), !applyingTypography, let storage = textStorage else { return }
        applyingTypography = true
        defer { applyingTypography = false }
        let bodyFont = EditorTypography.font(size: size)
        let bodyStyle = EditorTypography.paragraph(size: size)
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
        dropCap = nil
        dropCapRange = NSRange(location: NSNotFound, length: 0)
        if text.length > 0 {
            let opening = bodyStyle.mutableCopy() as! NSMutableParagraphStyle
            opening.firstLineHeadIndent = 0
            let firstParagraph = text.paragraphRange(for: NSRange(location: 0, length: 0))
            storage.addAttribute(.paragraphStyle, value: opening, range: firstParagraph)
            let letter = text.rangeOfCharacter(from: .letters, options: [], range: firstParagraph)
            if letter.location != NSNotFound {
                let letterRange = text.rangeOfComposedCharacterSequence(at: letter.location)
                // Keep opening quotation marks before the letter in the enlarged decoration.
                let initial = NSRange(location: 0, length: NSMaxRange(letterRange))
                let character = text.substring(with: initial)
                let lineHeight =
                    ceil(bodyFont.ascender - bodyFont.descender + bodyFont.leading)
                    * EditorTypography.lineHeightMultiple
                let capFont = EditorTypography.font(
                    size: size * (lineHeight + bodyFont.capHeight) / bodyFont.capHeight)
                let capWidth = (character as NSString).size(withAttributes: [.font: capFont]).width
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
                dropCap = NSAttributedString(
                    string: character,
                    attributes: [
                        .font: capFont, .foregroundColor: EditorialTheme.primaryTextNSColor,
                    ])
                let openingText = text.substring(with: firstParagraph).trimmingCharacters(in: .newlines)
                let normalWidth = (openingText as NSString).size(withAttributes: [.font: bodyFont]).width
                let availableWidth = max(1, bounds.width - textContainerInset.width * 2 - 10)
                if normalWidth + capWidth + 4 <= availableWidth {
                    opening.paragraphSpacing = lineHeight
                    storage.addAttribute(.paragraphStyle, value: opening, range: firstParagraph)
                }
                dropCapRange = initial
                dropCapFrame = NSRect(x: 0, y: 0, width: capWidth, height: lineHeight * 2)
                textContainer?.exclusionPaths = [
                    NSBezierPath(
                        rect: NSRect(
                            x: 0, y: 0, width: capWidth + 4, height: lineHeight * 1.5))
                ]
            }
        }
        storage.endEditing()
        updateBodyTypingAttributes()
        needsDisplay = true
    }

    private func layoutDropCap() {
        guard !hasMarkedText(), let dropCap,
            let capFont = dropCap.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        else {
            dropCapView.isHidden = true
            return
        }
        dropCapView.isHidden = false
        dropCapView.attributedText = dropCap
        dropCapView.selected = NSIntersectionRange(selectedRange(), dropCapRange).length > 0
        let bodyFont = EditorTypography.font(size: manuscriptSize)
        let extraLeading =
            ceil(bodyFont.ascender - bodyFont.descender + bodyFont.leading)
            * (EditorTypography.lineHeightMultiple - 1)
        let top = textContainerOrigin.y + bodyFont.ascender - bodyFont.capHeight + extraLeading
        dropCapView.frame = NSRect(
            x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 5),
            y: top - capFont.ascender + capFont.capHeight,
            width: dropCap.size().width, height: dropCap.size().height)
        if dropCapView.superview == nil { addSubview(dropCapView) }
        dropCapView.needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let frame = dropCapFrame.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        if dropCap != nil, frame.contains(point) {
            window?.makeFirstResponder(self)
            setSelectedRange(dropCapRange)
            return
        }
        super.mouseDown(with: event)
    }

    func updateBodyTypingAttributes() {
        guard !hasMarkedText() else { return }
        let paragraph = EditorTypography.paragraph(size: manuscriptSize)
        let text = string as NSString
        let location = min(selectedRange().location, text.length)
        if text.paragraphRange(for: NSRange(location: location, length: 0)).location == 0 {
            paragraph.firstLineHeadIndent = 0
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
        if dropCap != nil, let storage = textStorage, NSMaxRange(dropCapRange) <= storage.length {
            storage.addAttributes(
                [.foregroundColor: EditorialTheme.primaryTextNSColor, .kern: 0.0], range: dropCapRange)
            dropCap = nil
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
    var attributedText = NSAttributedString()
    var selected = false
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        if selected {
            EditorialTheme.textSelectionNSColor.setFill()
            bounds.fill()
        }
        attributedText.draw(at: .zero)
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
    static let defaultPointSize = 17.0
    static let lineHeightMultiple = 1.55
    static let firstLineIndentInEms = 1.5
    static let maximumCharactersPerLine = 80

    static func font(size: Double) -> NSFont {
        NSFont(name: "DMMono-Regular", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func paragraph(size: Double) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineHeightMultiple = lineHeightMultiple
        paragraph.firstLineHeadIndent = size * firstLineIndentInEms
        return paragraph
    }

    static func horizontalInset(focusMode: Bool) -> CGFloat { focusMode ? 48 : 32 }

    static func topInset(focusMode: Bool) -> CGFloat { focusMode ? 80 : 64 }

    static func maximumEditorWidth(size: Double, focusMode: Bool) -> CGFloat {
        let contentWidth =
            font(size: size).maximumAdvancement.width
            * CGFloat(maximumCharactersPerLine)
        return contentWidth + (horizontalInset(focusMode: focusMode) * 2)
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
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineHeightMultiple = EditorTypography.lineHeightMultiple
        paragraph.firstLineHeadIndent = size * EditorTypography.firstLineIndentInEms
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
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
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
