import AppKit
import XCTest
@testable import DevBox

final class SensitiveMatcherTests: XCTestCase {
    func testCommandBoundaries() {
        let matcher = SensitiveMatcher(["key", "pass", "123"])
        for text in ["monkey", "keygen", "key2", "2key", "--bypass-cache", "1234", "a123b"] {
            XCTAssertFalse(matcher.matches(normalized: text))
            XCTAssertEqual(matcher.matchingKeywords(in: text), [])
        }
        for text in ["KEY=value", "monkey --Key=value", "API_KEY", "中文key参数", "key-key"] {
            XCTAssertEqual(matcher.matchingKeywords(in: text), ["key"])
            XCTAssertTrue(matcher.matches(normalized: text.lowercased()))
        }
        XCTAssertEqual(matcher.matchingKeywords(in: "--pass 123"), ["pass", "123"])
    }

    func testLiteralsAndDistinctMatches() {
        let matcher = SensitiveMatcher(["  Token ", "token", " ", "", "密钥", "a.b", "[x]", "C++"])
        XCTAssertEqual(matcher.matchingKeywords(in: "TOKEN token 这是密钥内容 a.b [x] C++"),
                       ["Token", "密钥", "a.b", "[x]", "C++"])
        XCTAssertEqual(matcher.matchingKeywords(in: "axb x"), [])
        XCTAssertTrue(SensitiveMatcher(["", " \n\t"]).isEmpty)
    }

    @MainActor
    func testCachedHistoryUsesCurrentRules() {
        let item = ClipboardItem(id: 1, content: "monkey", contentType: .text, timestamp: Date(),
                                 tags: [], pinned: false, encrypted: false, contentHash: nil)
        let initial = SensitiveMatcher(["key"])
        item.cacheSensitivity(item.searchText, matcher: initial, matches: initial.matches(normalized: item.searchText))
        XCTAssertFalse(item.matchesSensitive(initial))
        XCTAssertTrue(item.matchesSensitive(SensitiveMatcher(["MONKEY"])))
        XCTAssertFalse(item.matchesSensitive(initial))
    }

    @MainActor
    func testNewCopyInvalidatesPreviousWarningEvenIfTextRepeats() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let matcher = SensitiveMatcher(["key"])
        board.clearContents()
        XCTAssertTrue(board.setString("key=value", forType: .string))
        let first = try XCTUnwrap(SensitiveClipboardSnapshot(board))
        XCTAssertTrue(first.isCurrent)
        XCTAssertEqual(matcher.matchingKeywords(in: first.text), ["key"])
        board.clearContents()
        XCTAssertTrue(board.setString("monkey", forType: .string))
        XCTAssertFalse(first.isCurrent)
        let next = try XCTUnwrap(SensitiveClipboardSnapshot(board))
        XCTAssertTrue(matcher.matchingKeywords(in: next.text).isEmpty)
        board.clearContents()
        XCTAssertNil(SensitiveClipboardSnapshot(board))
        XCTAssertTrue(board.setString(first.text, forType: .string))
        XCTAssertFalse(first.isCurrent)
        XCTAssertFalse(next.isCurrent)
    }
}
