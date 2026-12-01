import AppKit
import SwiftUI

/// Ports `EDITOR_TOOLBAR_BUTTON_STYLE`: flat 22pt buttons with checked / pressed / disabled states.
struct CalcToolbarButtonStyle: ButtonStyle {
    enum Tint { case blue, orange }

    var checked = false
    var tint: Tint = .blue
    var width: CGFloat?
    var minWidth: CGFloat?

    func makeBody(configuration: Configuration) -> some View {
        CalcToolbarButtonBody(configuration: configuration, style: self)
    }
}

private struct CalcToolbarButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let style: CalcToolbarButtonStyle
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    private var fill: Color {
        if !isEnabled { return Color.white.opacity(0.03) }
        if style.checked {
            return style.tint == .blue ? Color(red: 10 / 255, green: 132 / 255, blue: 1).opacity(0.24)
                : Color(red: 1, green: 159 / 255, blue: 10 / 255).opacity(0.22)
        }
        if configuration.isPressed { return Color.white.opacity(0.18) }
        return hovering ? Theme.surfaceHover : Theme.surface
    }

    private var stroke: Color {
        if !isEnabled { return Color.white.opacity(0.08) }
        if style.checked {
            return style.tint == .blue ? Color(red: 10 / 255, green: 132 / 255, blue: 1).opacity(0.72)
                : Color(red: 1, green: 159 / 255, blue: 10 / 255).opacity(0.70)
        }
        return Theme.border
    }

    private var foreground: Color {
        if !isEnabled { return Theme.textMuted }
        if style.checked {
            return style.tint == .orange ? Color(red: 1, green: 214 / 255, blue: 153 / 255).opacity(0.98) : Theme.textPrimary
        }
        return (configuration.isPressed || hovering) ? Theme.textPrimary : Theme.textSecondary
    }

    var body: some View {
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(foreground)
            .padding(.horizontal, style.width == nil ? 10 : 0)
            .frame(width: style.width)
            .frame(minWidth: style.minWidth)
            .frame(height: 22)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.radiusSM, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusSM, style: .continuous).stroke(stroke, lineWidth: 1))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Ports `CONVERSION_SECTION_STYLE` toggle buttons (arrow + bold title on a surface strip).
struct CalcSectionHeader: View {
    let title: String
    let expanded: Bool
    var tooltip: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 14)
                Text(title).font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading)
            .background(hovering ? Theme.surfaceHover : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusSM, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusSM, style: .continuous).stroke(Theme.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tooltip ?? "")
    }
}

private final class CalcDoubleClickField: NSTextField {
    var onDoubleClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, onDoubleClick != nil {
            onDoubleClick?()
            return
        }
        super.mouseDown(with: event)
    }
}

/// Read-only, selectable single-line value (stands in for a read-only `QLineEdit`).
struct CalcValueField: NSViewRepresentable {
    let value: String
    var color: NSColor
    var toolTip: String?
    var onDoubleClick: (() -> Void)?

    func makeNSView(context: Context) -> NSTextField {
        let field = CalcDoubleClickField(labelWithString: "")
        field.isSelectable = true
        field.isBordered = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 13)
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.appearance = NSAppearance(named: .darkAqua)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        guard let field = field as? CalcDoubleClickField else { return }
        if field.stringValue != value { field.stringValue = value }
        field.textColor = color
        field.toolTip = toolTip
        field.onDoubleClick = onDoubleClick
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 100, height: 17)
    }
}

/// One row value of a conversion section (`CONVERSION_STYLE`).
struct CalcConversionField: View {
    let label: String
    let value: String
    let onCopy: () -> Void

    var body: some View {
        CalcValueField(
            value: value,
            color: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1),
            toolTip: "双击复制 \(label)",
            onDoubleClick: onCopy
        )
        .frame(height: 17)
        .padding(5)
        .background(Color.black.opacity(100 / 255), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color(red: 0x55 / 255, green: 0x55 / 255, blue: 0x55 / 255), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onCopy)
        .help(UIStrings.text("双击复制 \(label)", "Double-click to copy \(label)"))
    }
}

/// Timestamp / UTC Time field (`#calculator_panel QLineEdit`).
struct CalcDateField: View {
    let title: String
    let placeholder: String
    let value: String
    let minWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.textPrimary)
            ZStack(alignment: .leading) {
                if value.isEmpty {
                    Text(placeholder).font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.35))
                }
                CalcValueField(value: value, color: NSColor(srgbRed: 170 / 255, green: 1, blue: 170 / 255, alpha: 0.95))
            }
            .frame(height: 17)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.inputFill, in: RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous).stroke(Theme.borderStrong, lineWidth: 1))
        }
        .frame(minWidth: minWidth)
    }
}

/// Collapsible section with a grid of labelled values.
struct CalcConversionSectionView: View {
    let section: ConversionSection
    let rows: [ConversionRow]
    let outputs: CalculatorLogic.Outputs
    let expanded: Bool
    let onToggle: () -> Void
    let onCopy: (_ label: String, _ value: String) -> Void

    var body: some View {
        VStack(spacing: 4) {
            CalcSectionHeader(
                title: section.title,
                expanded: expanded,
                tooltip: (expanded ? "收起" : "展开") + section.title,
                action: onToggle
            )
            if expanded {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    ForEach(rows) { row in
                        let value = outputs[keyPath: row.value]
                        GridRow {
                            Text(row.label).font(.system(size: 13)).foregroundStyle(Color.white)
                            CalcConversionField(label: row.label, value: value) { onCopy(row.label, value) }
                        }
                    }
                }
                .padding(EdgeInsets(top: 4, leading: 8, bottom: 8, trailing: 0))
            }
        }
    }
}
