import AppKit
import SwiftUI

private enum DiffPalette {
    static func fill(_ kind: DiffKind) -> NSColor? {
        switch kind {
        case .equal: nil
        case .replace: NSColor(srgbRed: 220 / 255, green: 180 / 255, blue: 60 / 255, alpha: 70 / 255)
        case .delete: NSColor(srgbRed: 220 / 255, green: 80 / 255, blue: 80 / 255, alpha: 70 / 255)
        case .insert: NSColor(srgbRed: 48 / 255, green: 160 / 255, blue: 90 / 255, alpha: 70 / 255)
        case .pad: NSColor(white: 0, alpha: 18 / 255)
        }
    }
    static let intra = NSColor(srgbRed: 220 / 255, green: 40 / 255, blue: 40 / 255, alpha: 150 / 255)
    static let editorBackground = NSColor(srgbRed: 0xfa / 255, green: 0xfa / 255, blue: 0xfa / 255, alpha: 1)
    static let editorText = NSColor(srgbRed: 0x1f / 255, green: 0x1f / 255, blue: 0x1f / 255, alpha: 1)
    static let editorBorder = NSColor(srgbRed: 0xe0 / 255, green: 0xe0 / 255, blue: 0xe0 / 255, alpha: 1)
}

struct DiffDialog: View {
    let left: String
    let right: String
    var leftTitle = "拖动项"
    var rightTitle = "被覆盖项"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                header(leftTitle, side: "左")
                header(rightTitle, side: "右")
            }
            DiffPane(left: left, right: right)
            HStack {
                Spacer()
                Button(UIStrings.text("关闭", "Close")) { dismiss() }
                    .buttonStyle(PanelButtonStyle()).padding(.horizontal, 16).padding(.vertical, 6)
                    .keyboardShortcut("w", modifiers: .command)
            }
        }
        .padding(16)
        .frame(minWidth: 700, idealWidth: 900, minHeight: 440, idealHeight: 560)
        .background(Color(white: 0.30))
        .preferredColorScheme(.dark)
    }

    private func header(_ title: String, side: String) -> some View {
        HStack(spacing: 6) {
            Text(side).font(.system(size: 12)).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity)
    }
}

private struct DiffPane: NSViewRepresentable {
    let left: String
    let right: String

    func makeNSView(context: Context) -> DiffPaneView { DiffPaneView(left: left, right: right) }
    func updateNSView(_ view: DiffPaneView, context: Context) {}
}

/// Two side-by-side scroll views whose scroll offsets (both axes) are kept in sync.
final class DiffPaneView: NSView {
    private let leftScroll = NSScrollView()
    private let rightScroll = NSScrollView()
    private var syncing = false
    private static let gap: CGFloat = 8

