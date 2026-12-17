import AppKit
import Foundation

enum ConversionSection: String, CaseIterable, Identifiable {
    case numbers = "进制转换"
    case address = "地址转换"
    case codec = "字符转码"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .numbers: UIStrings.text(rawValue, "Base conversion")
        case .address: UIStrings.text(rawValue, "Address conversion")
        case .codec: UIStrings.text(rawValue, "Character encoding")
        }
    }
}

struct ConversionRow: Identifiable {
    let label: String
    let value: KeyPath<CalculatorLogic.Outputs, String>
    var id: String { label }
}

/// State and behaviour behind the calculator panel (ports `ui/calculator.py::CalculatorWidget`).
@MainActor
final class CalculatorModel: ObservableObject {
    enum Mode: Equatable { case text, image, file }

    static let zoomStep = 1.25
    static let minScale = 0.05
    static let maxScale = 8.0

    static let groups: [(section: ConversionSection, rows: [ConversionRow])] = [
        (.numbers, [
            ConversionRow(label: "Binary", value: \.binary),
            ConversionRow(label: "Octal", value: \.octal),
            ConversionRow(label: "Decimal", value: \.decimal),
            ConversionRow(label: "Hex", value: \.hex),
            ConversionRow(label: "Bytes", value: \.bytes),
        ]),
        (.address, [
            ConversionRow(label: "EVM", value: \.evm),
            ConversionRow(label: "Tron", value: \.tron),
            ConversionRow(label: "Tron Hex", value: \.tronHex),
        ]),
        (.codec, [
            ConversionRow(label: "ASCII Codes", value: \.asciiCodes),
            ConversionRow(label: "ASCII Text", value: \.asciiText),
            ConversionRow(label: "Unicode Escapes", value: \.unicodeEscapes),
            ConversionRow(label: "Unicode Text", value: \.unicodeText),
        ]),
    ]

    // MARK: Editor state

    @Published private(set) var text = ""
    /// Bumped on every programmatic text replacement so the NSTextView knows to reload.
    @Published private(set) var textRevision = 0
    @Published private(set) var isReadOnly = false
    @Published private(set) var mode: Mode = .text
    @Published private(set) var isLocked = false
    /// The wrap button starts unchecked while wrapping is on; "checked" means no wrapping.
    @Published var noWrap = false

    @Published private(set) var image: NSImage?
    @Published private(set) var imagePixelSize = CGSize.zero
    @Published private(set) var imageScale = 1.0
    @Published private(set) var fileIcon: NSImage?

    @Published private(set) var outputs = CalculatorLogic.Outputs()
    @Published private(set) var expandedSections = Set(ConversionSection.allCases)

    let languageTools: LanguageToolsModel
    let translator: SessionTranslator

    /// Size of the editor area, used by "fit to window".
    var areaSize = CGSize.zero

    // MARK: Hooks (wired by the panel, replaced in tests)

    var showToast: (String, Double) -> Void = { _, _ in }
    var copyTextToPasteboard: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    var copyConversionToPasteboard: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    var copyImageToPasteboard: (NSImage) -> Void = { image in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }
    var presentAlert: (_ title: String, _ message: String, _ critical: Bool) -> Void = { title, message, critical in
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = critical ? .critical : .warning
        alert.runModal()
    }

    private let externalEditor: ExternalTextEditing
    private let fileSize: (String) -> Int?

