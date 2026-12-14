import XCTest
@testable import DevBox

final class ConversionTests: XCTestCase {
    func testPrettyJSON() { XCTAssertEqual(TextConversion.prettyJSON("{\"b\":1,\"a\":2}"), "{\n  \"a\" : 2,\n  \"b\" : 1\n}") }
    func testTrim() { XCTAssertEqual(TextConversion.trim("  hello   world\n\n next "), "hello world\n\n next") }
    func testTOTP() { XCTAssertEqual(TOTP.code(secret: "JBSWY3DPEHPK3PXP", date: Date(timeIntervalSince1970: 0)), "282760") }
}
