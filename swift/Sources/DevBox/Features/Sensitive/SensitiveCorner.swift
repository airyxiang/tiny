enum SensitiveCorner {
    static let all: [(value: String, title: String)] = [
        ("bottom-right", "右下"), ("top-right", "右上"), ("bottom-left", "左下"), ("top-left", "左上"),
    ]
    static func normalized(_ value: String) -> String { all.contains { $0.value == value } ? value : "bottom-right" }
}