    init(
        externalEditor: ExternalTextEditing = SubEthaEditLauncher(),
        languageTools: LanguageToolsModel? = nil,
        fileSize: @escaping (String) -> Int? = { path in
            (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int
        }
    ) {
        let translator = SessionTranslator()
        self.translator = translator
        self.languageTools = languageTools ?? LanguageToolsModel(translator: translator)
        self.externalEditor = externalEditor
        self.fileSize = fileSize
    }

    // MARK: Derived

    var canOpenExternal: Bool { mode != .image && text.unicodeScalars.contains { !TextClean.isPythonSpace($0) } }
    var canEditText: Bool { mode != .image }
    var lockTitle: String { isLocked ? UIStrings.text("已锁定", "Locked") : UIStrings.text("跟随", "Follow") }
    var lockTooltip: String { isLocked ? UIStrings.text("编辑区已锁定，不会被选中或复制的内容覆盖", "Editor is locked and will not be replaced by selected or copied content") : UIStrings.text("当前会跟随选中或复制的内容", "Follow selected or copied content") }

    var zoomResetTooltip: String {
        let percent = Int((imageScale * 100).rounded(.toNearestOrEven))
        return UIStrings.text("还原（适应窗口）· 当前 \(percent)%", "Reset (fit to window) · current \(percent)%")
    }

    var scaledImageSize: CGSize {
        CGSize(
            width: max(1, CGFloat(Int(imagePixelSize.width * imageScale))),
            height: max(1, CGFloat(Int(imagePixelSize.height * imageScale)))
        )
    }

    // MARK: Source

    func applySource(content: String, type: ClipboardContentType, itemID: Int64?, hash: String?, force: Bool = false,
                     editorOnly: Bool = false, decode: (String) -> NSImage? = ImageCodec.image(from:)) {
        if !(isLocked && !force) {
            if force { setLocked(false) }
            applyToEditor(content: content, type: type, decode: decode)
        }

        if editorOnly {
            conversion?.cancel()
            outputs = CalculatorLogic.Outputs()
            languageTools.clearSource()
            return
        }

        updateConversions(Self.conversionSourceText(content: content, type: type))

        // Start translation/OCR after the editor has been updated so selection feedback is immediate.
        languageTools.setSource(content: content, contentType: type, itemID: itemID, contentHash: hash)
    }

    /// No selection: unlock, clear the editor and every conversion.
    func clearSource() {
        applySource(content: "", type: .text, itemID: nil, hash: nil, force: true)
    }

    nonisolated static func conversionSourceText(content: String, type: ClipboardContentType) -> String {
        if type == .image { return "" }
        if (type == .file || type == .url), !CalculatorLogic.extractFilePaths(content).isEmpty { return "" }
        return content
    }

    private var conversion: Task<Void, Never>?

    func updateConversions(_ source: String) {
        conversion?.cancel()
        // Keep tiny conversions immediate, including clearing stale results.
        if source.utf8.count <= 128 {
            outputs = CalculatorLogic.convert(source)
            return
        }
        outputs = CalculatorLogic.Outputs()
        conversion = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let result = await Self.convertInBackground(source)
            guard !Task.isCancelled else { return }
            self?.outputs = result
        }
    }

    nonisolated private static func convertInBackground(_ source: String) async -> CalculatorLogic.Outputs {
        CalculatorLogic.convert(source)
    }

    private func applyToEditor(content: String, type: ClipboardContentType, decode: (String) -> NSImage?) {
        fileIcon = nil
        switch type {
        case .image:
            if let decoded = decode(content), Self.pixelSize(of: decoded).width > 0 {
                displayImage(decoded)
            } else {
                replaceText("无法显示图片内容", readOnly: false)
            }
        case .file, .url:
            let paths = CalculatorLogic.extractFilePaths(content)
            if paths.isEmpty { replaceText(content, readOnly: false) } else { showFilePreview(paths) }
        case .text:
            replaceText(content, readOnly: false)
        }
    }

    private func showFilePreview(_ paths: [String]) {
        let entries = paths.map { path in
            "Path: \(path)\nSize: \(CalculatorLogic.formatFileSize(fileSize(path)))"
        }
        replaceText(entries.joined(separator: "\n\n"), readOnly: true)
        fileIcon = NSWorkspace.shared.icon(forFile: paths[0])
        fileIcon?.size = NSSize(width: 48, height: 48)
        mode = .file
    }

    private func replaceText(_ newText: String, readOnly: Bool) {
        text = newText
        textRevision += 1
        isReadOnly = readOnly
        image = nil
        imagePixelSize = .zero
        mode = .text
    }

    // MARK: Image

    nonisolated static func pixelSize(of image: NSImage) -> CGSize {
        var best = CGSize.zero
        for rep in image.representations {
            best.width = max(best.width, CGFloat(rep.pixelsWide))
            best.height = max(best.height, CGFloat(rep.pixelsHigh))
        }
        return best.width > 0 && best.height > 0 ? best : image.size
    }

