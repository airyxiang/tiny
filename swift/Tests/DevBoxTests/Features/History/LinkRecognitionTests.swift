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
        let db = try isolatedDatabase()
        let address = "https://example.com/path"
        let id = try db.save(item(address))
        try db.execute("UPDATE clipboard_items SET content_type='text' WHERE id=\(id)")
        try db.addFavorite(from: id, tags: ["demo"])
        let state = isolatedState(database: db)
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
