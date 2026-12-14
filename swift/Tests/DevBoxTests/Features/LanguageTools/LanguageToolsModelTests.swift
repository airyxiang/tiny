import XCTest
@testable import DevBox

private final class FakeOCR: ImageTextRecognizing, @unchecked Sendable {
    var calls = 0
    var text = "识别结果"
    func recognize(png: Data) async throws -> OCRResult {
        calls += 1
        return OCRResult(text: text, engine: "fake", engineVersion: "1")
    }
}

@MainActor
private final class FakeTranslator: TextTranslating {
    var calls: [(String, String, String)] = []
    var outcome: TranslationOutcome = .ok("translated")
    var gate: CheckedContinuation<Void, Never>?
    var blocks = false

    func translate(text: String, source: String, target: String) async -> TranslationOutcome {
        calls.append((text, source, target))
        if blocks { await withCheckedContinuation { gate = $0 } }
        return outcome
    }

    func release() { gate?.resume(); gate = nil }
}

private final class FakeStore: ImageTextStore {
    var rows: [String: ImageTextExtraction] = [:]
    var saved: [ImageTextExtraction] = []
    func cachedImageText(hash: String) -> ImageTextExtraction? { rows[hash] }
    func saveImageText(_ extraction: ImageTextExtraction) {
        rows[extraction.contentHash] = extraction
        saved.append(extraction)
    }
}

@MainActor
final class LanguageToolsModelTests: XCTestCase {
    private var ocr = FakeOCR()
    private var translator = FakeTranslator()
    private var store = FakeStore()

