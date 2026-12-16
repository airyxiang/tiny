import AppKit
import XCTest
@testable import DevBox

@MainActor
final class GridNavigationTests: XCTestCase {
    func testHistoryGridFitsThreeCardsAtDefaultSplit() {
        let width = (WindowController.normalSize.width - 30) * AppSettings().historyWidthRatio - 16
        let layout = HistoryList.layout(width: width, mode: .cards, minimal: false)
        XCTAssertEqual(layout.columns, 3)
        XCTAssertLessThanOrEqual(layout.itemWidth * 3 + layout.spacing * 2 + layout.padding, width)
        XCTAssertEqual(HistoryList.layout(width: 360, mode: .cards, minimal: false).columns, 1)
        XCTAssertEqual(HistoryList.layout(width: width, mode: .list, minimal: false).columns, 1)
        XCTAssertEqual(HistoryList.layout(width: width, mode: .cards, minimal: true).columns, 1)
    }

    private func makeState() async throws -> AppState {
        let dir = NSTemporaryDirectory() + "devbox-nav-\(UUID().uuidString)"
        setenv("CLIP_PANEL_DB_PATH", dir + "/devbox.db", 1)
        let state = AppState(database: try Database())
        state.monitor.stop()
        for index in 0..<10 {
            await state.record(ClipboardItem(id: 0, content: "grid-nav-\(UUID().uuidString)-\(index)", contentType: .text, timestamp: Date(), tags: [], pinned: false, encrypted: false, contentHash: nil)).value
        }
        return state
    }

    func testMinimalModeSelectionSearchAndReturn() async throws {
        let state = try await makeState()
        let original = state.viewMode
        let items = state.visibleItems
        XCTAssertEqual(WindowController.minimalSize, NSSize(width: 420, height: 360))
        state.toggleMinimal()
        XCTAssertEqual(state.viewMode, .list)
        XCTAssertEqual(state.selectedItemID, items.first?.id)
        state.moveMinimalSelection(by: 1)
        XCTAssertEqual(state.selectedItemID, items[1].id)
        state.moveMinimalSelection(by: -1)
        XCTAssertEqual(state.selectedItemID, items.first?.id)
        state.search = items[4].content
        state.moveMinimalSelection(by: 1)
        XCTAssertEqual(state.selectedItemID, items[4].id)
        state.search = "no-matches"
        state.moveMinimalSelection(by: 1)
        XCTAssertNil(state.selectedItemID)
        state.search = ""
        XCTAssertEqual(state.selectedItemID, items.first?.id)
        state.toggleMinimal()
        XCTAssertFalse(state.minimalMode)
        XCTAssertEqual(state.viewMode, original)
    }

    func testVerticalMoveJumpsOneRowAndKeepsColumn() async throws {
        let state = try await makeState()
        let list = state.visibleItems
        state.select(list[1])
        state.moveSelection(rows: 1, columns: 4)
        XCTAssertEqual(state.selectedItemID, list[5].id)
        state.moveSelection(rows: 1, columns: 4)
        XCTAssertEqual(state.selectedItemID, list[9].id)
        state.moveSelection(rows: -1, columns: 4)
        XCTAssertEqual(state.selectedItemID, list[5].id)
    }

    func testVerticalMoveStaysPutOutsideGrid() async throws {
        let state = try await makeState()
        let list = state.visibleItems
        state.select(list[2])
        state.moveSelection(rows: -1, columns: 4)
        XCTAssertEqual(state.selectedItemID, list[2].id)
        let lastRowStart = ((list.count - 1) / 4) * 4
        state.select(list[lastRowStart])
        state.moveSelection(rows: 1, columns: 4)
        XCTAssertEqual(state.selectedItemID, list[lastRowStart].id)
    }

    func testVerticalMoveIntoShortLastRowClampsToLastItem() async throws {
        let state = try await makeState()
        let list = state.visibleItems
        let columns = 4
        let lastRow = (list.count - 1) / columns
        guard lastRow > 0, list.count % columns != 0 else { return }
        let source = (lastRow - 1) * columns + (columns - 1)
        state.select(list[source])
        state.moveSelection(rows: 1, columns: columns)
        XCTAssertEqual(state.selectedItemID, list[list.count - 1].id)
    }

    func testSingleColumnVerticalMoveIsOneItem() async throws {
        let state = try await makeState()
        let list = state.visibleItems
        state.select(list[3])
        state.moveSelection(rows: 1, columns: 1)
        XCTAssertEqual(state.selectedItemID, list[4].id)
        state.moveSelection(rows: -1, columns: 1)
        XCTAssertEqual(state.selectedItemID, list[3].id)
    }
}
