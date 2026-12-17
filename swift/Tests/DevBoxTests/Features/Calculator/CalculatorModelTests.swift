import AppKit
import XCTest
@testable import DevBox

private final class FakeEditor: ExternalTextEditing {
    var isInstalled = true
    var shouldFail = false
    var opened: [String] = []
    func open(text: String) throws {
        if shouldFail { throw SubEthaEditLauncher.LaunchError() }
        opened.append(text)
    }
}

private func pngPayload(width: Int, height: Int) -> String {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    return rep.representation(using: .png, properties: [:])!.base64EncodedString()
}

@MainActor
final class CalculatorModelTests: XCTestCase {
    private var editor = FakeEditor()
    private var toasts: [(String, Double)] = []
    private var alerts: [(String, String, Bool)] = []
    private var pasteboard: [String] = []

    private func makeModel(fileSizes: [String: Int] = [:]) -> CalculatorModel {
        editor = FakeEditor()
        toasts = []
        alerts = []
        pasteboard = []
        let model = CalculatorModel(externalEditor: editor, fileSize: { fileSizes[$0] })
        model.showToast = { [unowned self] in toasts.append(($0, $1)) }
        model.presentAlert = { [unowned self] in alerts.append(($0, $1, $2)) }
        model.copyTextToPasteboard = { [unowned self] in pasteboard.append($0) }
        model.copyConversionToPasteboard = { [unowned self] in pasteboard.append($0) }
        return model
    }

    private func apply(_ model: CalculatorModel, _ text: String, force: Bool = false) {
        model.applySource(content: text, type: .text, itemID: 1, hash: "h", force: force)
    }

    // MARK: Source and conversions

    func testTextSourceFillsEditorAndConversions() {
        let model = makeModel()
        apply(model, "255")
        XCTAssertEqual(model.text, "255")
        XCTAssertEqual(model.mode, .text)
        XCTAssertFalse(model.isReadOnly)
        XCTAssertEqual(model.outputs.hex, "FF")
        XCTAssertEqual(model.outputs.binary, "11111111")
        XCTAssertFalse(model.isLocked)
    }

    func testFavoriteOnlyUpdatesEditorUntilHistoryIsSelectedAgain() {
        let model = makeModel()
        apply(model, "255")
        model.languageTools.setVisible(true)
        XCTAssertTrue(model.languageTools.translation.isLoading)

        model.applySource(content: "42", type: .text, itemID: 2, hash: "t", editorOnly: true)
        XCTAssertEqual(model.text, "42")
        XCTAssertEqual(model.outputs, CalculatorLogic.Outputs())
        XCTAssertEqual(model.languageTools.translation, ToolSectionState())

        model.applySource(content: pngPayload(width: 3, height: 4), type: .image, itemID: 3, hash: "i", editorOnly: true)
        XCTAssertEqual(model.mode, .image)
        model.languageTools.setVisible(false)
        model.languageTools.setVisible(true)
        XCTAssertEqual(model.languageTools.ocr, ToolSectionState())
        XCTAssertEqual(model.languageTools.translation, ToolSectionState())

        apply(model, "42")
        XCTAssertEqual(model.outputs.hex, "2A")
        XCTAssertTrue(model.languageTools.translation.isLoading)
        model.languageTools.setVisible(false)
    }

    func testConversionGroupsMatchPythonLayout() {
        XCTAssertEqual(CalculatorModel.groups.map { $0.section.title }, ["进制转换", "地址转换", "字符转码"])
        XCTAssertEqual(CalculatorModel.groups[0].rows.map(\.label), ["Binary", "Octal", "Decimal", "Hex", "Bytes"])
        XCTAssertEqual(CalculatorModel.groups[1].rows.map(\.label), ["EVM", "Tron", "Tron Hex"])
        XCTAssertEqual(CalculatorModel.groups[2].rows.map(\.label), ["ASCII Codes", "ASCII Text", "Unicode Escapes", "Unicode Text"])
        XCTAssertEqual(CalculatorModel().expandedSections, Set(ConversionSection.allCases))
    }

    func testTimestampRowsFollowSource() {
        let model = makeModel()
        apply(model, "1700000000")
        XCTAssertEqual(model.outputs.timestamp, "1700000000")
        XCTAssertEqual(model.outputs.utc, "2023-11-14 22:13:20")
    }

