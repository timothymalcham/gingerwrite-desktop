import AppKit
import SwiftUI

final class ManuscriptTextView: NSTextView {
    private let chapterUndoManager = UndoManager()
    override var undoManager: UndoManager? { chapterUndoManager }
    let chapterHeading = NSTextField(wrappingLabelWithString: "")
    private var headingSize = 17.0
    private var headingFocusMode = false

    func configureHeading(title: String, size: Double, focusMode: Bool) {
        headingSize = size
        headingFocusMode = focusMode
        chapterHeading.stringValue = title
        chapterHeading.font = .systemFont(ofSize: size * 1.8, weight: .semibold)
        chapterHeading.textColor = TokyoNight.primaryTextNSColor
        chapterHeading.alignment = .center
        chapterHeading.isSelectable = false
        chapterHeading.setAccessibilityLabel("Chapter title")
        setAccessibilityLabel("Chapter manuscript: \(title)")
        if chapterHeading.superview == nil { addSubview(chapterHeading) }
        layoutHeading()
    }

    override func layout() {
        super.layout()
        layoutHeading()
    }

    private func layoutHeading() {
        guard chapterHeading.superview != nil else { return }
        let inset = EditorTypography.horizontalInset(focusMode: headingFocusMode)
        let width = max(1, bounds.width - inset * 2)
        let height =
            chapterHeading.cell?.cellSize(
                forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
            ).height ?? headingSize * 2.2
        let top = EditorTypography.topInset(focusMode: headingFocusMode)
        chapterHeading.frame = NSRect(x: inset, y: top, width: width, height: height)
        let bodyInset = NSSize(width: inset, height: top + height + headingSize * 3)
        if textContainerInset != bodyInset { textContainerInset = bodyInset }
    }

    var compositionChanged: ((Bool) -> Void)?
    var escapePressed: (() -> Void)?

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        compositionChanged?(hasMarkedText())
    }

    override func unmarkText() {
        super.unmarkText()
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
    static let maximumCharactersPerLine = 70

    static func font(size: Double) -> NSFont {
        NSFont(name: "DMMono-Regular", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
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
        textView.isRichText = false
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
        textView.textColor = TokyoNight.primaryTextNSColor
        textView.backgroundColor = TokyoNight.canvasNSColor
        textView.insertionPointColor = TokyoNight.primaryTextNSColor
        textView.selectedTextAttributes = [
            .backgroundColor: TokyoNight.selectionNSColor,
            .foregroundColor: TokyoNight.primaryTextNSColor,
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
            .font: textView.font!, .foregroundColor: TokyoNight.primaryTextNSColor,
            .paragraphStyle: paragraph, .kern: 0.0,
        ]
    }
}

struct NativeEditor: NSViewRepresentable {
    let chapterID: String
    let chapterTitle: String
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

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = ManuscriptScrollView()
        scrollView.backgroundColor = TokyoNight.canvasNSColor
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
        textView.configureHeading(title: chapterTitle, size: size, focusMode: focusMode)
        EditorConfiguration.apply(to: textView, size: size, spelling: spelling, correction: correction)
        textView.isEditable = isEditable
        textView.string = initialBody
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
        textView.configureHeading(title: chapterTitle, size: size, focusMode: focusMode)
        textView.escapePressed = focusMode ? { context.coordinator.parent.exitFocusMode() } : nil
        // Body changes belong exclusively to the editor. A chapter identity creates a new view.
        if textView.font?.pointSize != CGFloat(size) || textView.isContinuousSpellCheckingEnabled != spelling
            || textView.isAutomaticSpellingCorrectionEnabled != correction
        {
            EditorConfiguration.apply(to: textView, size: size, spelling: spelling, correction: correction)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeEditor

        init(_ parent: NativeEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.focusActivity()
            parent.changed(textView.string, textView.hasMarkedText())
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
