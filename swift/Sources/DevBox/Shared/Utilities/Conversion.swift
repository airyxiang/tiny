import Foundation
import CryptoKit

enum TextConversion {
    static func prettyJSON(_ text: String, minify: Bool = false) -> String? {
        guard let data = text.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let output = try? JSONSerialization.data(withJSONObject: object, options: minify ? [] : [.prettyPrinted, .sortedKeys]) else { return nil }
        return String(data: output, encoding: .utf8)
    }

    static func trim(_ text: String) -> String {
        text.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum ConversionTools {
    static func numeric(_ text: String) -> [(String, String)] {
        let value: UInt64?
        if text.hasPrefix("0x") { value = UInt64(text.dropFirst(2), radix: 16) }
        else if text.range(of: "^[01]+$", options: .regularExpression) != nil { value = UInt64(text, radix: 2) }
        else { value = UInt64(text) }
        guard let value else { return [] }
        return [("二进制", String(value, radix: 2)), ("八进制", String(value, radix: 8)), ("十进制", String(value)), ("十六进制", String(value, radix: 16, uppercase: true))]
    }
    static func timestamp(_ text: String) -> String? { guard let seconds = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }; return ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: seconds)) }
    static func ascii(_ text: String) -> String { text.unicodeScalars.map { String($0.value) }.joined(separator: " ") }
    static func unicodeEscaped(_ text: String) -> String { text.unicodeScalars.map { String(format: "\\u%04X", $0.value) }.joined() }
    static func decodeASCII(_ text: String) -> String? { let values = text.split { $0 == " " || $0 == "," }.compactMap { UInt32($0) }; guard !values.isEmpty, values.allSatisfy({ $0 < 128 }) else { return nil }; return String(String.UnicodeScalarView(values.compactMap(UnicodeScalar.init))) }
    static func decodeUnicodeEscapes(_ text: String) -> String? { var output = ""; var index = text.startIndex; while index < text.endIndex { if text[index] == "\\", text.index(after: index) < text.endIndex, text[text.index(after: index)] == "u" { let start = text.index(index, offsetBy: 2, limitedBy: text.endIndex) ?? text.endIndex; let end = text.index(start, offsetBy: 4, limitedBy: text.endIndex) ?? text.endIndex; guard end <= text.endIndex, let value = UInt32(text[start..<end], radix: 16), let scalar = UnicodeScalar(value) else { return nil }; output.append(Character(scalar)); index = end } else { output.append(text[index]); index = text.index(after: index) } }; return output }
    static func byteSequence(_ text: String) -> String? { let parts = text.split { $0 == " " || $0 == "," || $0 == ":" }; guard !parts.isEmpty else { return nil }; let bytes = parts.compactMap { UInt8($0, radix: 16) }; guard bytes.count == parts.count else { return nil }; return bytes.map(String.init).joined(separator: " ") }
}

enum TOTP {
    static func code(secret: String, date: Date = Date()) -> String? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        let normalized = secret.replacingOccurrences(of: "=", with: "").uppercased()
        var bits = 0; var value: UInt32 = 0; var bytes:[UInt8] = []
        for char in normalized { guard let index = alphabet.firstIndex(of: char) else { return nil }; value = (value << 5) | UInt32(alphabet.distance(from: alphabet.startIndex, to: index)); bits += 5; if bits >= 8 { bits -= 8; bytes.append(UInt8((value >> bits) & 0xff)) } }
        guard bytes.count >= 10 else { return nil }
        var counter = UInt64(date.timeIntervalSince1970 / 30).bigEndian
        let digest = HMAC<Insecure.SHA1>.authenticationCode(for: withUnsafeBytes(of: &counter) { Data($0) }, using: SymmetricKey(data: Data(bytes)))
        let raw = Array(digest); let offset = Int(raw.last! & 0x0f)
        let number = (UInt32(raw[offset]) & 0x7f) << 24 | UInt32(raw[offset+1]) << 16 | UInt32(raw[offset+2]) << 8 | UInt32(raw[offset+3])
        return String(format: "%06u", number % 1_000_000)
    }
}
