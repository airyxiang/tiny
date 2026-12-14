import XCTest
@testable import DevBox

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
