import XCTest
@testable import DevBox

final class TolerantJSONTests: XCTestCase {
    func testEmptyInputIsPassthrough() {
        let result = TolerantJSON.pretty("   ")
        XCTAssertFalse(result.fullyParsed)
        XCTAssertEqual(result.parsedSegments, 0)
        XCTAssertEqual(result.text, "   ")
    }

    func testValidJSONIsFullyParsedAndKeepsKeyOrder() {
        let result = TolerantJSON.pretty(#"{"b":1,"a":2}"#)
        XCTAssertTrue(result.fullyParsed)
        XCTAssertEqual(result.parsedSegments, 1)
        XCTAssertEqual(result.failedSegments, 0)
        XCTAssertEqual(result.text, "{\n  \"b\": 1,\n  \"a\": 2\n}")
    }

    func testUnicodeIsPreserved() {
        XCTAssertTrue(TolerantJSON.pretty(#"{"name":"你好"}"#).text.contains("你好"))
        XCTAssertEqual(TolerantJSON.minify(#"{"name": "你好"}"#).text, #"{"name":"你好"}"#)
    }

    func testEmbeddedSegmentIsExtracted() {
        let result = TolerantJSON.pretty(#"log line {"k": "v"} trailing"#)
        XCTAssertEqual(result.parsedSegments, 1)
        XCTAssertTrue(result.text.contains(#""k": "v""#))
        XCTAssertTrue(result.text.hasPrefix("log line"))
        XCTAssertTrue(result.text.hasSuffix(" trailing"))
    }

    func testUnbalancedSegmentIsMarkedUnparsed() {
        let result = TolerantJSON.pretty(#"prefix {"k": "#)
        XCTAssertEqual(result.failedSegments, 1)
        XCTAssertTrue(result.text.contains("<unparsed>"))
        XCTAssertFalse(result.fullyParsed)
    }

    func testBalancedButInvalidSegmentIsMarkedUnparsed() {
        let result = TolerantJSON.pretty("x {a: 1} y [1,2]")
        XCTAssertEqual(result.parsedSegments, 1)
        XCTAssertEqual(result.failedSegments, 1)
        XCTAssertTrue(result.text.contains("// <unparsed>\n{a: 1}"))
    }

    func testMinifyCompactsValidJSON() {
        let result = TolerantJSON.minify("{\n  \"a\": 1,\n  \"b\": [1, 2]\n}")
        XCTAssertTrue(result.fullyParsed)
        XCTAssertEqual(result.text, #"{"a":1,"b":[1,2]}"#)
    }

    func testMinifyEmptyInputPassthrough() {
        XCTAssertEqual(TolerantJSON.minify("   ").parsedSegments, 0)
    }

    func testNumbersStringsAndEmptyContainers() {
        let result = TolerantJSON.pretty(#"{"i":12345678901234567890,"f":1.50,"e":1e2,"s":"a\"b\n\u0001","o":{},"a":[],"n":null,"t":true}"#)
        XCTAssertEqual(result.text, "{\n  \"i\": 12345678901234567890,\n  \"f\": 1.5,\n  \"e\": 100.0,\n  \"s\": \"a\\\"b\\n\\u0001\",\n  \"o\": {},\n  \"a\": [],\n  \"n\": null,\n  \"t\": true\n}")
    }

    func testDuplicateKeysLastValueWinsAtFirstPosition() {
        XCTAssertEqual(TolerantJSON.minify(#"{"a":1,"b":2,"a":3}"#).text, #"{"a":3,"b":2}"#)
    }

    func testSurrogatePairsAreCombined() {
        XCTAssertEqual(TolerantJSON.minify(#"["😀"]"#).text, "[\"😀\"]")
    }

    func testRejectsTrailingCommaAndLeadingZero() {
        XCTAssertEqual(TolerantJSON.minify("[1,]").parsedSegments, 0)
        XCTAssertEqual(TolerantJSON.minify("[01]").parsedSegments, 0)
    }

    func testScalarDocumentParses() {
        XCTAssertEqual(TolerantJSON.pretty("123").parsedSegments, 1)
        XCTAssertEqual(TolerantJSON.pretty(" \"x\" ").text, "\"x\"")
    }
}

final class TextCleanTests: XCTestCase {
    func testTrailingSpacesAndBlankRunsCollapsed() {
        XCTAssertEqual(TextClean.normalizeWhitespace("a  \n\n\n\nb  "), "a\n\nb")
    }

    func testIndentationIsPreserved() {
        XCTAssertEqual(TextClean.normalizeWhitespace("def f():\n    x = 1\n    return x\n"), "def f():\n    x = 1\n    return x")
    }

    func testLeadingAndTrailingBlankLinesRemoved() {
        XCTAssertEqual(TextClean.normalizeWhitespace("\n\n  hello  \n\n"), "hello")
    }

    func testCleanTextUnchanged() {
        XCTAssertEqual(TextClean.normalizeWhitespace("line1\nline2"), "line1\nline2")
    }

    func testCRLFIsSplit() {
        XCTAssertEqual(TextClean.normalizeWhitespace("a \r\n\r\n\r\nb"), "a\n\nb")
    }
}
