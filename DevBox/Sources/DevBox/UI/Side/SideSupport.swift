import AppKit
import Foundation
import SwiftUI

enum FavoriteTag {
    static let maxLength = 20

    enum Validation: Equatable {
        case valid(String)
        case empty
        case tooLong

        var message: String? {
            switch self {
            case .valid: nil
            case .empty: UIStrings.text("输入不能为空", "Input cannot be empty")
            case .tooLong: UIStrings.text("标签长度应在1到20个字符之间。", "Tag must be between 1 and 20 characters.")
            }
        }
    }

    static func validate(_ raw: String) -> Validation {
        let tag = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if tag.isEmpty { return .empty }
        if tag.count > maxLength { return .tooLong }
        return .valid(tag)
    }

    /// Parses the drag payload from the history side: `item-id:<id>` text or raw `<id>` data.
    static func itemID(fromPayload payload: String) -> Int64? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.hasPrefix("item-id:") ? String(trimmed.dropFirst("item-id:".count)) : trimmed
        return Int64(digits)
    }

    static let dragTypeIdentifier = "application/x-item-id"
}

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

enum SensitiveCorner {
    static let all: [(value: String, title: String)] = [
        ("bottom-right", "右下"), ("top-right", "右上"), ("bottom-left", "左下"), ("top-left", "左上"),
    ]
    static func normalized(_ value: String) -> String { all.contains { $0.value == value } ? value : "bottom-right" }
}

extension Database {
    func updateFavoriteTags(_ id: Int64, tags: [String]) throws {
        let json = String(data: try JSONEncoder().encode(tags), encoding: .utf8) ?? "[]"
        try exec("UPDATE favorite_items SET tags=? WHERE id=?", bindings: [Self.text(1, json), Self.int(2, id)])
    }
}

extension AppState {
    func saveLayout() {
        let next = settings
        let keys = AppSettings.keys
        try? database.setSetting(keys.historyWidthRatio, String(next.historyWidthRatio))
        try? database.setSetting(keys.calculatorHeightRatio, String(next.calculatorHeightRatio))
        try? database.setSetting(keys.editorWidthRatio, String(next.editorWidthRatio))
        try? database.setSetting(keys.languageToolsWidthRatio, String(next.languageToolsWidthRatio))
    }

    /// Validates the tag then stores history item `itemID` as a favorite. Returns the validation outcome.
    @discardableResult
    func addFavorite(itemID: Int64, tag: String) -> FavoriteTag.Validation {
        let result = FavoriteTag.validate(tag)
        guard case .valid(let value) = result else { return result }
        try? database.addFavorite(from: itemID, tags: [value])
        reloadFavorites()
        return result
    }

    @discardableResult
    func renameFavorite(_ item: ClipboardItem, to tag: String) -> FavoriteTag.Validation {
        let result = FavoriteTag.validate(tag)
        guard case .valid(let value) = result else { return result }
        try? database.updateFavoriteTags(item.id, tags: [value])
        reloadFavorites()
        return result
    }

    func removeFavoriteItem(_ item: ClipboardItem) {
        try? database.removeFavorite(item.id)
        if selectedFavoriteID == item.id { selectedFavoriteID = nil }
        reloadFavorites()
    }

    func addMFASecret(issuer: String, secret: String, name: String) throws {
        let issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try database.addMFA(name: name.isEmpty ? issuer : name, secret: secret, issuer: issuer)
        reloadMFA()
    }

    func removeMFASecret(_ secret: MFASecret) {
        try? database.removeMFA(secret.id)
        reloadMFA()
    }

    /// Copies a one-time code without recording it in history (goes through `copy`, which suppresses capture).
    func copyMFACode(_ code: String) {
        copy(ClipboardItem(id: 0, content: code, contentType: .text, timestamp: Date(), tags: [], pinned: false, encrypted: false, contentHash: nil))
        showToast(UIStrings.text("2FA 验证码已复制", "2FA code copied"))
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
