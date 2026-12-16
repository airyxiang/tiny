import AppKit
import XCTest
@testable import DevBox

@MainActor
final class PerformanceTests: XCTestCase {
    private func makeState() throws -> AppState {
        let previous = ProcessInfo.processInfo.environment["CLIP_PANEL_DB_PATH"]
        let path = NSTemporaryDirectory() + "devbox-perf-\(UUID().uuidString)/devbox.db"
        setenv("CLIP_PANEL_DB_PATH", path, 1)
        defer {
            if let previous { setenv("CLIP_PANEL_DB_PATH", previous, 1) }
            else { unsetenv("CLIP_PANEL_DB_PATH") }
        }
        let db = try Database()
        guard db.path.path == path else { throw DatabaseError.open("Expected isolated test database") }
        try db.execute("DELETE FROM clipboard_items; DELETE FROM clipboard_blobs")
        let state = AppState(database: db)
        state.monitor.stop()
        state.settings.sensitiveKeywords = []
        state.settings.maxItems = 100
        return state
    }

    private func item(_ content: String, type: ClipboardContentType = .text) -> ClipboardItem {
        ClipboardItem(id: 0, content: content, contentType: type, timestamp: Date(), tags: [],
                      pinned: false, encrypted: false, contentHash: nil)
    }

    func testRepeatedNavigation() throws {
        let state = try makeState()
        let body = String(repeating: "Example ", count: 1024)
        for i in 0..<100 { _ = try state.database.save(item(body + String(i))) }
        state.reload()
        state.settings.sensitiveKeywords = ["not-found"]
        state.settings.sensitivePanelHidden = true
        state.search = "example"
        state.focusFirstCandidate()
        XCTAssertEqual(state.visibleItems.count, 100)
        let start = ContinuousClock.now
        for _ in 0..<50 {
            state.moveSelection(by: 1)
            XCTAssertNotNil(state.selectedItem)
        }
        print("Navigation 50 steps: \(start.duration(to: .now))")
        XCTAssertEqual(state.selectedItemID, state.visibleItems[50].id)
    }

    func testSearchInvalidationAndImmediateNavigation() async throws {
        let state = try makeState()
        await state.record(item("Alpha")).value
        await state.record(item("Beta")).value
        state.search = "alpha"
        state.focusFirstCandidate()
        XCTAssertEqual(state.selectedItem?.content, "Alpha")
        state.search = "no match"
        state.search = "BETA"
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(state.visibleItems.map(\.content), ["Beta"])
        state.search = ""
        state.settings.sensitivePanelHidden = true
        state.settings.sensitiveKeywords = ["ALPHA"]
        XCTAssertEqual(state.visibleItems.map(\.content), ["Beta"])
        state.settings.sensitiveKeywords = ["beta"]
        XCTAssertEqual(state.visibleItems.map(\.content), ["Alpha"])
        state.typeFilters = [.image]
        XCTAssertTrue(state.visibleItems.isEmpty)
        state.minimalMode = true
        XCTAssertEqual(state.visibleItems.map(\.content), ["Alpha"])
        state.settings.sensitivePanelHidden = false
        XCTAssertEqual(state.visibleItems.count, 2)
    }

    func testUnpinRestoresChronologicalOrder() async throws {
        let state = try makeState()
        await state.record(item("older")).value
        let older = try XCTUnwrap(state.items.first)
        await state.record(item("newer")).value
        state.setPinned(true, for: older)
        XCTAssertEqual(state.items.first?.id, older.id)
        state.setPinned(false, for: older)
        XCTAssertEqual(state.items.map(\.content), ["newer", "older"])
        XCTAssertFalse(try XCTUnwrap(state.database.loadItems().first { $0.id == older.id }).pinned)
    }

    func testOrderedCaptureDedupAndTrim() async throws {
        let state = try makeState()
        state.settings.maxItems = 2
        state.record(item("first"))
        state.record(item("second"))
        await state.record(item("first")).value
        XCTAssertEqual(state.items.map(\.content), ["first", "second"])
        state.pin(state.items[1])
        await state.record(item("third")).value
        XCTAssertEqual(state.items.map(\.content), ["third", "second"])
        XCTAssertEqual(state.totalItemCount, 2)
        XCTAssertEqual(try state.database.count(), 2)
        XCTAssertTrue(try state.database.loadItems().first?.pinned == true)
    }

    func testImageRollbackAndLazyPayload() async throws {
        let state = try makeState()
        let db = state.database
        let image = item("sample", type: .image)
        try db.execute("CREATE TRIGGER reject_blob BEFORE INSERT ON clipboard_blobs BEGIN SELECT RAISE(ABORT,'test'); END")
        XCTAssertThrowsError(try db.save(image))
        XCTAssertEqual(try db.count(), 0)
        try db.execute("DROP TRIGGER reject_blob")
        await state.record(image).value
        let stored = try XCTUnwrap(state.items.first)
        XCTAssertTrue(stored.content.isEmpty)
        let payload = await state.loadImagePayload(for: stored)
        XCTAssertEqual(payload, image.content)
        XCTAssertEqual(try db.removeItems([stored.id]), 1)
        XCTAssertNil(try db.imagePayload(stored.id))
    }

    func testThumbnailAndNumericConversions() throws {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 400,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let thumb = try XCTUnwrap(ImageCodec.thumbnail(from: data.base64EncodedString(), maxSide: 96))
        XCTAssertEqual(thumb.size, NSSize(width: 96, height: 48))
        for radix in [2, 8, 16] {
            let digits = String(repeating: "101", count: 80)
            XCTAssertEqual(BigInteger.parse(digits, radix: radix)?.toString(radix: radix), digits)
        }
        XCTAssertEqual(String(repeating: " ", count: 100000).appending("中  ").trimmingPythonWhitespace(), "中")
    }

    func testSupersededConversionCannotOverwriteSelection() async throws {
        let model = CalculatorModel()
        let source = String(repeating: " ", count: 5000) + "255"
        model.updateConversions(source)
        model.updateConversions("16")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(model.outputs.hex, "10")
        model.updateConversions(source)
        for _ in 0..<50 where model.outputs.hex.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.outputs.hex, "FF")
    }
}