    // MARK: Lock state machine

    func testUserEditAutoLocksOnceWithToast() {
        let language = UIStrings.language
        defer { UIStrings.language = language }
        UIStrings.language = .chinese
        let model = makeModel()
        apply(model, "a")
        model.userEdited("ab")
        XCTAssertTrue(model.isLocked)
        XCTAssertEqual(model.lockTitle, "已锁定")
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(toasts[0].0, "编辑区已自动锁定")
        XCTAssertEqual(toasts[0].1, 1.6)
        model.userEdited("abc")
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(model.text, "abc")
    }

    func testLockedEditorKeepsTextButConversionsFollow() {
        let model = makeModel()
        apply(model, "hello")
        model.userEdited("mine")
        apply(model, "255")
        XCTAssertEqual(model.text, "mine")
        XCTAssertEqual(model.outputs.hex, "FF")
    }

    func testForcedClearUnlocksAndClearsEverything() {
        let model = makeModel()
        apply(model, "255")
        model.userEdited("mine")
        model.clearSource()
        XCTAssertFalse(model.isLocked)
        XCTAssertEqual(model.text, "")
        XCTAssertEqual(model.outputs, CalculatorLogic.Outputs())
        XCTAssertEqual(model.mode, .text)
    }

    func testLockButtonTogglesTitleAndTooltip() {
        let language = UIStrings.language
        defer { UIStrings.language = language }
        UIStrings.language = .chinese
        let model = makeModel()
        XCTAssertEqual(model.lockTitle, "跟随")
        XCTAssertEqual(model.lockTooltip, "当前会跟随选中或复制的内容")
        model.toggleLock()
        XCTAssertTrue(model.isLocked)
        XCTAssertEqual(model.lockTooltip, "编辑区已锁定，不会被选中或复制的内容覆盖")
        model.toggleLock()
        XCTAssertFalse(model.isLocked)
        XCTAssertTrue(toasts.isEmpty)
    }

    func testEnglishLockTitles() {
        let language = UIStrings.language
        defer { UIStrings.language = language }
        UIStrings.language = .english
        let model = makeModel()
        XCTAssertEqual(model.lockTitle, "Follow")
        model.toggleLock()
        XCTAssertEqual(model.lockTitle, "Locked")
    }

    func testHidingWindowReleasesLock() {
        let model = makeModel()
        model.toggleLock()
        model.windowVisibilityChanged(true)
        XCTAssertTrue(model.isLocked)
        model.windowVisibilityChanged(false)
        XCTAssertFalse(model.isLocked)
    }

    func testWrapStartsUncheckedWithWrappingOn() {
        let model = makeModel()
        XCTAssertFalse(model.noWrap)
    }

    // MARK: Toolbar text actions

    func testPrettyAndMinify() {
        let model = makeModel()
        apply(model, "{\"a\":1}")
        model.prettyJSON()
        XCTAssertEqual(model.text, "{\n  \"a\": 1\n}")
        XCTAssertTrue(model.isLocked, "setPlainText counts as an edit")
        model.minifyJSON()
        XCTAssertEqual(model.text, "{\"a\":1}")
    }

    func testPrettyWithoutJSONToastsAndKeepsText() {
        let model = makeModel()
        apply(model, "plain text")
        model.prettyJSON()
        XCTAssertEqual(model.text, "plain text")
        XCTAssertEqual(toasts.last?.0, "未找到可解析的 JSON 片段")
        XCTAssertEqual(toasts.last?.1, 1.8)
        XCTAssertFalse(model.isLocked)
    }

    func testPartialPrettyReportsFailedSegments() {
        let model = makeModel()
        apply(model, "{\"a\":1} {bad")
        model.prettyJSON()
        XCTAssertTrue(toasts.last?.0.hasPrefix("已美化 1 段，") == true)
        XCTAssertTrue(toasts.last?.0.hasSuffix("段未能解析（保留原样）") == true)
        XCTAssertEqual(toasts.last?.1, 2.2)
    }

    func testTrimCleansOrToasts() {
        let model = makeModel()
        apply(model, "a  \nb")
        model.trim()
        XCTAssertEqual(model.text, "a\nb")
        apply(model, "x")
        model.releaseLock()
        apply(model, "clean")
        model.trim()
        XCTAssertEqual(toasts.last?.0, "没有多余空白可清理")
        XCTAssertEqual(toasts.last?.1, 1.5)
    }

