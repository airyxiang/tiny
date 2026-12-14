/// Multi-select type filters. An empty selection means "全部" (all).
enum TypeFilter: String, CaseIterable, Identifiable {
    case image, text, object, link
    var id: String { rawValue }

    var title: String {
        switch self {
        case .image: UIStrings.text("图片", "Image")
        case .text: UIStrings.text("文本", "Text")
        case .object: UIStrings.text("对象", "File")
        case .link: UIStrings.text("链接", "Link")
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
