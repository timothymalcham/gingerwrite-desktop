import AppKit
import SwiftUI

final class ManuscriptTextView: NSTextView {
    private let chapterUndoManager = UndoManager()
    override var undoManager: UndoManager? { chapterUndoManager }
    var compositionChanged: ((Bool) -> Void)?

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        compositionChanged?(hasMarkedText())
    }

    override func unmarkText() {
        super.unmarkText()
        compositionChanged?(false)
    }

    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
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
        textView.font =
            NSFont(name: "DMMono-Regular", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .textColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = size * 0.35
        paragraph.paragraphSpacing = size * 0.55
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: textView.font!, .foregroundColor: NSColor.textColor, .paragraphStyle: paragraph,
        ]
    }
}

struct NativeEditor: NSViewRepresentable {
    let chapterID: String
    let initialBody: String
    let size: Double
    let spelling: Bool
    let correction: Bool
    let isEditable: Bool
    let changed: (String, Bool) -> Void
    let compositionChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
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
        textView.textContainerInset = NSSize(width: 32, height: 30)
        EditorConfiguration.apply(to: textView, size: size, spelling: spelling, correction: correction)
        textView.isEditable = isEditable
        textView.string = initialBody
        textView.setAccessibilityLabel("Chapter manuscript")
        textView.delegate = context.coordinator
        textView.compositionChanged = { composing in context.coordinator.parent.compositionChanged(composing)
        }
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        textView.isEditable = isEditable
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
        field.font = NSFont(name: "DMMono-Regular", size: 13)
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
