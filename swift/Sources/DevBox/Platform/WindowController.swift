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
    static let minimalSize = NSSize(width: 420, height: 360)
    private static let slideDuration = 0.22

    private var panel: DevBoxPanel?
    private var drawerContainer: NSView?
    private weak var state: AppState?
    private var previousApp: NSRunningApplication?
    private var keyMonitor: Any?
    private var outsideClickMonitor: Any?
    private var quitResetWorkItem: DispatchWorkItem?
    private var quitPressCount = 0
    private var isHiding = false
    private var presentationRevision = 0
    private var lastMinimalFrame: NSRect?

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
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isMovable = state.minimalMode
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let container = NSView(frame: NSRect(origin: .zero, size: Self.normalSize))
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        container.addSubview(hosting)
        panel.contentView = container
        drawerContainer = container
        panel.alphaValue = CGFloat(state.windowOpacity) / 100
        self.panel = panel

        installKeyMonitor()
        installOutsideClickMonitor()
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Geometry

    private func targetScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func targetFrame(minimal: Bool, on screen: NSScreen?) -> NSRect {
        let fallback = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return Self.panelFrame(minimal: minimal, previous: lastMinimalFrame, fallback: fallback,
                               screens: NSScreen.screens.map(\.visibleFrame))
    }

    static func panelFrame(minimal: Bool, previous: NSRect?, fallback: NSRect, screens: [NSRect]) -> NSRect {
        if minimal, let previous,
           let screen = screens.first(where: { $0.contains(NSPoint(x: previous.midX, y: previous.midY)) }) {
            let width = min(minimalSize.width, screen.width)
            let height = min(minimalSize.height, screen.height)
            return NSRect(x: min(max(previous.minX, screen.minX), screen.maxX - width),
                          y: min(max(previous.minY, screen.minY), screen.maxY - height),
                          width: width, height: height)
        }
        let frame = fallback
        let size = minimal ? Self.minimalSize : Self.normalSize
        let w = min(size.width, frame.width)
        let h = min(size.height, frame.height)
        return NSRect(x: frame.minX + ((frame.width - w) / 2).rounded(.down), y: frame.maxY - h, width: w, height: h)
    }

    private func setDrawerOffset(_ offset: CGFloat, animated: Bool) {
        guard let layer = drawerContainer?.layer else { return }
        let key = "sublayerTransform"
        let start = layer.presentation()?.sublayerTransform ?? layer.sublayerTransform
        layer.removeAnimation(forKey: "drawerSlide")
        let target = CATransform3DMakeTranslation(0, offset, 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayerTransform = target
        CATransaction.commit()
        if animated {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = NSValue(caTransform3D: start)
            animation.toValue = NSValue(caTransform3D: target)
            animation.duration = Self.slideDuration
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1)
            layer.add(animation, forKey: "drawerSlide")
        }
    }

    // MARK: Show / hide

    static func shouldHideOnToggle(visible: Bool, active: Bool, key: Bool, hasSheet: Bool) -> Bool {
        visible && active && (key || hasSheet)
    }

    func toggle() {
        if Self.shouldHideOnToggle(visible: isVisible, active: NSApp.isActive,
                                   key: panel?.isKeyWindow == true, hasSheet: panel?.attachedSheet != nil) {
            hide()
        } else {
            show()
        }
    }

    func unlockMFA(_ session: MFASession) async {
        let revision = presentationRevision
        await session.unlock()
        guard session.authorized, revision == presentationRevision, isVisible else { return }
        bringToFront()
    }

    private func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func show() {
        guard let panel, let state else { return }
        if isVisible { bringToFront(); focusSearch(); return }
        presentationRevision += 1
        panel.orderOut(nil)
        isHiding = false
        let current = NSWorkspace.shared.frontmostApplication
        if current?.bundleIdentifier != Bundle.main.bundleIdentifier { previousApp = current }

        let target = targetFrame(minimal: state.minimalMode, on: targetScreen())
        panel.setFrame(target, display: false)
        drawerContainer?.layoutSubtreeIfNeeded()
        setDrawerOffset(target.height, animated: false)
        panel.level = state.windowPinned ? .statusBar : .normal
        panel.alphaValue = CGFloat(state.windowOpacity) / 100
        state.windowVisible = true
        bringToFront()
        setDrawerOffset(0, animated: true)
        focusSearch()
    }

    func hide() {
        guard let panel, panel.isVisible, !isHiding else { return }
        if state?.minimalMode == true { lastMinimalFrame = panel.frame }
        presentationRevision += 1
        let revision = presentationRevision
        isHiding = true
        setDrawerOffset(panel.frame.height, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.slideDuration) { [weak self] in
            guard let self, self.presentationRevision == revision else { return }
            self.panel?.orderOut(nil)
            self.state?.windowVisible = false
            self.isHiding = false
        }
    }

    func hideImmediately() {
        guard let panel else { return }
        if state?.minimalMode == true { lastMinimalFrame = panel.frame }
        presentationRevision += 1
        isHiding = false
        panel.orderOut(nil)
        state?.windowVisible = false
        setDrawerOffset(panel.frame.height, animated: false)
    }

    private func installOutsideClickMonitor() {
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.isVisible, let panel = self.panel,
                      self.state?.mfaSession.authenticating != true else { return }
                let location = event.locationInWindow
                let screenLocation: NSPoint
                if let eventWindow = event.window {
                    screenLocation = eventWindow.convertPoint(toScreen: location)
                } else {
                    screenLocation = NSEvent.mouseLocation
                }
                if !panel.frame.contains(screenLocation) {
                    self.hideImmediately()
                }
            }
        }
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
        if !minimal { lastMinimalFrame = panel.frame }
        panel.isMovable = minimal
        let frame = targetFrame(minimal: minimal, on: panel.screen ?? targetScreen())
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
            if event.type == .keyDown,
               event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
               self.state?.focusZone == .search,
               let editor = self.panel?.firstResponder as? NSTextView, editor.isFieldEditor {
                if self.state?.minimalMode == true {
                    guard !editor.hasMarkedText() else { return event }
                    switch event.keyCode {
                    case 125: self.state?.moveMinimalSelection(by: 1)
                    case 126: self.state?.moveMinimalSelection(by: -1)
                    case 36, 76: self.state?.copyMinimalSelection()
                    case 53: self.hide()
                    default: return event
                    }
                    return nil
                }
                if event.keyCode == 125 {
                    self.state?.focusFirstCandidate()
                    return nil
                }
            }
            let type = event.type
            let modifiers = event.modifierFlags
            let characters = (type == .keyDown || type == .keyUp) ? event.charactersIgnoringModifiers : nil
            let isRepeat = type == .keyDown ? event.isARepeat : false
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
                if !isRepeat { registerQuitPress() }
                return true
            case "w": hide(); return true
            case "f": focusSearch(); return true
            default: return false
            }
        case .keyUp:
            if characters?.lowercased() == "q" {
                return true
            }
            return false
        case .flagsChanged:
            return false
        default:
            return false
        }
    }

    private func registerQuitPress() {
        quitResetWorkItem?.cancel()
        quitPressCount += 1
        if quitPressCount >= 3 {
            quitPressCount = 0
            NSApp.terminate(nil)
            return
        }

        let remaining = 3 - quitPressCount
        state?.showToast("再按 \(remaining) 次 Command+Q 退出", duration: 1.2)
        let reset = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.quitPressCount = 0
            self.quitResetWorkItem = nil
        }
        quitResetWorkItem = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: reset)
    }

}
