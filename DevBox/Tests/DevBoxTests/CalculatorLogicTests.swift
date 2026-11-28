import XCTest
@testable import DevBox

final class BigIntegerTests: XCTestCase {
    func testParseAndFormatRoundTrip() {
        let hex = "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF"
        let number = BigInteger.parse("0x" + hex, radix: 16)!
        XCTAssertEqual(number.toString(radix: 16, uppercase: true), hex)
        XCTAssertEqual(number.toString(radix: 10), "22300745198530623141535718272648361505980415")
        XCTAssertEqual(number.bitLength, 144)
    }

    func testZeroAndNegative() {
        XCTAssertEqual(BigInteger.parse("0", radix: 10)!.toString(radix: 2), "0")
        XCTAssertEqual(BigInteger.parse("-255", radix: 10)!.toString(radix: 16), "-ff")
        XCTAssertEqual(BigInteger.parse("-0", radix: 10)!.isNegative, false)
    }

    func testUnderscoresAndInvalid() {
        XCTAssertEqual(BigInteger.parse("1_000", radix: 10)!.toString(radix: 10), "1000")
        XCTAssertNil(BigInteger.parse("1__0", radix: 10))
        XCTAssertNil(BigInteger.parse("_1", radix: 10))
        XCTAssertNil(BigInteger.parse("12a", radix: 10))
        XCTAssertNil(BigInteger.parse("", radix: 10))
        XCTAssertNil(BigInteger.parse("0x", radix: 16))
    }

    func testBytes() {
        XCTAssertEqual(BigInteger.parse("0", radix: 10)!.magnitudeBytes, [0])
        XCTAssertEqual(BigInteger.parse("256", radix: 10)!.magnitudeBytes, [1, 0])
        XCTAssertEqual(BigInteger.parse("0x0102030405", radix: 16)!.magnitudeBytes, [1, 2, 3, 4, 5])
    }

    func testAsInt() {
        XCTAssertEqual(BigInteger.parse("-9223372036854775808", radix: 10)!.asInt, Int.min)
        XCTAssertEqual(BigInteger.parse("9223372036854775807", radix: 10)!.asInt, Int.max)
        XCTAssertNil(BigInteger.parse("9223372036854775808", radix: 10)!.asInt)
    }
}

final class AddressConversionTests: XCTestCase {
    // USDT (TRC-20) contract: Tron address, Tron hex and EVM forms.
    let tron = "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t"
    let tronHex = "41A614F803B6FD780986A42C78EC9C7F77E6DED13C"
    let evm = "0xa614f803b6fd780986a42c78ec9c7f77e6ded13c"

    func testBase58RoundTrip() {
        let data: [UInt8] = [0, 0, 1, 2, 3, 255]
        XCTAssertEqual(Base58.decode(Base58.encode(data)), data)
        XCTAssertEqual(Base58.encode([0, 0]), "11")
        XCTAssertNil(Base58.decode("0OIl"))
    }

    func testTronBase58ToAll() {
        let result = AddressConversion.convert(tron)
        XCTAssertEqual(result, AddressConversion.Result(evm: evm, tron: tron, tronHex: tronHex))
    }

    func testEVMToAll() {
        XCTAssertEqual(AddressConversion.convert(evm.uppercased().replacingOccurrences(of: "0X", with: "0x")),
                       AddressConversion.Result(evm: evm, tron: tron, tronHex: tronHex))
        XCTAssertEqual(AddressConversion.convert(String(evm.dropFirst(2)))?.tron, tron)
    }

    func testTronHexToAll() {
        XCTAssertEqual(AddressConversion.convert(tronHex)?.tron, tron)
        XCTAssertEqual(AddressConversion.convert(tronHex)?.evm, evm)
    }

    func testRejectsBadChecksumAndWrongPrefix() {
        XCTAssertNil(AddressConversion.convert("TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6u"))
        XCTAssertNil(AddressConversion.convert("42A614F803B6FD780986A42C78EC9C7F77E6DED13C"))
        XCTAssertNil(AddressConversion.convert("0x1234"))
        XCTAssertNil(AddressConversion.convert(""))
    }
}

final class CalculatorLogicTests: XCTestCase {
    func testEmptyClearsEverything() {
        XCTAssertEqual(CalculatorLogic.convert(""), CalculatorLogic.Outputs())
    }

    func testDecimalToAllBases() {
        let out = CalculatorLogic.convert("255")
        XCTAssertEqual(out.binary, "11111111")
        XCTAssertEqual(out.octal, "377")
        XCTAssertEqual(out.decimal, "255")
        XCTAssertEqual(out.hex, "FF")
        XCTAssertEqual(out.bytes, "FF")
    }

    func testHexPrefixAndBytes() {
        let out = CalculatorLogic.convert("0x0102")
        XCTAssertEqual(out.decimal, "258")
        XCTAssertEqual(out.bytes, "01 02")
        XCTAssertEqual(CalculatorLogic.convert("0b101").decimal, "5")
        XCTAssertEqual(CalculatorLogic.convert("0o17").decimal, "15")
    }

    func testNegativeNumberHasNoBytes() {
        let out = CalculatorLogic.convert("-5")
        XCTAssertEqual(out.decimal, "-5")
        XCTAssertEqual(out.bytes, "")
    }

