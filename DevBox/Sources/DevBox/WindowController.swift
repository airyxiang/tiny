@preconcurrency import AppKit
import SwiftUI

final class DevBoxPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    /// Borderless panels are otherwise pushed below the menu bar; the Python app docks flush to the screen top.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) {
        MainActor.assumeIsolated { WindowController.shared.hide() }
    }
}

@MainActor final class WindowController {
    static let shared = WindowController()

    static let normalSize = NSSize(width: 1200, height: 820)
    private static let slideDuration = 0.22

    private var panel: DevBoxPanel?
    private weak var state: AppState?
    private var previousApp: NSRunningApplication?
    private var keyMonitor: Any?
    private var quitWorkItem: DispatchWorkItem?
    private var isHiding = false
    private var normalWidthBeforeMinimal: CGFloat?

    var isVisible: Bool { panel?.isVisible == true && !isHiding }

    func install(state: AppState) {
        self.state = state
        let hosting = NSHostingView(rootView: MainView().environmentObject(state))
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []

        let panel = DevBoxPanel(contentRect: NSRect(origin: .zero, size: Self.normalSize), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = state.windowPinned ? .statusBar : .normal
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hasShadow = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        panel.alphaValue = CGFloat(state.windowOpacity) / 100
        self.panel = panel

        installKeyMonitor()
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Geometry

    private func targetScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func targetFrame(width: CGFloat, height: CGFloat, on screen: NSScreen?) -> NSRect {
        let frame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w = min(width, frame.width)
        let h = min(height, frame.height)
        return NSRect(x: frame.minX + ((frame.width - w) / 2).rounded(.down), y: frame.maxY - h, width: w, height: h)
    }

    private func hiddenFrame(for target: NSRect) -> NSRect { target.offsetBy(dx: 0, dy: target.height) }

    private func slide(to frame: NSRect, completion: (@Sendable () -> Void)? = nil) {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.slideDuration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1)
            context.allowsImplicitAnimation = true
            panel.animator().setFrame(frame, display: true)
        }, completionHandler: completion)
    }

    // MARK: Show / hide

    func toggle() { isVisible ? hide() : show() }

    func show() {
        guard let panel, let state else { return }
        if isVisible { panel.makeKeyAndOrderFront(nil); return }
        isHiding = false
        let current = NSWorkspace.shared.frontmostApplication
        if current?.bundleIdentifier != Bundle.main.bundleIdentifier { previousApp = current }

        let width = state.minimalMode ? max(420, Self.normalSize.width / 2) : Self.normalSize.width
        let target = targetFrame(width: width, height: Self.normalSize.height, on: targetScreen())
        panel.setFrame(hiddenFrame(for: target), display: false)
        panel.level = state.windowPinned ? .statusBar : .normal
        panel.alphaValue = CGFloat(state.windowOpacity) / 100
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        slide(to: target)
        focusSearch()
    }

    func hide() {
        guard let panel, panel.isVisible, !isHiding else { return }
        isHiding = true
        let hidden = hiddenFrame(for: panel.frame)
        slide(to: hidden) { [weak self] in
            Task { @MainActor in
                self?.panel?.orderOut(nil)
                self?.isHiding = false
            }
        }
    }

    func hideImmediately() {
        guard let panel else { return }
        isHiding = false
        panel.orderOut(nil)
    }

    func focusSearch() {
        guard let state else { return }
        state.focusZone = .search
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .devBoxSearchSelectAll, object: nil)
        }
    }

    // MARK: State-driven changes

    func setPinned(_ pinned: Bool) { panel?.level = pinned ? .statusBar : .normal }

    func setOpacity(_ value: Double) { panel?.alphaValue = CGFloat(max(0.2, min(1, value))) }

    func applyMode(minimal: Bool) {
        guard let panel else { return }
        let width = minimal ? max(420, panel.frame.width / 2) : Self.normalSize.width
        var frame = panel.frame
        let midX = frame.midX
        frame.size.width = min(width, targetScreen()?.frame.width ?? width)
        frame.origin.x = (midX - frame.width / 2).rounded(.down)
        panel.setFrame(frame, display: true, animate: false)
    }

    // MARK: Paste

    func paste() {
        hideImmediately()
        previousApp?.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let source = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Keys

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            let type = event.type
            let modifiers = event.modifierFlags
            let characters = event.charactersIgnoringModifiers
            let isRepeat = event.isARepeat
            let handled = MainActor.assumeIsolated {
                self.handle(type: type, modifiers: modifiers, characters: characters, isRepeat: isRepeat)
            }
            return handled ? nil : event
        }
    }

    private func handle(type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags, characters: String?, isRepeat: Bool) -> Bool {
        switch type {
        case .keyDown:
            guard modifiers.intersection(.deviceIndependentFlagsMask).contains(.command) else { return false }
            switch characters?.lowercased() {
            case "q":
                if !isRepeat { beginQuitHold() }
                return true
            case "w": hide(); return true
            case "f": focusSearch(); return true
            default: return false
            }
        case .keyUp:
            if characters?.lowercased() == "q" { cancelQuitHold() }
            return false
        case .flagsChanged:
            if !modifiers.contains(.command) { cancelQuitHold() }
            return false
        default:
            return false
        }
    }

    private func beginQuitHold() {
        cancelQuitHold()
        state?.showToast("按住 Command+Q", duration: 1.2)
        let work = DispatchWorkItem { NSApp.terminate(nil) }
        quitWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    private func cancelQuitHold() {
        quitWorkItem?.cancel()
        quitWorkItem = nil
    }
}