    func testClearAndCopy() {
        let model = makeModel()
        apply(model, "abc")
        model.copyText()
        XCTAssertEqual(pasteboard, ["abc"])
        model.clearText()
        XCTAssertEqual(model.text, "")
        XCTAssertTrue(model.isLocked)
        model.copyText()
        XCTAssertEqual(pasteboard, ["abc"], "empty text is not copied")
    }

    func testConversionCopyToast() {
        let model = makeModel()
        model.copyConversion(label: "Hex", value: "")
        XCTAssertTrue(toasts.isEmpty)
        model.copyConversion(label: "Hex", value: "FF")
        XCTAssertEqual(pasteboard, ["FF"])
        XCTAssertEqual(toasts.last?.0, "已复制 Hex")
        XCTAssertEqual(toasts.last?.1, 1.4)
    }

    // MARK: Image

    func testImageSourceFitsAndHidesConversions() {
        let model = makeModel()
        model.areaSize = CGSize(width: 400, height: 240)
        model.applySource(content: pngPayload(width: 800, height: 600), type: .image, itemID: 1, hash: "h")
        XCTAssertEqual(model.mode, .image)
        XCTAssertEqual(model.imagePixelSize, CGSize(width: 800, height: 600))
        XCTAssertEqual(model.imageScale, 0.4, accuracy: 0.0001)
        XCTAssertEqual(model.outputs, CalculatorLogic.Outputs())
        XCTAssertFalse(model.canOpenExternal)
        XCTAssertEqual(model.scaledImageSize, CGSize(width: 320, height: 240))
        model.actualSize()
        XCTAssertEqual(model.scaledImageSize, model.imagePixelSize)
        model.resetZoom()
        XCTAssertEqual(model.imageScale, 0.4, accuracy: 0.0001)
    }

    func testSmallImageIsNotUpscaledAndZoomMathClamps() {
        let model = makeModel()
        model.areaSize = CGSize(width: 400, height: 240)
        model.applySource(content: pngPayload(width: 100, height: 50), type: .image, itemID: 1, hash: "h")
        XCTAssertEqual(model.imageScale, 1.0, accuracy: 0.0001)
        model.zoomIn()
        XCTAssertEqual(model.imageScale, 1.25, accuracy: 0.0001)
        model.zoomOut(); model.zoomOut()
        XCTAssertEqual(model.imageScale, 0.8, accuracy: 0.0001)
        model.resetZoom()
        XCTAssertEqual(model.imageScale, 1.0, accuracy: 0.0001)
        for _ in 0..<40 { model.zoomIn() }
        XCTAssertEqual(model.imageScale, 8.0, accuracy: 0.0001)
        for _ in 0..<80 { model.zoomOut() }
        XCTAssertEqual(model.imageScale, 0.05, accuracy: 0.0001)
        XCTAssertEqual(model.zoomResetTooltip, "还原（适应窗口）· 当前 5%")
    }

    func testFitFallsBackWhenAreaUnknown() {
        let model = makeModel()
        model.applySource(content: pngPayload(width: 800, height: 600), type: .image, itemID: 1, hash: "h")
        XCTAssertEqual(model.imageScale, 0.4, accuracy: 0.0001)
    }

    func testInvalidImageShowsMessage() {
        let model = makeModel()
        model.applySource(content: "not base64 image", type: .image, itemID: 1, hash: "h")
        XCTAssertEqual(model.mode, .text)
        XCTAssertEqual(model.text, "无法显示图片内容")
        XCTAssertFalse(model.isReadOnly)
    }

    func testSwitchingBackToTextLeavesImageMode() {
        let model = makeModel()
        model.applySource(content: pngPayload(width: 10, height: 10), type: .image, itemID: 1, hash: "h")
        apply(model, "text again")
        XCTAssertEqual(model.mode, .text)
        XCTAssertNil(model.image)
        XCTAssertEqual(model.text, "text again")
        XCTAssertTrue(model.canOpenExternal)
    }

    func testCopyInImageModeUsesImagePasteboard() {
        let model = makeModel()
        var copied: [NSImage] = []
        model.copyImageToPasteboard = { copied.append($0) }
        model.applySource(content: pngPayload(width: 10, height: 10), type: .image, itemID: 1, hash: "h")
        model.copyText()
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(pasteboard.isEmpty)
    }

