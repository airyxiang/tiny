import AppKit
import Foundation

protocol ImageTextStore: AnyObject {
    func cachedImageText(hash: String) async -> ImageTextExtraction?
    func saveImageText(_ extraction: ImageTextExtraction) async
}

struct ToolSectionState: Equatable {
    static let idleStatus = "等待内容"
    var text = ""
    var status = idleStatus
    var isLoading = false
    var canCopy: Bool { !text.isEmpty }
}

/// State machine behind the always-visible translation and OCR tools.
@MainActor
final class LanguageToolsModel: ObservableObject {
    enum Kind: Hashable { case translation, ocr }

    @Published private(set) var groupExpanded = false
    @Published private(set) var translationExpanded = false
    @Published private(set) var ocrExpanded = false
    @Published private(set) var translation = ToolSectionState()
    @Published private(set) var ocr = ToolSectionState()
    @Published private(set) var directionLabel = "自动判断中英方向"
    @Published private(set) var activeKind: Kind = .translation

    private(set) var isVisible = false
    private var hasSource = false
    private var content = ""
    private var contentType: ClipboardContentType = .text
    private var itemID: Int64?
    private var contentHash = ""
    private var swapped = false
    private var tokens: [Kind: Int] = [.translation: 0, .ocr: 0]
    private var tasks: [Kind: Task<Void, Never>] = [:]

    private let ocrService: ImageTextRecognizing
    private let translator: TextTranslating
    private weak var store: ImageTextStore?
    private let pngData: (String) -> Data?
    var copyText: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    init(
        ocr: ImageTextRecognizing = VisionOCRService(),
        translator: TextTranslating,
        store: ImageTextStore? = nil,
        pngData: @escaping (String) -> Data? = LanguageToolsModel.defaultPNG
    ) {
        self.ocrService = ocr
        self.translator = translator
        self.store = store
        self.pngData = pngData
    }

