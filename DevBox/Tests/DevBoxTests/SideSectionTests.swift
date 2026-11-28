import XCTest
@testable import DevBox

final class DiffEngineTests: XCTestCase {
    func testLinesMatchSplitlines() {
        XCTAssertEqual(DiffEngine.lines(""), [""])
        XCTAssertEqual(DiffEngine.lines("a\nb\n"), ["a", "b"])
        XCTAssertEqual(DiffEngine.lines("a\r\nb"), ["a", "b"])
        XCTAssertEqual(DiffEngine.lines("\n"), [""])
    }

    func testIdenticalIsAllEqual() {
        let rows = DiffEngine.rows(left: ["a", "b"], right: ["a", "b"])
        XCTAssertEqual(rows.map(\.leftKind), [.equal, .equal])
        XCTAssertEqual(rows.map(\.rightKind), [.equal, .equal])
    }

    func testInsertAndDeletePadTheOtherSide() {
        let inserted = DiffEngine.rows(left: ["a", "c"], right: ["a", "b", "c"])
        XCTAssertEqual(inserted[1], DiffRow(leftText: "", rightText: "b", leftKind: .pad, rightKind: .insert))
        let deleted = DiffEngine.rows(left: ["a", "b", "c"], right: ["a", "c"])
        XCTAssertEqual(deleted[1], DiffRow(leftText: "b", rightText: "", leftKind: .delete, rightKind: .pad))
    }

    func testReplacePairsLinesThenPads() {
        let rows = DiffEngine.rows(left: ["a", "x", "y", "z"], right: ["a", "q", "z"])
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[1], DiffRow(leftText: "x", rightText: "q", leftKind: .replace, rightKind: .replace))
        XCTAssertEqual(rows[2], DiffRow(leftText: "y", rightText: "", leftKind: .replace, rightKind: .pad))
        XCTAssertEqual(rows[3].leftKind, .equal)
    }

    func testRowsReconstructBothSides() {
        let left = ["one", "two", "three", "four", "five"]
        let right = ["zero", "one", "three", "FOUR", "five", "six"]
        let rows = DiffEngine.rows(left: left, right: right)
        XCTAssertEqual(rows.filter { $0.leftKind != .pad }.map(\.leftText), left)
        XCTAssertEqual(rows.filter { $0.rightKind != .pad }.map(\.rightText), right)
    }

    func testEmptyAgainstContent() {
        let rows = DiffEngine.rows(left: [""], right: ["a", "b"])
        XCTAssertEqual(rows.filter { $0.rightKind != .pad }.map(\.rightText), ["a", "b"])
    }

    func testIntralineRanges() {
        let result = DiffEngine.intraline(left: "hello world", right: "hello there")
        XCTAssertFalse(result.left.isEmpty)
        XCTAssertFalse(result.right.isEmpty)
        XCTAssertTrue(result.left.allSatisfy { $0.lowerBound >= 6 })
        XCTAssertTrue(result.right.allSatisfy { $0.lowerBound >= 6 })
        let same = DiffEngine.intraline(left: "abc", right: "abc")
        XCTAssertTrue(same.left.isEmpty && same.right.isEmpty)
    }

    func testIntralinePureInsertion() {
        let result = DiffEngine.intraline(left: "ac", right: "abc")
        XCTAssertTrue(result.left.isEmpty)
        XCTAssertEqual(result.right, [1..<2])
    }
}

final class FavoriteTagTests: XCTestCase {
    func testDatabaseDecodesLegacyStringTags() {
        XCTAssertEqual(Database.decodeTags("[\"tag\"]"), ["tag"])
        XCTAssertEqual(Database.decodeTags("\"tag\""), ["tag"])
        XCTAssertEqual(Database.decodeTags("[]"), [])
        XCTAssertEqual(Database.decodeTags("not-json"), [])
    }

    func testValidation() {
        XCTAssertEqual(FavoriteTag.validate("工作"), .valid("工作"))
        XCTAssertEqual(FavoriteTag.validate("  tag  "), .valid("tag"))
        XCTAssertEqual(FavoriteTag.validate(""), .empty)
        XCTAssertEqual(FavoriteTag.validate("   "), .empty)
        XCTAssertEqual(FavoriteTag.validate(String(repeating: "a", count: 20)), .valid(String(repeating: "a", count: 20)))
        XCTAssertEqual(FavoriteTag.validate(String(repeating: "a", count: 21)), .tooLong)
    }

    func testValidationMessages() {
        XCTAssertEqual(FavoriteTag.Validation.empty.message, "输入不能为空")
        XCTAssertEqual(FavoriteTag.Validation.tooLong.message, "标签长度应在1到20个字符之间。")
        XCTAssertNil(FavoriteTag.Validation.valid("x").message)
    }

    func testDragPayloadParsing() {
        XCTAssertEqual(FavoriteTag.itemID(fromPayload: "item-id:42"), 42)
        XCTAssertEqual(FavoriteTag.itemID(fromPayload: "42"), 42)
        XCTAssertNil(FavoriteTag.itemID(fromPayload: "item-id:abc"))
        XCTAssertNil(FavoriteTag.itemID(fromPayload: "hello"))
    }

    func testSettingsDraftKeywords() {
        XCTAssertEqual(SettingsDraft.keywords(fromText: " a \n\n b\n"), ["a", "b"])
        XCTAssertEqual(SensitiveCorner.normalized("top-left"), "top-left")
        XCTAssertEqual(SensitiveCorner.normalized("nope"), "bottom-right")
    }
}
