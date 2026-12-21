import SwiftUI

/// Route Return to the current sheet even when its default button lacks focus.
struct DialogReturnKey: NSViewRepresentable {
    let submit: () -> Void

    func makeNSView(context: Context) -> Listener { Listener() }

    func updateNSView(_ view: Listener, context: Context) {
        view.submit = submit
    }

    final class Listener: NSView {
        var submit: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      window.isKeyWindow, window.attachedSheet == nil,
                      DialogReturnKey.accepts(event, responder: window.firstResponder) else { return event }
                // Commit formatted fields before reading the draft.
                if !event.isARepeat, window.makeFirstResponder(nil) { self.submit() }
                return nil
            }
        }
    }

    static func accepts(_ event: NSEvent, responder: NSResponder?) -> Bool {
        guard event.keyCode == 36 || event.keyCode == 76,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else { return false }
        if let editor = responder as? NSTextView {
            return editor.isFieldEditor && !editor.hasMarkedText()
        }
        return true
    }
}