    init(left: String, right: String) {
        super.init(frame: .zero)
        let rows = DiffEngine.rows(left: DiffEngine.lines(left), right: DiffEngine.lines(right))
        var leftLines: [DiffColumnView.Line] = [], rightLines: [DiffColumnView.Line] = []
        for row in rows {
            var lh: [Range<Int>] = [], rh: [Range<Int>] = []
            if row.leftKind == .replace, row.rightKind == .replace {
                (lh, rh) = DiffEngine.intraline(left: row.leftText, right: row.rightText)
            }
            leftLines.append(.init(text: row.leftText, kind: row.leftKind, highlights: lh))
            rightLines.append(.init(text: row.rightText, kind: row.rightKind, highlights: rh))
        }
        for (scroll, lines) in [(leftScroll, leftLines), (rightScroll, rightLines)] {
            scroll.hasVerticalScroller = true
            scroll.hasHorizontalScroller = true
            scroll.autohidesScrollers = true
            scroll.drawsBackground = true
            scroll.backgroundColor = DiffPalette.editorBackground
            scroll.borderType = .noBorder
            scroll.wantsLayer = true
            scroll.layer?.cornerRadius = 6
            scroll.layer?.masksToBounds = true
            scroll.layer?.borderWidth = 1
            scroll.layer?.borderColor = DiffPalette.editorBorder.cgColor
            scroll.appearance = NSAppearance(named: .aqua)
            scroll.documentView = DiffColumnView(lines: lines)
            scroll.contentView.postsBoundsChangedNotifications = true
            addSubview(scroll)
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(leftScrolled), name: NSView.boundsDidChangeNotification, object: leftScroll.contentView)
        center.addObserver(self, selector: #selector(rightScrolled), name: NSView.boundsDidChangeNotification, object: rightScroll.contentView)
    }

    required init?(coder: NSCoder) { fatalError() }
    deinit { NotificationCenter.default.removeObserver(self) }

    override func layout() {
        super.layout()
        let half = (bounds.width - Self.gap) / 2
        leftScroll.frame = NSRect(x: 0, y: 0, width: half, height: bounds.height)
        rightScroll.frame = NSRect(x: half + Self.gap, y: 0, width: half, height: bounds.height)
        for scroll in [leftScroll, rightScroll] {
            (scroll.documentView as? DiffColumnView)?.setMinimumWidth(scroll.contentSize.width)
        }
    }

    @objc private func leftScrolled() { mirror(from: leftScroll, to: rightScroll) }
    @objc private func rightScrolled() { mirror(from: rightScroll, to: leftScroll) }

    private func mirror(from source: NSScrollView, to target: NSScrollView) {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        target.contentView.scroll(to: source.contentView.bounds.origin)
        target.reflectScrolledClipView(target.contentView)
    }
}

final class DiffColumnView: NSView {
    struct Line {
        var text: String
        var kind: DiffKind
        var highlights: [Range<Int>]
    }

    private let lines: [Line]
    private let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private let rowHeight: CGFloat
    private let contentWidth: CGFloat
    private var minimumWidth: CGFloat = 0
    private static let inset: CGFloat = 8

    override var isFlipped: Bool { true }

    init(lines: [Line]) {
        self.lines = lines
        let advance = ("0" as NSString).size(withAttributes: [.font: font]).width
        rowHeight = ceil(font.ascender - font.descender + font.leading) + 2
        var widest = 0
        for line in lines {
            let columns = line.text.reduce(0) { $0 + ($1.isASCII ? 1 : 2) }
            widest = max(widest, columns)
        }
        contentWidth = CGFloat(widest) * advance + Self.inset * 2
        super.init(frame: NSRect(x: 0, y: 0, width: contentWidth, height: CGFloat(lines.count) * rowHeight + Self.inset))
    }

    required init?(coder: NSCoder) { fatalError() }

    func setMinimumWidth(_ width: CGFloat) {
        minimumWidth = width
        setFrameSize(NSSize(width: max(contentWidth, width), height: frame.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        DiffPalette.editorBackground.setFill()
        dirtyRect.fill()
        guard !lines.isEmpty else { return }
        let first = max(0, Int((dirtyRect.minY - Self.inset / 2) / rowHeight))
        let last = min(lines.count - 1, Int((dirtyRect.maxY - Self.inset / 2) / rowHeight))
        guard first <= last else { return }
        for index in first...last {
            let line = lines[index]
            let y = Self.inset / 2 + CGFloat(index) * rowHeight
            if let fill = DiffPalette.fill(line.kind) {
                fill.setFill()
                NSRect(x: 0, y: y, width: bounds.width, height: rowHeight).fill()
            }
            guard !line.text.isEmpty else { continue }
            let attributed = NSMutableAttributedString(string: line.text, attributes: [.font: font, .foregroundColor: DiffPalette.editorText])
            for range in line.highlights {
                let characters = Array(line.text.indices)
                guard range.lowerBound < characters.count else { continue }
                let lower = characters[range.lowerBound]
                let upper = range.upperBound < characters.count ? characters[range.upperBound] : line.text.endIndex
                attributed.addAttribute(.backgroundColor, value: DiffPalette.intra, range: NSRange(lower..<upper, in: line.text))
            }
            attributed.draw(at: NSPoint(x: Self.inset, y: y + 1))
        }
    }
}
