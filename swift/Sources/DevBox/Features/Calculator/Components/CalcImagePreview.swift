import AppKit
import SwiftUI

private final class CalcCenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let document = documentView else { return rect }
        if rect.width > document.frame.width { rect.origin.x = (document.frame.width - rect.width) / 2 }
        if rect.height > document.frame.height { rect.origin.y = (document.frame.height - rect.height) / 2 }
        return rect
    }
}

private final class CalcImageCanvas: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

private final class CalcImageScrollView: NSScrollView {
    var onZoom: ((_ zoomIn: Bool) -> Void)?
    private var accumulated: CGFloat = 0

    /// ⌘ (Qt's "Control" on macOS) or ⌃ + wheel zooms instead of scrolling.
    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) else {
            super.scrollWheel(with: event)
            return
        }
        let delta = event.scrollingDeltaY
        if event.hasPreciseScrollingDeltas {
            accumulated += delta
            if abs(accumulated) >= 6 {
                onZoom?(accumulated > 0)
                accumulated = 0
            }
        } else if delta != 0 {
            onZoom?(delta > 0)
        }
    }
}

/// Scrollable, centred image at an explicit scale (ports the `image_scroll` + `image_label` pair).
struct CalcImagePreview: NSViewRepresentable {
    let image: NSImage
    let displaySize: CGSize
    var onZoom: (_ zoomIn: Bool) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = CalcImageScrollView()
        let clip = CalcCenteringClipView()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.scrollerKnobStyle = .light
        scroll.appearance = NSAppearance(named: .darkAqua)
        scroll.documentView = CalcImageCanvas()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let scroll = scroll as? CalcImageScrollView, let canvas = scroll.documentView as? CalcImageCanvas else { return }
        scroll.onZoom = onZoom
        let imageChanged = canvas.image !== image
        canvas.image = image
        canvas.setFrameSize(displaySize)
        if imageChanged { canvas.scroll(.zero) }
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