    nonisolated static func defaultPNG(_ payload: String) -> Data? {
        if let data = Data(base64Encoded: payload), data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) {
            return data
        }
        guard let image = ImageCodec.image(from: payload) else { return nil }
        return ImageCodec.pngData(from: image)
    }

    func attach(store: ImageTextStore?) { self.store = store }

    // MARK: Source

    func setSource(content: String, contentType: ClipboardContentType?, itemID: Int64?, contentHash: String?) {
        hasSource = true
        self.content = content
        self.contentType = contentType ?? .text
        activeKind = self.contentType == .image ? .ocr : .translation
        self.itemID = itemID
        self.contentHash = contentHash ?? ""
        resetResults()
        startEligibleTasks()
    }

    func clearSource() {
        hasSource = false
        content = ""
        contentType = .text
        itemID = nil
        contentHash = ""
        activeKind = .translation
        resetResults()
    }

    private func resetResults() {
        cancelAllTasks()
        swapped = false
        translation = ToolSectionState()
        ocr = ToolSectionState()
        updateDirectionLabel()
    }

    // MARK: Visibility and expansion

    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        if visible { startEligibleTasks() } else { cancelAllTasks() }
    }

    func setGroupExpanded(_ expanded: Bool) {
        guard expanded != groupExpanded else { return }
        groupExpanded = expanded
        if expanded { startEligibleTasks() } else { cancelAllTasks() }
    }

    func setExpanded(_ kind: Kind, _ expanded: Bool) {
        switch kind {
        case .translation:
            guard expanded != translationExpanded else { return }
            translationExpanded = expanded
        case .ocr:
            guard expanded != ocrExpanded else { return }
            ocrExpanded = expanded
        }
        if isActive(kind) { startTask(kind) } else { cancelTask(kind) }
    }

    func swapDirection() {
        swapped.toggle()
        updateDirectionLabel()
        if isActive(.translation) { startTask(.translation) }
    }

    func copyResult(_ kind: Kind) {
        let text = kind == .translation ? translation.text : ocr.text
        if !text.isEmpty { copyText(text) }
    }

    // MARK: Tasks

    func isActive(_ kind: Kind) -> Bool {
        hasSource && isVisible && kind == activeKind
    }

    private func startEligibleTasks() {
        guard hasSource, isVisible else { return }
        startTask(activeKind)
    }

    private func startTask(_ kind: Kind) {
        cancelTask(kind)
        let token = tokens[kind] ?? 0
        switch kind {
        case .translation: startTranslation(token)
        case .ocr: startOCR(token)
        }
    }

    private func cancelTask(_ kind: Kind) {
        tokens[kind, default: 0] += 1
        tasks.removeValue(forKey: kind)?.cancel()
    }

    private func cancelAllTasks() {
        for kind in Array(tasks.keys) { cancelTask(kind) }
    }

    private func startTranslation(_ token: Int) {
        guard contentType == .text || contentType == .url else {
            translation = ToolSectionState(status: UIStrings.text("请选择文本内容", "Select text content"))
            return
        }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            translation = ToolSectionState(status: UIStrings.text("当前文本为空", "Current text is empty"))
            return
        }
        let (source, target) = TranslationDirection.languages(for: content, swapped: swapped)
        translation = ToolSectionState(status: UIStrings.text("正在使用 Apple 本地翻译…", "Using Apple on-device translation…"), isLoading: true)
        tasks[.translation] = Task { [weak self, translator] in
            let outcome = await translator.translate(text: text, source: source, target: target)
            self?.finishTranslation(token, outcome)
        }
    }

    private func startOCR(_ token: Int) {
        guard contentType == .image else {
            ocr = ToolSectionState(status: UIStrings.text("请选择图片或截图", "Select an image or screenshot"))
            return
        }
        guard !contentHash.isEmpty || !content.isEmpty else {
            ocr = ToolSectionState(status: UIStrings.text("图片缺少内容哈希，无法缓存识别结果", "Image has no content hash; OCR result cannot be cached"))
            return
        }
        ocr = ToolSectionState(status: UIStrings.text("正在使用 Apple Vision 提取文字…", "Extracting text with Apple Vision…"), isLoading: true)
        tasks[.ocr] = Task { [weak self, ocrService, content, contentHash, pngData, store] in
            var hash = contentHash
            if hash.isEmpty { hash = await Task.detached { AppState.sha256(content) }.value }
            let cached = await store?.cachedImageText(hash: hash)
            guard !Task.isCancelled, self?.tokens[.ocr] == token else { return }
            self?.contentHash = hash
            if let cached {
                self?.tasks.removeValue(forKey: .ocr)
                self?.ocr = ToolSectionState(text: cached.text, status: cached.text.isEmpty ? UIStrings.text("本地记录：未识别到文字", "Local record: no text detected") : UIStrings.text("已读取本地识别结果", "Loaded cached OCR result"))
                return
            }
            let data = await Task.detached { pngData(content) }.value
            guard !Task.isCancelled else { return }
            guard let png = data, !png.isEmpty else {
                self?.fail(.ocr, token, UIStrings.text("无法读取当前图片", "Unable to read the current image"))
                return
            }
            do {
                let result = try await ocrService.recognize(png: png)
                await self?.finishOCR(token, result)
            } catch {
                self?.fail(.ocr, token, error.localizedDescription)
            }
        }
    }

    private func finishTranslation(_ token: Int, _ outcome: TranslationOutcome) {
        guard token == tokens[.translation], isActive(.translation) else { return }
        tasks.removeValue(forKey: .translation)
        switch outcome {
        case .ok(let text): translation = ToolSectionState(text: text, status: UIStrings.text("翻译完成", "Translation complete"))
        case .cancelled: translation = ToolSectionState(status: UIStrings.text("翻译已取消", "Translation cancelled"))
        case .unsupported: translation = ToolSectionState(status: UIStrings.text("当前系统不支持中英本地翻译", "This system does not support Chinese-English on-device translation"))
        case .downloadRequired: translation = ToolSectionState(status: UIStrings.text("需要先下载中英翻译语言包", "Download the Chinese-English language pack first"))
        case .failed(let message): translation = ToolSectionState(status: message.isEmpty ? UIStrings.text("翻译失败", "Translation failed") : message)
        }
    }

    private func finishOCR(_ token: Int, _ result: OCRResult) async {
        guard token == tokens[.ocr], isActive(.ocr) else { return }
        tasks.removeValue(forKey: .ocr)
        if !contentHash.isEmpty {
            await store?.saveImageText(ImageTextExtraction(
                contentHash: contentHash,
                text: result.text,
                engine: result.engine,
                engineVersion: result.engineVersion,
                updatedAt: Date()
            ))
        }
        guard token == tokens[.ocr], isActive(.ocr) else { return }
        ocr = ToolSectionState(text: result.text, status: result.text.isEmpty ? UIStrings.text("未识别到文字", "No text detected") : UIStrings.text("文字提取完成", "Text extraction complete"))
    }

    private func fail(_ kind: Kind, _ token: Int, _ message: String) {
        guard token == tokens[kind], isActive(kind) else { return }
        tasks.removeValue(forKey: kind)
        let state = ToolSectionState(status: message.isEmpty ? UIStrings.text("处理失败", "Processing failed") : message)
        if kind == .translation { translation = state } else { ocr = state }
    }

    private func updateDirectionLabel() {
        directionLabel = TranslationDirection.label(for: contentType == .image ? "" : content, swapped: swapped)
    }
}