    // MARK: File preview

    func testFilePreviewListsPathsAndSizes() {
        let model = makeModel(fileSizes: ["/tmp/a.txt": 12, "/tmp/b.bin": 2048])
        model.applySource(content: "/tmp/a.txt\nfile:///tmp/b.bin\n/tmp/missing", type: .file, itemID: 1, hash: "h")
        XCTAssertEqual(model.mode, .file)
        XCTAssertTrue(model.isReadOnly)
        XCTAssertNotNil(model.fileIcon)
        XCTAssertEqual(
            model.text,
            "Path: /tmp/a.txt\nSize: 12 B\n\nPath: /tmp/b.bin\nSize: 2.0 KB\n\nPath: /tmp/missing\nSize: Unknown"
        )
        XCTAssertEqual(model.outputs, CalculatorLogic.Outputs(), "paths never feed the converters")
        XCTAssertTrue(model.canOpenExternal)
    }

    func testURLWithoutLocalPathStaysEditableText() {
        let model = makeModel()
        model.applySource(content: "https://example.com/a", type: .url, itemID: 1, hash: "h")
        XCTAssertEqual(model.mode, .text)
        XCTAssertFalse(model.isReadOnly)
        XCTAssertEqual(model.text, "https://example.com/a")
        XCTAssertNil(model.fileIcon)
    }

    func testLeavingFilePreviewResetsReadOnly() {
        let model = makeModel()
        model.applySource(content: "/tmp/a.txt", type: .file, itemID: 1, hash: "h")
        apply(model, "42")
        XCTAssertFalse(model.isReadOnly)
        XCTAssertEqual(model.mode, .text)
        XCTAssertNil(model.fileIcon)
    }

    // MARK: External editor

    func testExternalOpenSuccessReleasesLock() {
        let model = makeModel()
        apply(model, "{\"a\":1}")
        model.toggleLock()
        model.openInExternalEditor()
        XCTAssertEqual(editor.opened, ["{\"a\":1}"])
        XCTAssertFalse(model.isLocked)
        XCTAssertEqual(toasts.last?.0, "已在 SubEthaEdit 中打开")
        XCTAssertEqual(toasts.last?.1, 1.6)
    }

    func testExternalOpenNeedsText() {
        let model = makeModel()
        apply(model, "   ")
        XCTAssertFalse(model.canOpenExternal)
        model.openInExternalEditor()
        XCTAssertEqual(toasts.last?.0, "当前没有可打开的文本")
        XCTAssertTrue(editor.opened.isEmpty)
    }

    func testExternalOpenMissingAppAndFailureAlerts() {
        let model = makeModel()
        apply(model, "text")
        editor.isInstalled = false
        model.openInExternalEditor()
        XCTAssertEqual(alerts.last?.0, "无法打开")
        XCTAssertEqual(alerts.last?.1, "未找到 SubEthaEdit，请确认应用已安装。")
        XCTAssertEqual(alerts.last?.2, false)

        editor.isInstalled = true
        editor.shouldFail = true
        model.toggleLock()
        model.openInExternalEditor()
        XCTAssertEqual(alerts.last?.0, "打开失败")
        XCTAssertEqual(alerts.last?.1, "无法在 SubEthaEdit 中打开当前内容。")
        XCTAssertEqual(alerts.last?.2, true)
        XCTAssertTrue(model.isLocked, "failure keeps the lock")
    }

    func testExternalEditorSuffix() {
        XCTAssertEqual(SubEthaEditLauncher.suffix(for: "{\"a\": [1, 2]}"), ".json")
        XCTAssertEqual(SubEthaEditLauncher.suffix(for: " [1] "), ".json")
        XCTAssertEqual(SubEthaEditLauncher.suffix(for: "123"), ".txt")
        XCTAssertEqual(SubEthaEditLauncher.suffix(for: "\"str\""), ".txt")
        XCTAssertEqual(SubEthaEditLauncher.suffix(for: "{bad"), ".txt")
    }

    func testLanguageToolsReceivesSource() {
        let model = makeModel()
        apply(model, "你好")
        XCTAssertEqual(model.languageTools.directionLabel, "中 → 英")
    }
}
