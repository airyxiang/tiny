import Foundation

enum AppAppearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: UIStrings.text("跟随系统", "System")
        case .light: UIStrings.text("亮色", "Light")
        case .dark: UIStrings.text("暗色", "Dark")
        }
    }
}

enum AppLanguage: String, CaseIterable {
    case chinese = "zh-Hans"
    case english = "en"
    var title: String { self == .chinese ? "中文" : "English" }
}

enum UIStrings {
    static var language: AppLanguage = .chinese
    static func text(_ chinese: String, _ english: String) -> String { language == .chinese ? chinese : english }
}

struct AppSettings: Equatable {
    var maxItems = 100
    var hotkey = "<ctrl>+<alt>+<cmd>+i"
    var sensitiveKeywords: [String] = []
    var sensitivePanelHidden = true
    var sensitiveIndicatorEnabled = true
    var sensitiveIndicatorCorner = "bottom-right"
    var shiftEnterPlain = true
    var windowPinned = true
    var calculatorEnabled = false
    var mfaEnabled = true
    var favoritesEnabled = true
    var windowOpacity = 80
    var appearance: AppAppearance = .system
    var language: AppLanguage = .chinese
    var historyWidthRatio = 0.70
    var calculatorHeightRatio = 0.40
    var editorWidthRatio = 0.50
    var languageToolsWidthRatio = 0.50

    static let keys = (
        maxItems: "max_items",
        hotkey: "show_hotkey",
        onboardingShown: "onboarding_shown",
        sensitiveKeywords: "sensitive_keywords",
        sensitivePanelHidden: "sensitive_panel_hidden",
        sensitiveIndicatorEnabled: "sensitive_indicator_enabled",
        sensitiveIndicatorCorner: "sensitive_indicator_corner",
        shiftEnterPlain: "shift_enter_plain",
        windowPinned: "window_pinned",
        windowOpacity: "window_opacity",
        appearance: "ui_appearance",
        language: "ui_language",
        historyWidthRatio: "layout_history_width_ratio",
        calculatorHeightRatio: "layout_calculator_height_ratio",
        editorWidthRatio: "layout_editor_width_ratio",
        languageToolsWidthRatio: "layout_language_tools_width_ratio"
    )

    static let validCorners: Set<String> = ["top-left", "top-right", "bottom-left", "bottom-right"]

    /// Reads every setting from the database, applying the same defaults/decoding as the Python `SettingsService`.
    static func load(from database: Database) -> AppSettings {
        var settings = AppSettings()
        func raw(_ key: String) -> String? { (try? database.setting(key)) ?? nil }
        func flag(_ key: String, default value: Bool) -> Bool { raw(key).map { $0 != "0" } ?? value }

        if let value = raw(keys.maxItems).flatMap({ Int($0) }) { settings.maxItems = value }
        if let value = raw(keys.hotkey), !value.isEmpty { settings.hotkey = value }
        if let data = raw(keys.sensitiveKeywords)?.data(using: .utf8),
           let list = try? JSONDecoder().decode([String].self, from: data) {
            settings.sensitiveKeywords = list
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        settings.sensitivePanelHidden = flag(keys.sensitivePanelHidden, default: true)
        settings.sensitiveIndicatorEnabled = flag(keys.sensitiveIndicatorEnabled, default: true)
        if let corner = raw(keys.sensitiveIndicatorCorner), validCorners.contains(corner) {
            settings.sensitiveIndicatorCorner = corner
        }
        settings.shiftEnterPlain = flag(keys.shiftEnterPlain, default: true)
        settings.windowPinned = flag(keys.windowPinned, default: true)
        if let value = raw(keys.windowOpacity).flatMap({ Int($0) }) {
            settings.windowOpacity = min(100, max(20, value))
        }
        if let value = raw(keys.appearance), let appearance = AppAppearance(rawValue: value) { settings.appearance = appearance }
        if let value = raw(keys.language), let language = AppLanguage(rawValue: value) { settings.language = language }
        if let value = raw(keys.historyWidthRatio).flatMap({ Double($0) }), value.isFinite { settings.historyWidthRatio = min(0.95, max(0.05, value)) }
        if let value = raw(keys.calculatorHeightRatio).flatMap({ Double($0) }), value.isFinite { settings.calculatorHeightRatio = min(0.95, max(0.05, value)) }
        if let value = raw(keys.editorWidthRatio).flatMap({ Double($0) }), value.isFinite { settings.editorWidthRatio = min(0.95, max(0.05, value)) }
        if let value = raw(keys.languageToolsWidthRatio).flatMap({ Double($0) }), value.isFinite { settings.languageToolsWidthRatio = min(0.95, max(0.05, value)) }
        settings.calculatorEnabled = flag("feature_calculator", default: false)
        settings.mfaEnabled = flag("feature_mfa", default: true)
        settings.favoritesEnabled = flag("feature_favorites", default: true)
        return settings
    }
}
