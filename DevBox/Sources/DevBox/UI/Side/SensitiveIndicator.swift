import AppKit
import SwiftUI

private struct IndicatorLabel: View {
    var body: some View {
        HStack(spacing: 6) {
            Text("●").font(.system(size: 12)).foregroundStyle(Color(red: 1, green: 69 / 255, blue: 58 / 255))
            Text(UIStrings.text("敏感（点击清空）", "Sensitive (click to clear)")).font(.system(size: 12)).foregroundStyle(.white)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255).opacity(235 / 255), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color(red: 1, green: 69 / 255, blue: 58 / 255).opacity(140 / 255), lineWidth: 1))
        .fixedSize()
    }
}

private final class IndicatorHostingView: NSHostingView<IndicatorLabel> {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// Floating "sensitive content" chip pinned to a screen corner. Clicking it clears the clipboard.
@MainActor final class SensitiveIndicatorController {
    static let shared = SensitiveIndicatorController()
    private static let margin: CGFloat = 16
    private var panel: NSPanel?
    private var hosting: IndicatorHostingView?
    private var onClear: (() -> Void)?

    /// `onClear` should clear the pasteboard (e.g. `state.clearClipboard()`); when nil the controller clears it itself.
    func show(corner: String, onClear: (() -> Void)? = nil) {
        self.onClear = onClear
        let panel = ensurePanel()
        hosting?.layoutSubtreeIfNeeded()
        let size = hosting?.fittingSize ?? NSSize(width: 150, height: 30)
        panel.setContentSize(size)
        panel.setFrameOrigin(Self.origin(corner: corner, size: size))
        panel.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    static func origin(corner: String, size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        let frame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let m = margin
        switch corner {
        case "top-left": return NSPoint(x: frame.minX + m, y: frame.maxY - size.height - m)
        case "top-right": return NSPoint(x: frame.maxX - size.width - m, y: frame.maxY - size.height - m)
        case "bottom-left": return NSPoint(x: frame.minX + m, y: frame.minY + m)
        default: return NSPoint(x: frame.maxX - size.width - m, y: frame.minY + m)
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let view = IndicatorHostingView(rootView: IndicatorLabel())
        view.onClick = { [weak self] in self?.clicked() }
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.panel = panel
        hosting = view
        return panel
    }

    private func clicked() {
        if let onClear { onClear() } else { NSPasteboard.general.clearContents() }
        hide()
    }
}
