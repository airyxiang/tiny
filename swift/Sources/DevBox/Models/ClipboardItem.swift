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

    init(id: Int64, content: String, contentType: ClipboardContentType, timestamp: Date,
         tags: [String], pinned: Bool, encrypted: Bool, contentHash: String?) {
        self.id = id
        self.content = content
        // Classify both pasteboard snapshots and decrypted legacy rows before filtering or deduplication.
        self.contentType = contentType == .text && Self.isWebLink(content) ? .url : contentType
        self.timestamp = timestamp
        self.tags = tags
        self.pinned = pinned
        self.encrypted = encrypted
        self.contentHash = contentHash
    }

    private static func isWebLink(_ content: String) -> Bool {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = text.prefix(8).lowercased()
        let bare = prefix.hasPrefix("www.")
        guard bare || prefix.hasPrefix("http://") || prefix.hasPrefix("https://"),
              text.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let url = URLComponents(string: bare ? "https://" + text : text),
              let host = url.host, !host.isEmpty, !host.contains(".."),
              !host.hasPrefix("."), !host.contains(where: { $0.isWhitespace }) else { return false }
        if bare {
            return url.user == nil && host.split(separator: ".").count >= 3
        }
        return true
    }

    // Immutable content and tags let reordered copies share derived data.
    private let cache = Derived()
    // The cache must not affect value equality or hashing of a ClipboardItem.
    private final class Derived: Hashable {
        static func == (lhs: Derived, rhs: Derived) -> Bool { true }
        func hash(into hasher: inout Hasher) {}
        var normalized: String?
        var tags: String?
        var sensitive: (matcher: SensitiveMatcher, matches: Bool)?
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

    @MainActor func cacheSensitivity(_ normalized: String, matcher: SensitiveMatcher, matches: Bool) {
        cache.normalized = normalized
        cache.sensitive = (matcher, matches)
    }

    @MainActor func matchesSensitive(_ matcher: SensitiveMatcher) -> Bool {
        guard isTextual, !content.isEmpty, !matcher.isEmpty else { return false }
        if let hit = cache.sensitive, hit.matcher === matcher { return hit.matches }
        let result = matcher.matches(normalized: searchText)
        cache.sensitive = (matcher, result)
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
