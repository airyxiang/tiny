import Foundation

enum ClipboardContentType: String, Codable, CaseIterable {
    case text
    case image
    case url
    case file = "file-promise"

    var title: String {
        switch self {
        case .text: "文本"
        case .image: "图片"
        case .url: "链接"
        case .file: "对象"
        }
    }

    var systemImage: String {
        switch self {
        case .text: "doc.text"
        case .image: "photo"
        case .url: "link"
        case .file: "folder"
        }
    }
}

struct ClipboardItem: Identifiable, Hashable {
    var id: Int64
    var content: String
    var contentType: ClipboardContentType
    var timestamp: Date
    var tags: [String]
    var pinned: Bool
    var encrypted: Bool
    var contentHash: String?
}

struct MFASecret: Identifiable, Hashable {
    var id: Int64
    var name: String
    var secret: String
    var issuer: String?
}

struct ImageTextExtraction {
    var contentHash: String
    var text: String
    var engine: String
    var engineVersion: String
    var updatedAt: Date
}

/// Multi-select type filters. An empty selection means "全部" (all).
enum TypeFilter: String, CaseIterable, Identifiable {
    case image, text, object, link
    var id: String { rawValue }

    var title: String {
        switch self {
        case .image: "图片"
        case .text: "文本"
        case .object: "对象"
        case .link: "链接"
        }
    }

    func includes(_ type: ClipboardContentType) -> Bool {
        switch self {
        case .image: type == .image
        case .text: type == .text
        case .object: type == .file
        case .link: type == .url
        }
    }
}

enum HistoryViewMode: String {
    case cards, list
}

extension ClipboardItem {
    static let textualTypes: Set<ClipboardContentType> = [.text, .url, .file]
    var isTextual: Bool { Self.textualTypes.contains(contentType) }

    /// Local file paths contained in `content` (file: URLs or absolute paths), as Python `_extract_local_paths`.
    var localPaths: [String] {
        content.split(whereSeparator: \.isNewline).compactMap { line in
            let candidate = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\0", with: "")
            if candidate.isEmpty { return nil }
            if candidate.hasPrefix("file:") {
                guard let url = URL(string: candidate), url.isFileURL else { return nil }
                return url.path.isEmpty ? nil : url.path
            }
            let expanded = NSString(string: candidate).expandingTildeInPath
            return expanded.hasPrefix("/") ? expanded : nil
        }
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
