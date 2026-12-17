import Foundation

extension AppState {
    func saveLayout() {
        let next = settings
        let keys = AppSettings.keys
        try? database.transaction {
            try database.setSetting(keys.historyWidthRatio, String(next.historyWidthRatio))
            try database.setSetting(keys.calculatorHeightRatio, String(next.calculatorHeightRatio))
            try database.setSetting(keys.editorWidthRatio, String(next.editorWidthRatio))
            try database.setSetting(keys.languageToolsWidthRatio, String(next.languageToolsWidthRatio))
        }
    }

    /// Persists the draft (only keys that changed), re-reads settings, and asks the app to rebind the hotkey.
    func applySettingsDraft(_ draft: SettingsDraft) {
        let old = settings
        func put(_ key: String, _ value: String) { try? database.setSetting(key, value) }
        func flag(_ value: Bool) -> String { value ? "1" : "0" }
        let keys = AppSettings.keys

        if draft.maxItems != old.maxItems { put(keys.maxItems, String(draft.maxItems)) }
        if draft.sensitiveKeywords != old.sensitiveKeywords,
           let data = try? JSONEncoder().encode(draft.sensitiveKeywords), let json = String(data: data, encoding: .utf8) {
            put(keys.sensitiveKeywords, json)
        }
        if draft.sensitivePanelHidden != old.sensitivePanelHidden { put(keys.sensitivePanelHidden, flag(draft.sensitivePanelHidden)) }
        if draft.sensitiveIndicatorEnabled != old.sensitiveIndicatorEnabled { put(keys.sensitiveIndicatorEnabled, flag(draft.sensitiveIndicatorEnabled)) }
        if draft.sensitiveIndicatorCorner != old.sensitiveIndicatorCorner { put(keys.sensitiveIndicatorCorner, SensitiveCorner.normalized(draft.sensitiveIndicatorCorner)) }
        if draft.shiftEnterPlain != old.shiftEnterPlain { put(keys.shiftEnterPlain, flag(draft.shiftEnterPlain)) }
        if draft.calculatorEnabled != old.calculatorEnabled { put("feature_calculator", flag(draft.calculatorEnabled)) }
        if draft.mfaEnabled != old.mfaEnabled { put("feature_mfa", flag(draft.mfaEnabled)) }
        if draft.favoritesEnabled != old.favoritesEnabled { put("feature_favorites", flag(draft.favoritesEnabled)) }
        if draft.windowOpacity != old.windowOpacity { put(keys.windowOpacity, String(draft.windowOpacity)) }
        if draft.appearance != old.appearance { put(keys.appearance, draft.appearance.rawValue) }
        if draft.language != old.language { put(keys.language, draft.language.rawValue) }
        if draft.historyWidthRatio != old.historyWidthRatio { put(keys.historyWidthRatio, String(draft.historyWidthRatio)) }
        if draft.calculatorHeightRatio != old.calculatorHeightRatio { put(keys.calculatorHeightRatio, String(draft.calculatorHeightRatio)) }
        if draft.editorWidthRatio != old.editorWidthRatio { put(keys.editorWidthRatio, String(draft.editorWidthRatio)) }
        if draft.languageToolsWidthRatio != old.languageToolsWidthRatio { put(keys.languageToolsWidthRatio, String(draft.languageToolsWidthRatio)) }
        reloadSettings()

        let hotkey = draft.hotkey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hotkey.isEmpty, hotkey != old.hotkey {
            NotificationCenter.default.post(name: .devBoxHotkeyChanged, object: hotkey)
        }
    }
}
