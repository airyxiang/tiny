import Foundation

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