    private func makeModel() -> LanguageToolsModel {
        ocr = FakeOCR()
        translator = FakeTranslator()
        store = FakeStore()
        return LanguageToolsModel(ocr: ocr, translator: translator, store: store, pngData: { _ in Data([1, 2, 3]) })
    }

    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }

    func testTranslationOnlyRunsWhenVisibleGroupAndSectionActive() async {
        let model = makeModel()
        model.setSource(content: "hello", contentType: .text, itemID: 1, contentHash: "h")
        model.setExpanded(.translation, true)
        model.setGroupExpanded(true)
        await settle()
        XCTAssertTrue(translator.calls.isEmpty, "not visible yet")
        model.setVisible(true)
        await settle()
        XCTAssertEqual(translator.calls.count, 1)
        XCTAssertEqual(translator.calls[0].1, "en")
        XCTAssertEqual(translator.calls[0].2, "zh-Hans")
        XCTAssertEqual(model.translation.text, "translated")
        XCTAssertEqual(model.translation.status, "翻译完成")
        XCTAssertTrue(model.translation.canCopy)
    }

    func testChineseTextTranslatesToEnglishAndSwapFlips() async {
        let model = makeModel()
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.translation, true)
        model.setSource(content: "你好", contentType: .text, itemID: 1, contentHash: "h")
        await settle()
        XCTAssertEqual(model.directionLabel, "中 → 英")
        XCTAssertEqual(translator.calls.last?.1, "zh-Hans")
        model.swapDirection()
        await settle()
        XCTAssertEqual(model.directionLabel, "英 → 中")
        XCTAssertEqual(translator.calls.last?.1, "en")
        XCTAssertEqual(translator.calls.count, 2)
    }

    func testNonTextShowsHintAndEmptyText() async {
        let model = makeModel()
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.translation, true)
        model.setSource(content: "abc", contentType: .image, itemID: 1, contentHash: "h")
        XCTAssertEqual(model.activeKind, .ocr)
        XCTAssertEqual(model.translation.status, ToolSectionState.idleStatus)
        XCTAssertTrue(translator.calls.isEmpty)
        model.setSource(content: "/tmp/example", contentType: .file, itemID: 3, contentHash: "h3")
        XCTAssertEqual(model.translation.status, "请选择文本内容")
        model.setSource(content: "   ", contentType: .text, itemID: 2, contentHash: "h2")
        XCTAssertEqual(model.translation.status, "当前文本为空")
        XCTAssertTrue(translator.calls.isEmpty)
    }

    func testOCRPersistsByHashAndReusesCache() async {
        let model = makeModel()
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.ocr, true)
        model.setSource(content: "payload", contentType: .image, itemID: 1, contentHash: "abc")
        await settle()
        XCTAssertEqual(ocr.calls, 1)
        XCTAssertEqual(model.ocr.text, "识别结果")
        XCTAssertEqual(model.ocr.status, "文字提取完成")
        XCTAssertEqual(store.saved.count, 1)
        XCTAssertEqual(store.saved[0].contentHash, "abc")
        XCTAssertEqual(store.saved[0].engine, "fake")

        model.setSource(content: "payload", contentType: .image, itemID: 1, contentHash: "abc")
        await settle()
        XCTAssertEqual(ocr.calls, 1, "second pass hits the cache")
        XCTAssertEqual(model.ocr.text, "识别结果")
        XCTAssertEqual(model.ocr.status, "已读取本地识别结果")
    }

    func testEmptyCachedOCRReportsNoText() async {
        let model = makeModel()
        store.rows["abc"] = ImageTextExtraction(contentHash: "abc", text: "", engine: "e", engineVersion: "1", updatedAt: Date())
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.ocr, true)
        model.setSource(content: "payload", contentType: .image, itemID: 1, contentHash: "abc")
        await settle()
        XCTAssertEqual(model.ocr.status, "本地记录：未识别到文字")
        XCTAssertEqual(ocr.calls, 0)
    }

    func testImageWithoutHashFallsBackToContentSHA() async {
        let model = makeModel()
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.ocr, true)
        model.setSource(content: "payload", contentType: .image, itemID: 1, contentHash: nil)
        await settle()
        XCTAssertEqual(store.saved.count, 1)
        XCTAssertEqual(store.saved[0].contentHash.count, 64)
    }

    func testCollapsingGroupCancelsInFlightTranslation() async {
        let model = makeModel()
        translator.blocks = true
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.translation, true)
        model.setSource(content: "hello", contentType: .text, itemID: 1, contentHash: "h")
        await settle()
        XCTAssertEqual(model.translation.status, "正在使用 Apple 本地翻译…")
        model.setGroupExpanded(false)
        translator.release()
        await settle()
        XCTAssertNotEqual(model.translation.text, "translated")
        XCTAssertEqual(model.translation.status, "正在使用 Apple 本地翻译…", "stale result ignored")
    }

    func testStaleResultIgnoredAfterSwap() async {
        let model = makeModel()
        translator.blocks = true
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.translation, true)
        model.setSource(content: "hello", contentType: .text, itemID: 1, contentHash: "h")
        await settle()
        translator.outcome = .ok("first")
        model.swapDirection()
        await settle()
        XCTAssertEqual(translator.calls.count, 2)
        translator.outcome = .ok("second")
        translator.release()
        await settle()
        // Only the latest request may publish, and the first gate was replaced.
        XCTAssertNotEqual(model.translation.text, "first")
    }

    func testOutcomeStatusMapping() async {
        let model = makeModel()
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.translation, true)
        let cases: [(TranslationOutcome, String)] = [
            (.unsupported, "当前系统不支持中英本地翻译"),
            (.downloadRequired, "需要先下载中英翻译语言包"),
            (.cancelled, "翻译已取消"),
            (.failed(""), "翻译失败"),
            (.failed("boom"), "boom"),
        ]
        for (outcome, status) in cases {
            translator.outcome = outcome
            model.setSource(content: "hello", contentType: .text, itemID: 1, contentHash: "h")
            await settle()
            XCTAssertEqual(model.translation.status, status)
            XCTAssertFalse(model.translation.canCopy)
        }
    }

    func testHidingCancelsAndShowingResumes() async {
        let model = makeModel()
        model.setGroupExpanded(true)
        model.setExpanded(.translation, true)
        model.setSource(content: "hello", contentType: .text, itemID: 1, contentHash: "h")
        model.setVisible(true)
        await settle()
        XCTAssertEqual(translator.calls.count, 1)
        model.setVisible(false)
        model.setVisible(true)
        await settle()
        XCTAssertEqual(translator.calls.count, 2)
    }

    func testCopyResultUsesCopyHandler() async {
        let model = makeModel()
        var copied: [String] = []
        model.copyText = { copied.append($0) }
        model.setVisible(true)
        model.setGroupExpanded(true)
        model.setExpanded(.translation, true)
        model.copyResult(.translation)
        XCTAssertTrue(copied.isEmpty)
        model.setSource(content: "hello", contentType: .text, itemID: 1, contentHash: "h")
        await settle()
        model.copyResult(.translation)
        XCTAssertEqual(copied, ["translated"])
    }
}

final class TranslationDirectionTests: XCTestCase {
    func testDirection() {
        XCTAssertTrue(TranslationDirection.containsHan("a 中 b"))
        XCTAssertFalse(TranslationDirection.containsHan("hello"))
        XCTAssertEqual(TranslationDirection.languages(for: "中文", swapped: false).source, "zh-Hans")
        XCTAssertEqual(TranslationDirection.languages(for: "中文", swapped: true).source, "en")
        XCTAssertEqual(TranslationDirection.label(for: "abc", swapped: false), "英 → 中")
        XCTAssertEqual(TranslationDirection.label(for: "abc", swapped: true), "中 → 英")
    }
}