    private func displayImage(_ decoded: NSImage) {
        image = decoded
        imagePixelSize = Self.pixelSize(of: decoded)
        fileIcon = nil
        mode = .image
        imageScale = fitScale()
    }

    func fitScale() -> Double {
        guard image != nil else { return 1 }
        let availableWidth = areaSize.width > 0 ? areaSize.width : 400
        let availableHeight = areaSize.height > 0 ? areaSize.height : 240
        let width = max(1, imagePixelSize.width)
        let height = max(1, imagePixelSize.height)
        let scale = min(availableWidth / width, availableHeight / height)
        return scale > 0 ? min(scale, 1) : 1
    }

    private func applyZoom(_ scale: Double) {
        guard image != nil else { return }
        imageScale = max(Self.minScale, min(Self.maxScale, scale))
    }

    func actualSize() { applyZoom(1) }
    func zoomIn() { applyZoom(imageScale * Self.zoomStep) }
    func zoomOut() { applyZoom(imageScale / Self.zoomStep) }
    func resetZoom() {
        guard image != nil else { return }
        imageScale = fitScale()
    }

    // MARK: Lock

    func setLocked(_ locked: Bool) { isLocked = locked }
    func toggleLock() { setLocked(!isLocked) }
    func releaseLock() { setLocked(false) }

    // MARK: Editing

    /// The user typed in the editor.
    func userEdited(_ newText: String) {
        guard newText != text else { return }
        text = newText
        registerEdit()
    }

    /// A toolbar action replaced the text; counts as an edit like Python's `setPlainText`.
    private func commitEdit(_ newText: String) {
        guard newText != text else { return }
        text = newText
        textRevision += 1
        registerEdit()
    }

    private func registerEdit() {
        guard !isLocked else { return }
        setLocked(true)
        showToast("编辑区已自动锁定", 1.6)
    }

    func clearText() {
        guard canEditText else { return }
        commitEdit("")
    }

    func copyText() {
        if mode == .image, let image {
            copyImageToPasteboard(image)
            return
        }
        if !text.isEmpty { copyTextToPasteboard(text) }
    }

    func prettyJSON() {
        transformJSON(verb: "美化") { TolerantJSON.pretty($0) }
    }

    func minifyJSON() {
        transformJSON(verb: "压缩") { TolerantJSON.minify($0) }
    }

    private func transformJSON(verb: String, _ transform: (String) -> TolerantJSON.Result) {
        guard canEditText, !text.trimmingPythonWhitespace().isEmpty else { return }
        let result = transform(text)
        if result.parsedSegments == 0 {
            showToast("未找到可解析的 JSON 片段", 1.8)
            return
        }
        commitEdit(result.text)
        if !result.fullyParsed {
            showToast("已\(verb) \(result.parsedSegments) 段，\(result.failedSegments) 段未能解析（保留原样）", 2.2)
        }
    }

    func trim() {
        guard canEditText, !text.trimmingPythonWhitespace().isEmpty else { return }
        let cleaned = TextClean.normalizeWhitespace(text)
        if cleaned == text {
            showToast("没有多余空白可清理", 1.5)
            return
        }
        commitEdit(cleaned)
    }

    // MARK: Conversion copy

    func copyConversion(label: String, value: String) {
        guard !value.isEmpty else { return }
        copyConversionToPasteboard(value)
        showToast("已复制 \(label)", 1.4)
    }

    func setSection(_ section: ConversionSection, expanded: Bool) {
        if expanded { expandedSections.insert(section) } else { expandedSections.remove(section) }
    }

    // MARK: External editor

    func openInExternalEditor() {
        guard !text.trimmingPythonWhitespace().isEmpty else {
            showToast("当前没有可打开的文本", 1.5)
            return
        }
        guard externalEditor.isInstalled else {
            presentAlert("无法打开", "未找到 SubEthaEdit，请确认应用已安装。", false)
            return
        }
        do {
            try externalEditor.open(text: text)
            releaseLock()
            showToast("已在 SubEthaEdit 中打开", 1.6)
        } catch {
            presentAlert("打开失败", "无法在 SubEthaEdit 中打开当前内容。", true)
        }
    }

    // MARK: Window

    func windowVisibilityChanged(_ visible: Bool) {
        if !visible { releaseLock() }
        languageTools.setVisible(visible)
    }
}
