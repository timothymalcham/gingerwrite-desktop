import AppKit
import SwiftUI

// Keep the window visible if a final save fails. Preserve SwiftUI's window delegate.
struct WindowCloseGuard: NSViewRepresentable {
    let model: AppModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> Attachment {
        let view = Attachment()
        view.attached = { [weak coordinator = context.coordinator] window in coordinator?.attach(window) }
        return view
    }

    func updateNSView(_ view: Attachment, context: Context) {}

    final class Attachment: NSView {
        var attached: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() { if let window { attached?(window) } }
    }
    @MainActor final class Coordinator: NSObject, NSWindowDelegate {
        let model: AppModel
        // NSObject delegate introspection is nonisolated. AppKit installs and calls
        // this window delegate on the main thread; forwarding retains that contract.
        nonisolated(unsafe) weak var original: NSWindowDelegate?
        private var closing = false

        init(model: AppModel) { self.model = model }

        func attach(_ window: NSWindow) {
            guard window.delegate !== self else { return }
            original = window.delegate
            window.delegate = self
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (original?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            if original?.responds(to: selector) == true { return original }
            return super.forwardingTarget(for: selector)
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard !model.busy, !closing else { return false }
            guard model.editor.isDirty else { return original?.windowShouldClose?(sender) ?? true }
            closing = true
            model.busy = true
            Task {
                let saved = await model.editor.flush()
                closing = false
                model.busy = false
                if saved {
                    sender.performClose(nil)
                } else {
                    model.errorMessage = model.editor.errorMessage ?? model.editor.status
                }
            }
            return false
        }
    }
}
