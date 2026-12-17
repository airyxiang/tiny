import Foundation

/// Immutable rules shared by the clipboard monitor, storage and history filters.
final class SensitiveMatcher: Sendable {
    private struct Rule: Sendable {
        let label: String
        let needle: String
        let requiresBoundary: Bool

        static func isWordCharacter(_ c: Character) -> Bool {
            c.isASCII && (c.isLetter || c.isNumber)
        }

        func matches(_ text: String) -> Bool {
            guard requiresBoundary else { return text.contains(needle) }
            // Separators such as "_" and "-" keep API_KEY and --key searchable.
            var start = text.startIndex
            while let hit = text.range(of: needle, options: .literal, range: start..<text.endIndex) {
                let left = hit.lowerBound == text.startIndex || !Self.isWordCharacter(text[text.index(before: hit.lowerBound)])
                let right = hit.upperBound == text.endIndex || !Self.isWordCharacter(text[hit.upperBound])
                if left && right { return true }
                start = hit.upperBound
            }
            return false
        }
    }

    private let rules: [Rule]
    var isEmpty: Bool { rules.isEmpty }

    init(_ keywords: [String]) {
        var seen = Set<String>()
        rules = keywords.compactMap { keyword in
            let label = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            let needle = label.lowercased()
            guard !needle.isEmpty, seen.insert(needle).inserted else { return nil }
            return Rule(label: label, needle: needle, requiresBoundary: needle.allSatisfy(Rule.isWordCharacter))
        }
    }

    func matches(normalized text: String) -> Bool {
        rules.contains { $0.matches(text) }
    }

    func matchingKeywords(in text: String) -> [String] {
        let normalized = text.lowercased()
        return rules.compactMap { $0.matches(normalized) ? $0.label : nil }
    }
}
