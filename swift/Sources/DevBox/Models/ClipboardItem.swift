import Foundation

struct ClipboardItem: Identifiable, Hashable {
    var id: Int64
    let content: String
    let contentType: ClipboardContentType
    var timestamp: Date
    let tags: [String]
    var pinned: Bool
    var encrypted: Bool
    var contentHash: String?

    // Immutable content and tags let reordered copies share derived data.
    private let cache = Derived()
    // The cache must not affect value equality or hashing of a ClipboardItem.
    private final class Derived: Hashable {
        static func == (lhs: Derived, rhs: Derived) -> Bool { true }
        func hash(into hasher: inout Hasher) {}
        var normalized: String?
        var tags: String?
        var sensitive: (keywords: [String], matches: Bool)?
        var paths: [String]?
        var previews: [HistoryViewMode: String] = [:]
    }

    @MainActor var searchText: String {
        if let value = cache.normalized { return value }
        let value = content.lowercased()
        cache.normalized = value
        return value
    }

    @MainActor var searchTags: String {
        if let value = cache.tags { return value }
        let value = ("[" + tags.map { "'\($0)'" }.joined(separator: ", ") + "]").lowercased()
        cache.tags = value
        return value
    }

    @MainActor func cacheSensitivity(_ normalized: String, keywords: [String], matches: Bool) {
        cache.normalized = normalized
        cache.sensitive = (keywords, matches)
    }

    @MainActor func matchesSensitive(_ keywords: [String]) -> Bool {
        guard isTextual, !content.isEmpty, !keywords.isEmpty else { return false }
        if let hit = cache.sensitive, hit.keywords == keywords { return hit.matches }
        let result = keywords.contains { searchText.contains($0) }
        cache.sensitive = (keywords, result)
        return result
    }

    @MainActor func preview(_ mode: HistoryViewMode) -> String {
        if let value = cache.previews[mode] { return value }
        let value = HistoryPreview.subtitle(for: self, mode: mode)
        cache.previews[mode] = value
        return value
    }
}

extension ClipboardItem {
    static let textualTypes: Set<ClipboardContentType> = [.text, .url, .file]
    var isTextual: Bool { Self.textualTypes.contains(contentType) }

    /// Local file paths contained in `content` (file: URLs or absolute paths), as Python `_extract_local_paths`.
    @MainActor var localPaths: [String] {
        if let paths = cache.paths { return paths }
        let paths: [String] = content.split(whereSeparator: \.isNewline).compactMap { line in
            let candidate = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\0", with: "")
            if candidate.isEmpty { return nil }
            if candidate.hasPrefix("file:") {
                guard let url = URL(string: candidate), url.isFileURL else { return nil }
                return url.path.isEmpty ? nil : url.path
            }
            let expanded = NSString(string: candidate).expandingTildeInPath
            return expanded.hasPrefix("/") ? expanded : nil
        }
        cache.paths = paths
        return paths
    }

    var badge: String {
        switch contentType {
        case .text: "TEXT"
        case .image: "IMG"
        case .url: "URL"
        case .file: "FILE"
        }
    }
}
