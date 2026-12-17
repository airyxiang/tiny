import Foundation

struct SettingsDraft: Equatable {
    var hotkey: String
    var maxItems: Int
    var sensitiveKeywords: [String]
    var sensitivePanelHidden: Bool
    var sensitiveIndicatorEnabled: Bool
    var sensitiveIndicatorCorner: String
    var shiftEnterPlain: Bool
    var calculatorEnabled: Bool
    var mfaEnabled: Bool
    var favoritesEnabled: Bool
    var windowOpacity: Int
    var appearance: AppAppearance
    var language: AppLanguage
    var historyWidthRatio: Double
    var calculatorHeightRatio: Double
    var editorWidthRatio: Double
    var languageToolsWidthRatio: Double

    init(_ settings: AppSettings) {
        hotkey = settings.hotkey
        maxItems = settings.maxItems
        sensitiveKeywords = settings.sensitiveKeywords
        sensitivePanelHidden = settings.sensitivePanelHidden
        sensitiveIndicatorEnabled = settings.sensitiveIndicatorEnabled
        sensitiveIndicatorCorner = settings.sensitiveIndicatorCorner
        shiftEnterPlain = settings.shiftEnterPlain
        calculatorEnabled = settings.calculatorEnabled
        mfaEnabled = settings.mfaEnabled
        favoritesEnabled = settings.favoritesEnabled
        windowOpacity = settings.windowOpacity
        appearance = settings.appearance
        language = settings.language
        historyWidthRatio = settings.historyWidthRatio
        calculatorHeightRatio = settings.calculatorHeightRatio
        editorWidthRatio = settings.editorWidthRatio
        languageToolsWidthRatio = settings.languageToolsWidthRatio
    }

    static func keywords(fromText text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
