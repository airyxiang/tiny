import SwiftUI
import AppKit

extension AppAppearance {
    var nativeAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum Theme {
    // Resolve against the drawing appearance so cached colors update with macOS.
    static func native(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }

    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: native(light: light, dark: dark))
    }

    static let ink = adaptive(light: 0x1D1D1F, dark: 0xFFFFFF)
    static let accent = adaptive(light: 0x246BDB, dark: 0x579DFF)
    static let accentSelected = adaptive(light: 0xDAE9FF, dark: 0x233348)
    static let card = adaptive(light: 0xFFFFFF, dark: 0x232428)
    static let cardHover = adaptive(light: 0xE9EFF9, dark: 0x2C2D32)
    static let toolbar = adaptive(light: 0xEBEDF2, dark: 0x292B31)
    static let history = adaptive(light: 0xF0F2F5, dark: 0x1D1F24)
    static let sidebar = adaptive(light: 0xF8F9FC, dark: 0x262830)
    static let tools = adaptive(light: 0xF0F2F6, dark: 0x22242A)
    static let result = adaptive(light: 0xFFFFFF, dark: 0x151A20)
    static let translation = adaptive(light: 0xE8F1FF, dark: 0x19232F)
    static let translatedText = adaptive(light: 0x184881, dark: 0xC4DFFF)
    static let mint = adaptive(light: 0x126A51, dark: 0x93E6C0)

    private static let textPalette = (adaptive(light: 0xEEF5FF, dark: 0x232D3D), adaptive(light: 0x235CAD, dark: 0x82B1FF))
    private static let urlPalette = (adaptive(light: 0xF4EFFF, dark: 0x30283F), adaptive(light: 0x6941A6, dark: 0xBA99FF))
    private static let imagePalette = (adaptive(light: 0xE7F6EF, dark: 0x20342F), adaptive(light: 0x12694F, dark: 0x68D5AB))
    private static let filePalette = (adaptive(light: 0xFFF4E5, dark: 0x382F24), adaptive(light: 0x8A500E, dark: 0xF2BB76))

    static func palette(_ type: ClipboardContentType) -> (fill: Color, tint: Color) {
        switch type {
        case .text: textPalette
        case .url: urlPalette
        case .image: imagePalette
        case .file: filePalette
        }
    }

    static let divider = adaptive(light: 0xD6DAE2, dark: 0x303238)
    static let success = adaptive(light: 0x147547, dark: 0x43C781)
    static let warning = adaptive(light: 0x945000, dark: 0xF5A64A)
    static let danger = adaptive(light: 0xBB2A25, dark: 0xFF625A)
    static let panelOpaqueBackground = adaptive(light: 0xF5F6F8, dark: 0x17181C)
    static let panelBackground = panelOpaqueBackground.opacity(0.94)
    static let panelBorder = ink.opacity(0.16)
    static let panelRadius: CGFloat = 16
    static let surface = ink.opacity(0.06)
    static let surfaceHover = ink.opacity(0.12)
    static let control = ink.opacity(0.10)
    static let controlHover = ink.opacity(0.16)
    static let border = ink.opacity(0.14)
    static let borderStrong = ink.opacity(0.18)
    static let sectionRadius: CGFloat = 12

    static let textPrimary = adaptive(light: 0x1D1D1F, dark: 0xF2F2F4)
    static let textSecondary = adaptive(light: 0x686D78, dark: 0x999CA5)
    static let textMuted = ink.opacity(0.40)
    static let monoGreen = adaptive(light: 0x116538, dark: 0xAAFFAA).opacity(0.95)
    static let inputFill = adaptive(light: 0xFFFFFF, dark: 0x000000).opacity(0.35)
    static let dialog = adaptive(light: 0xF5F6F8, dark: 0x3D3D3D)
    static let banner = adaptive(light: 0xFFFFFF, dark: 0x1C1C1E)
    static let alertRed = adaptive(light: 0xBB2A25, dark: 0xFF453A)
    static let toggleBlue = adaptive(light: 0x246BDB, dark: 0x0A84FF)
    static let toggleOrange = adaptive(light: 0xCB7300, dark: 0xFF9F0A)
    static let lockedText = adaptive(light: 0x713900, dark: 0xFFD699)
    static let popup = adaptive(light: 0xFFFFFF, dark: 0x26262A)
    static let editorBackground = adaptive(light: 0xFFFFFF, dark: 0x14161B)
    static let editorSelection = native(light: 0xBBD8FF, dark: 0x214283)
    static let lineNumber = native(light: 0x686D78, dark: 0x787878)

    static let radiusSM: CGFloat = 6
    static let radiusMD: CGFloat = 10
    static let radiusLG: CGFloat = 14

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

/// Shared panel buttons and accent actions.
struct PanelButtonStyle: ButtonStyle {
    var prominent = false
    var radius: CGFloat = Theme.radiusMD
    var checked = false
    func makeBody(configuration: Configuration) -> some View {
        let fill = checked ? Theme.ink.opacity(0.20) : (configuration.isPressed ? Theme.controlHover : Theme.control)
        return configuration.label
            .foregroundStyle(prominent ? Color.white : Theme.textPrimary)
            .background(prominent ? Theme.accent : fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Shared panel text field.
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
