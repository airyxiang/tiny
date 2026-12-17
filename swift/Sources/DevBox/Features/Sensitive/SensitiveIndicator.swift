import AppKit
import SwiftUI

/// Bind both the asynchronous result and its clear action to the same copy.
@MainActor struct SensitiveClipboardSnapshot {
    private let board: NSPasteboard
    private let change: Int
    let text: String

    init?(_ board: NSPasteboard) {
        self.board = board
        change = board.changeCount
        guard ClipboardMonitor.shouldCapture(board), board.changeCount == change,
              let value = board.string(forType: .string), !value.isEmpty, board.changeCount == change else { return nil }
        text = value
    }

    var isCurrent: Bool { board.changeCount == change }
}

private struct IndicatorLabel: View {
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text("●").font(.system(size: 12)).foregroundStyle(Theme.alertRed)
            Text(UIStrings.text("敏感内容 · 命中 \(count) 个关键词（点击清空）",
                                "Sensitive · \(count) keyword matches (click to clear)"))
                .font(.system(size: 12)).foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.banner.opacity(235 / 255), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.alertRed.opacity(140 / 255), lineWidth: 1))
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

    func show(corner: String, matches: [String], onClear: @escaping () -> Void) {
        self.onClear = onClear
        let panel = ensurePanel()
        hosting?.rootView = IndicatorLabel(count: matches.count)
        hosting?.toolTip = matches.joined(separator: "、")
        hosting?.layoutSubtreeIfNeeded()
        let size = hosting?.fittingSize ?? NSSize(width: 150, height: 30)
        panel.setContentSize(size)
        panel.setFrameOrigin(Self.origin(corner: corner, size: size))
        panel.orderFrontRegardless()
    }

    func hide() {
        onClear = nil
        hosting?.toolTip = nil
        panel?.orderOut(nil)
    }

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
        let view = IndicatorHostingView(rootView: IndicatorLabel(count: 0))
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
        onClear?()
        hide()
    }
}
