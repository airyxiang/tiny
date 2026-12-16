import SwiftUI
import AppKit

enum Theme {
    private static func rgb(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    static let accent = rgb(0x579DFF)
    static let accentSelected = rgb(0x233348)
    static let accentNS = NSColor(accent)
    static let card = rgb(0x232428)
    static let cardHover = rgb(0x2C2D32)
    static let toolbar = rgb(0x292B31)
    static let history = rgb(0x1D1F24)
    static let sidebar = rgb(0x262830)
    static let tools = rgb(0x22242A)
    static let result = rgb(0x151A20)
    static let translation = rgb(0x19232F)
    static let translatedText = rgb(0xC4DFFF)
    static let mint = rgb(0x93E6C0)

    static func palette(_ type: ClipboardContentType) -> (fill: Color, tint: Color) {
        switch type {
        case .text: (rgb(0x232D3D), rgb(0x82B1FF))
        case .url: (rgb(0x30283F), rgb(0xBA99FF))
        case .image: (rgb(0x20342F), rgb(0x68D5AB))
        case .file: (rgb(0x382F24), rgb(0xF2BB76))
        }
    }

    static let divider = rgb(0x303238)
    static let success = rgb(0x43C781)
    static let warning = rgb(0xF5A64A)
    static let danger = rgb(0xFF625A)
    static let panelOpaqueBackground = rgb(0x17181C)
    static let panelBackground = panelOpaqueBackground.opacity(0.94)
    static let panelBorder = Color.white.opacity(0.16)
    static let panelRadius: CGFloat = 16
    static let surface = Color.white.opacity(0.06)
    static let surfaceHover = Color.white.opacity(0.12)
    static let control = Color.white.opacity(0.10)
    static let controlHover = Color.white.opacity(0.16)
    static let border = Color.white.opacity(0.14)
    static let borderStrong = Color.white.opacity(0.18)
    static let sectionRadius: CGFloat = 12

    static let textPrimary = rgb(0xF2F2F4)
    static let textSecondary = rgb(0x999CA5)
    static let textMuted = Color.white.opacity(0.40)
    static let monoGreen = Color(red: 170 / 255, green: 1, blue: 170 / 255).opacity(0.95)
    static let inputFill = Color.black.opacity(0.35)

    static let radiusSM: CGFloat = 6
    static let radiusMD: CGFloat = 10
    static let radiusLG: CGFloat = 14

    /// Dark popup (menus, combo lists): #26262a
    static let popup = Color(red: 0x26 / 255, green: 0x26 / 255, blue: 0x2a / 255)
    static let editorBackground = rgb(0x14161B)

    static let trafficClose = Color(red: 0xFC / 255, green: 0x57 / 255, blue: 0x53 / 255)
    static let trafficMin = Color(red: 0xFD / 255, green: 0xBC / 255, blue: 0x40 / 255)
    static let trafficMax = Color(red: 0x33 / 255, green: 0xC7 / 255, blue: 0x48 / 255)

    static let mono = Font.system(size: 12, design: .monospaced)

}

/// Compact actions shared across headers, history cards and the editor.
struct PanelAction: View {
    let icon: String
    let title: String
    var active = false
    var confirmsCopy = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        Button {
            action()
            if confirmsCopy { copied = true }
        } label: {
            Image(systemName: copied ? "checkmark" : icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(copied ? Theme.success : active ? Theme.accent : hovering ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: 26, height: 25)
                .background(active ? Theme.accent.opacity(0.15) : hovering ? Theme.control : .clear,
                            in: RoundedRectangle(cornerRadius: Theme.radiusSM))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .milliseconds(800))
            if !Task.isCancelled { copied = false }
        }
    }
}

struct SectionHeading: View {
    let title: String
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(title).foregroundStyle(Theme.textPrimary)
        }
        .font(.system(size: 14, weight: .semibold))
        .lineLimit(1)
    }
}

extension View {
    func panelSurface(_ fill: Color = Theme.tools) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous)
        return background(fill, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.border))
    }
}

/// Rounded "surface" container used by every section.
struct SurfaceBackground: ViewModifier {
    var radius: CGFloat = Theme.sectionRadius
    func body(content: Content) -> some View {
        content
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }
}

extension View {
    func surface(radius: CGFloat = Theme.sectionRadius) -> some View { modifier(SurfaceBackground(radius: radius)) }
}

/// Flat translucent button like the Python `QPushButton` (transparent, hover white 10%).
struct PanelButtonStyle: ButtonStyle {
    var fill: Color = Theme.control
    var radius: CGFloat = Theme.radiusMD
    var checked = false
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.textPrimary)
            .background((checked ? Color.white.opacity(0.20) : (configuration.isPressed ? Theme.controlHover : fill)), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Dark text field matching the Python `QLineEdit` styles.
struct PanelFieldStyle: TextFieldStyle {
    var mono = false
    var fill = Theme.control
    var foreground = Theme.textPrimary
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(mono ? Theme.mono : .body)
            .foregroundStyle(foreground)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous).stroke(Theme.borderStrong, lineWidth: 1))
    }
}
