import Foundation

enum TranslationOutcome: Equatable {
    case ok(String)
    case cancelled
    case unsupported
    case downloadRequired
    case failed(String)
}

protocol TextTranslating: AnyObject {
    func translate(text: String, source: String, target: String) async -> TranslationOutcome
}

/// Chinese <-> English direction choice for the translation tool.
enum TranslationDirection {
    static func containsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3400...0x4DBF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }

    static func languages(for text: String, swapped: Bool) -> (source: String, target: String) {
        let chineseSource = containsHan(text) != swapped
        return chineseSource ? ("zh-Hans", "en") : ("en", "zh-Hans")
    }

    static func label(for text: String, swapped: Bool) -> String {
        languages(for: text, swapped: swapped).source == "zh-Hans"
            ? UIStrings.text("中 → 英", "ZH → EN") : UIStrings.text("英 → 中", "EN → ZH")
    }
}