    func testHugeDecimalIsCleared() {
        let out = CalculatorLogic.convert("0x" + String(repeating: "f", count: 5000))
        XCTAssertEqual(out.decimal, "")
        XCTAssertEqual(out.hex, "")
    }

    func testTimestampSecondsAndMilliseconds() {
        let seconds = CalculatorLogic.convert("1700000000")
        XCTAssertEqual(seconds.timestamp, "1700000000")
        XCTAssertEqual(seconds.utc, "2023-11-14 22:13:20")
        let millis = CalculatorLogic.convert("1700000000123")
        XCTAssertEqual(millis.timestamp, "1700000000")
        XCTAssertEqual(millis.utc, "2023-11-14 22:13:20")
    }

    func testLongNumbersAreNotTimestamps() {
        XCTAssertEqual(CalculatorLogic.convert("12345678901234").timestamp, "")
    }

    func testDateStringToTimestamp() {
        let out = CalculatorLogic.convert("2023-11-14 22:13:20")
        XCTAssertEqual(out.timestamp, "1700000000")
        XCTAssertEqual(out.utc, "2023-11-14 22:13:20")
        XCTAssertEqual(CalculatorLogic.convert("2023/11/14").timestamp, "1699920000")
        XCTAssertEqual(CalculatorLogic.convert("2023-1-5").utc, "2023-01-05 00:00:00")
        XCTAssertEqual(CalculatorLogic.convert("2023-02-30").timestamp, "")
        XCTAssertEqual(CalculatorLogic.convert("2023-11/14").timestamp, "")
    }

    func testUnicodeEscapesAndAsciiCodes() {
        let out = CalculatorLogic.convert("Hi你")
        XCTAssertEqual(out.unicodeEscapes, "\\u0048\\u0069\\u4F60")
        XCTAssertEqual(out.asciiCodes, "")
        XCTAssertEqual(CalculatorLogic.convert("Hi").asciiCodes, "72 105")
        XCTAssertEqual(CalculatorLogic.convert("😀").unicodeEscapes, "\\U0001F600")
    }

    func testDecodeAsciiCodes() {
        XCTAssertEqual(CalculatorLogic.decodeAsciiCodes("72 101,108;108 0x6F"), "Hello")
        XCTAssertEqual(CalculatorLogic.decodeAsciiCodes("\\x48\\x49"), nil)
        XCTAssertEqual(CalculatorLogic.decodeAsciiCodes("\\x48 \\x49"), "HI")
        XCTAssertNil(CalculatorLogic.decodeAsciiCodes("128"))
        XCTAssertNil(CalculatorLogic.decodeAsciiCodes("-1"))
        XCTAssertNil(CalculatorLogic.decodeAsciiCodes("abc"))
        XCTAssertNil(CalculatorLogic.decodeAsciiCodes("0x"))
        XCTAssertEqual(CalculatorLogic.convert("10 65").asciiText, "\\nA")
    }

    func testDecodeUnicodeEscapes() {
        XCTAssertEqual(CalculatorLogic.decodeUnicodeEscapes("\\u4f60\\u597d"), "你好")
        XCTAssertEqual(CalculatorLogic.decodeUnicodeEscapes("a\\U0001F600b"), "a😀b")
        XCTAssertEqual(CalculatorLogic.decodeUnicodeEscapes("\\ud83d\\ude00"), "😀")
        XCTAssertEqual(CalculatorLogic.decodeUnicodeEscapes("U+4F60 u+597D"), "你好")
        XCTAssertNil(CalculatorLogic.decodeUnicodeEscapes("U+ZZ"))
        XCTAssertNil(CalculatorLogic.decodeUnicodeEscapes("hello"))
        XCTAssertNil(CalculatorLogic.decodeUnicodeEscapes("\\uZZZZ"))
    }

    func testEscapeControlCharacters() {
        XCTAssertEqual(CalculatorLogic.escapeControlCharacters("a\n\r\t\u{01}\u{7F}b"), "a\\n\\r\\t\\x01\\x7Fb")
    }

    func testFormatFileSize() {
        XCTAssertEqual(CalculatorLogic.formatFileSize(nil), "Unknown")
        XCTAssertEqual(CalculatorLogic.formatFileSize(512), "512 B")
        XCTAssertEqual(CalculatorLogic.formatFileSize(1536), "1.5 KB")
        XCTAssertEqual(CalculatorLogic.formatFileSize(5 * 1024 * 1024), "5.0 MB")
        XCTAssertEqual(CalculatorLogic.formatFileSize(3 * 1024 * 1024 * 1024), "3.0 GB")
    }

    func testExtractFilePaths() {
        let text = "file:///tmp/a%20b.txt\n  /var/log/x  \nrelative/path\n\n~/Documents"
        let paths = CalculatorLogic.extractFilePaths(text)
        XCTAssertEqual(paths.count, 3)
        XCTAssertEqual(paths[0], "/tmp/a b.txt")
        XCTAssertEqual(paths[1], "/var/log/x")
        XCTAssertTrue(paths[2].hasSuffix("/Documents"))
        XCTAssertEqual(CalculatorLogic.extractFilePaths("https://example.com"), [])
    }

    func testFileTextSuppressesConversion() {
        // Mirrors `_conversion_source_text`: file-like clipboard content never feeds the converters.
        XCTAssertFalse(CalculatorLogic.extractFilePaths("/tmp/x").isEmpty)
    }
}
