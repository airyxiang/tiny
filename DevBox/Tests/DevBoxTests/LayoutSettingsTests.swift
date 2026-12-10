import XCTest
@testable import DevBox

@MainActor
final class LayoutSettingsTests: XCTestCase {
    func testLayoutPersistsAndRestoresThroughSettings() throws {
        let database = try Database(path: URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("layout-\(UUID().uuidString)/test.db"))
        let state = AppState(database: database)
        state.monitor.stop()
        state.settings.historyWidthRatio = 0.62
        state.settings.calculatorHeightRatio = 0.48
        state.settings.editorWidthRatio = 0.42
        state.settings.languageToolsWidthRatio = 0.64
        state.saveLayout()
        let loaded = AppSettings.load(from: database)
        XCTAssertEqual(loaded.historyWidthRatio, 0.62)
        XCTAssertEqual(loaded.calculatorHeightRatio, 0.48)
        XCTAssertEqual(loaded.editorWidthRatio, 0.42)
        XCTAssertEqual(loaded.languageToolsWidthRatio, 0.64)

        var draft = SettingsDraft(loaded)
        let defaults = AppSettings()
        draft.historyWidthRatio = defaults.historyWidthRatio
        draft.calculatorHeightRatio = defaults.calculatorHeightRatio
        draft.editorWidthRatio = defaults.editorWidthRatio
        draft.languageToolsWidthRatio = defaults.languageToolsWidthRatio
        state.applySettingsDraft(draft)
        let restored = AppSettings.load(from: database)
        XCTAssertEqual(restored.historyWidthRatio, 0.70)
        XCTAssertEqual(restored.calculatorHeightRatio, 0.40)
        XCTAssertEqual(restored.editorWidthRatio, 0.50)
        XCTAssertEqual(restored.languageToolsWidthRatio, 0.50)
    }
}
