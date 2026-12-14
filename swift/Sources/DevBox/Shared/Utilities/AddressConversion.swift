import CryptoKit
import Foundation

enum Base58 {
    static let alphabet = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz")
    private static let index: [Character: Int] = Dictionary(uniqueKeysWithValues: alphabet.enumerated().map { ($1, $0) })

    static func encode(_ data: [UInt8]) -> String {
        guard !data.isEmpty else { return "" }
        var digits: [Int] = []
        for byte in data {
            var carry = Int(byte)
            for position in 0..<digits.count {
                carry += digits[position] << 8
                digits[position] = carry % 58
                carry /= 58
            }
            while carry > 0 { digits.append(carry % 58); carry /= 58 }
        }
        let leadingZeros = data.prefix(while: { $0 == 0 }).count
        return String(repeating: "1", count: leadingZeros) + String(digits.reversed().map { alphabet[$0] })
    }

    static func decode(_ text: String) -> [UInt8]? {
        guard !text.isEmpty else { return [] }
        var bytes: [UInt8] = []
        for character in text {
            guard var carry = index[character] else { return nil }
            for position in 0..<bytes.count {
                carry += Int(bytes[position]) * 58
                bytes[position] = UInt8(carry & 0xff)
                carry >>= 8
            }
            while carry > 0 { bytes.append(UInt8(carry & 0xff)); carry >>= 8 }
        }
        let leadingOnes = text.prefix(while: { $0 == "1" }).count
        return [UInt8](repeating: 0, count: leadingOnes) + bytes.reversed()
    }

    static func checksum(_ payload: [UInt8]) -> [UInt8] {
        Array(SHA256.hash(data: Data(SHA256.hash(data: Data(payload)))).prefix(4))
    }

    static func encodeCheck(_ payload: [UInt8]) -> String { encode(payload + checksum(payload)) }

    static func decodeCheck(_ text: String) -> [UInt8]? {
        guard let decoded = decode(text), decoded.count >= 5 else { return nil }
        let payload = Array(decoded.dropLast(4))
        return Array(decoded.suffix(4)) == checksum(payload) ? payload : nil
    }
}

/// EVM <-> Tron address conversion (ports `ui/calculator.py` helpers).
enum AddressConversion {
    struct Result: Equatable {
        var evm: String
        var tron: String
        var tronHex: String
    }

    static func parseEVM(_ value: String) -> [UInt8]? { parseHex(value, expectedLength: 40) }

    static func parseTronHex(_ value: String) -> [UInt8]? {
        guard let payload = parseHex(value, expectedLength: 42), payload[0] == 0x41 else { return nil }
        return payload
    }

    static func parseTronBase58(_ value: String) -> [UInt8]? {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.utf8.count == 34, let payload = Base58.decodeCheck(clean),
              payload.count == 21, payload[0] == 0x41 else { return nil }
        return payload
    }

    /// Returns all three representations when `text` is any one of them.
    static func convert(_ text: String) -> Result? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if let tron = parseTronBase58(value) ?? parseTronHex(value) { return result(tronPayload: tron) }
        guard let evm = parseEVM(value) else { return nil }
        return result(tronPayload: [0x41] + evm)
    }

    private static func result(tronPayload: [UInt8]) -> Result {
        Result(evm: "0x" + hex(Array(tronPayload.dropFirst())), tron: Base58.encodeCheck(tronPayload), tronHex: hex(tronPayload).uppercased())
    }

    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    private static func parseHex(_ value: String, expectedLength: Int) -> [UInt8]? {
        var clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("0x") || clean.hasPrefix("0X") { clean.removeFirst(2) }
        guard clean.utf8.count == expectedLength, clean.utf8.allSatisfy({ $0.isHexDigit }) else { return nil }
        var bytes: [UInt8] = []
        var iterator = clean.utf8.makeIterator()
        while let high = iterator.next(), let low = iterator.next() {
            bytes.append(UInt8(hexValue(high) << 4 | hexValue(low)))
        }
        return bytes
    }

    private static func hexValue(_ byte: UInt8) -> Int {
        switch byte {
        case 48...57: return Int(byte) - 48
        case 97...102: return Int(byte) - 87
        default: return Int(byte) - 55
        }
    }
}

private extension UInt8 {
    var isHexDigit: Bool { (48...57).contains(self) || (65...70).contains(self) || (97...102).contains(self) }
}
