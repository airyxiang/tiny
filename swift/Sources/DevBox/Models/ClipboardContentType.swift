import Foundation

enum ClipboardContentType: String, Codable, CaseIterable {
    case text
    case image
    case url
    case file = "file-promise"

    var title: String {
        switch self {
        case .text: UIStrings.text("文本", "Text")
        case .image: UIStrings.text("图片", "Image")
        case .url: UIStrings.text("链接", "Link")
        case .file: UIStrings.text("对象", "File")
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
