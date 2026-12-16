import AppKit
import SwiftUI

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
        return Theme.textPrimary
    }

    var body: some View {
        configuration.label
            .font(.system(size: 12))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, style.width == nil ? 8 : 0)
            .frame(width: style.width)
            .frame(minWidth: style.minWidth)
            .frame(height: 25)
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
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 14)
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
            .background(hovering ? Theme.surfaceHover : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusSM, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusSM, style: .continuous).stroke(Theme.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help((expanded ? UIStrings.text("收起", "Collapse ") : UIStrings.text("展开", "Expand ")) + title)
    }
}

struct CalcConversionField: View {
    let label: String
    let value: String
    var labelWidth: CGFloat = 32
    var tint = Theme.mint
    var alwaysShowCopy = false
    let onCopy: () -> Void
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        Button {
            guard !value.isEmpty else { return }
            onCopy()
            copied = true
        } label: {
            HStack(spacing: 5) {
                Text(label).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).frame(width: labelWidth, alignment: .leading)
                HStack(spacing: 3) {
                    Text(value.isEmpty ? "—" : value)
                        .font(Theme.mono).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(value.isEmpty ? Theme.textMuted : tint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !value.isEmpty && (hovering || copied || alwaysShowCopy) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11)).foregroundStyle(copied ? Theme.success : Theme.textSecondary)
                    }
                }
                .padding(.horizontal, 6).frame(height: 23)
                .background(Theme.result, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(hovering ? tint : Theme.border))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!value.isEmpty)
        .onHover { hovering = $0 }
        .help(value.isEmpty ? "" : UIStrings.text("点击复制 ", "Click to copy ") + label)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .milliseconds(800))
            if !Task.isCancelled { copied = false }
        }
    }
}

struct CalcConversionSectionView: View {
    let section: ConversionSection
    let rows: [ConversionRow]
    let outputs: CalculatorLogic.Outputs
    let expanded: Bool
    let onToggle: () -> Void
    let onCopy: (_ label: String, _ value: String) -> Void

    var body: some View {
        VStack(spacing: 2) {
            CalcSectionHeader(title: section.title, expanded: expanded) {
                withAnimation(.easeOut(duration: 0.15)) { onToggle() }
            }
            if expanded {
                ForEach(rows) { row in
                    let value = outputs[keyPath: row.value]
                    CalcConversionField(label: row.label, value: value,
                                        labelWidth: section == .codec ? 104 : 58,
                                        tint: section == .numbers ? Theme.mint : Theme.translatedText) {
                        onCopy(row.label, value)
                    }
                }
            }
        }
    }
}
