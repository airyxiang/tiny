import XCTest
@testable import DevBox

final class LinkRecognitionTests: XCTestCase {
    private func item(_ content: String, type: ClipboardContentType = .text) -> ClipboardItem {
        ClipboardItem(id: 0, content: content, contentType: type, timestamp: Date(),
                      tags: [], pinned: false, encrypted: false, contentHash: nil)
    }

    func testStandaloneLinksPreserveOriginalContent() {
        for text in ["https://example.com/path?a=1&b=2#top", "http://localhost:8080",
                     "www.example.com", "WWW.example.com/path", " HTTPS://example.com/中文\n"] {
            let link = item(text)
            XCTAssertEqual(link.contentType, .url, text)
            XCTAssertEqual(link.content, text)
        }
    }

    func testMixedTextAndNativeTypes() {
        for text in ["查看 https://example.com", "https://example.com description",
                     "https://a.com\nhttps://b.com", "https://", "www.", "www.a@b.com",
                     "https://bad host", "/Users/example/file.txt"] {
            XCTAssertEqual(item(text).contentType, .text, text)
        }
        XCTAssertEqual(item("/Users/example/file.txt", type: .file).contentType, .file)
        XCTAssertEqual(item("mailto:demo@example.com", type: .url).contentType, .url)
        XCTAssertEqual(item("https://example.com", type: .image).contentType, .image)
    }

    @MainActor
    func testLegacyLinkFilteringAndDeduplication() async throws {
        let previous = ProcessInfo.processInfo.environment["CLIP_PANEL_DB_PATH"]
        let path = NSTemporaryDirectory() + "tiny-links-\(UUID().uuidString).db"
        try Data().write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        setenv("CLIP_PANEL_DB_PATH", path, 1)
        defer {
            if let previous { setenv("CLIP_PANEL_DB_PATH", previous, 1) }
            else { unsetenv("CLIP_PANEL_DB_PATH") }
        }
        let db = try Database()
        guard db.path.path == path else { throw DatabaseError.open("Expected isolated test database") }
        let address = "https://example.com/path"
        let id = try db.save(item(address))
        try db.execute("UPDATE clipboard_items SET content_type='text' WHERE id=\(id)")
        try db.addFavorite(from: id, tags: ["demo"])
        let state = AppState(database: db)
        state.monitor.stop()
        state.typeFilters = [.link]
        XCTAssertEqual(state.visibleItems.map(\.id), [id])
        XCTAssertEqual(state.favorites.first?.contentType, .url)
        await state.record(item(address)).value
        await state.record(item(address, type: .url)).value
        XCTAssertEqual(state.visibleItems.map(\.id), [id])
        XCTAssertEqual(try db.count(), 1)
        state.typeFilters = [.text]
        XCTAssertTrue(state.visibleItems.isEmpty)
        var legacy = false
        try db.query("SELECT id FROM clipboard_items WHERE content_type='text'") { _ in legacy = true }
        XCTAssertTrue(legacy)
    }
}
