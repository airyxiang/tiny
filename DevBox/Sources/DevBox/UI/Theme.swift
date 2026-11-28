import SwiftUI
import AppKit

/// Visual tokens ported 1:1 from the Python app (`ui/tokens.py` + `ui/styles.py`).
/// All UI must reference these instead of hard-coding colors / radii.
enum Theme {
    static let accent = Color(red: 10 / 255, green: 132 / 255, blue: 1)
    static let accentSelected = accent.opacity(0.70)
    static let accentNS = NSColor(srgbRed: 10 / 255, green: 132 / 255, blue: 1, alpha: 1)

    /// `#background`: rgba(28,28,30,0.88), 1px border white 16%, radius 14
    static let panelBackground = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255).opacity(0.88)
    static let panelOpaqueBackground = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let panelBorder = Color.white.opacity(0.16)
    static let panelRadius: CGFloat = 14

    /// Section surface (history list, MFA, favorites, calculator): white 6% + border white 14%, radius 12
    static let surface = Color.white.opacity(0.06)
    static let surfaceHover = Color.white.opacity(0.12)
    static let control = Color.white.opacity(0.10)
    static let controlHover = Color.white.opacity(0.16)
    static let border = Color.white.opacity(0.14)
    static let borderStrong = Color.white.opacity(0.18)
    static let sectionRadius: CGFloat = 12

    static let textPrimary = Color.white.opacity(0.92)
    static let textSecondary = Color.white.opacity(0.55)
    static let textMuted = Color.white.opacity(0.40)
    static let monoGreen = Color(red: 170 / 255, green: 1, blue: 170 / 255).opacity(0.95)
    static let inputFill = Color.black.opacity(0.35)

    static let radiusSM: CGFloat = 6
    static let radiusMD: CGFloat = 10
    static let radiusLG: CGFloat = 14

    /// Dark popup (menus, combo lists): #26262a
    static let popup = Color(red: 0x26 / 255, green: 0x26 / 255, blue: 0x2a / 255)
    static let editorBackground = Color(red: 0x3a / 255, green: 0x3a / 255, blue: 0x3a / 255)

    static let trafficClose = Color(red: 0xFC / 255, green: 0x57 / 255, blue: 0x53 / 255)
    static let trafficMin = Color(red: 0xFD / 255, green: 0xBC / 255, blue: 0x40 / 255)
    static let trafficMax = Color(red: 0x33 / 255, green: 0xC7 / 255, blue: 0x48 / 255)

    static let mono = Font.system(size: 12, design: .monospaced)

    /// Card background per content type (list delegate paints dark text on these light fills).
    static func cardColor(for type: ClipboardContentType, pinned: Bool) -> Color {
        let base: (Double, Double, Double)
        switch type {
        case .text: base = (0xE8, 0xF0, 0xFE)
        case .image: base = (0xE6, 0xF4, 0xEA)
        case .url: base = (0xF3, 0xE8, 0xFD)
        case .file: base = (0xFE, 0xF3, 0xE2)
        }
        var (r, g, b) = base
        if pinned { // blend 25% toward #FFF2CC
            r = r * 0.75 + 0xFF * 0.25; g = g * 0.75 + 0xF2 * 0.25; b = b * 0.75 + 0xCC * 0.25
        }
        return Color(red: r / 255, green: g / 255, blue: b / 255).opacity(210 / 255)
    }
    static let cardText = Color(red: 0x1f / 255, green: 0x1f / 255, blue: 0x1f / 255)
    static let cardSubtitle = Color(red: 0x4A / 255, green: 0x4A / 255, blue: 0x4A / 255)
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
