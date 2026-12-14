import Foundation

/// Minimal arbitrary-precision integer, enough to mirror Python `int()` / `bin()` / `hex()` in the calculator.
struct BigInteger: Equatable {
    private(set) var limbs: [UInt32]
    private(set) var isNegative: Bool

    init(limbs: [UInt32] = [], isNegative: Bool = false) {
        var trimmed = limbs
        while trimmed.last == 0 { trimmed.removeLast() }
        self.limbs = trimmed
        self.isNegative = trimmed.isEmpty ? false : isNegative
    }

    init(_ value: Int) {
        var magnitude = value.magnitude
        var parts: [UInt32] = []
        while magnitude > 0 { parts.append(UInt32(truncatingIfNeeded: magnitude)); magnitude >>= 32 }
        self.init(limbs: parts, isNegative: value < 0)
    }

    var isZero: Bool { limbs.isEmpty }

    var bitLength: Int {
        guard let top = limbs.last else { return 0 }
        return (limbs.count - 1) * 32 + (32 - top.leadingZeroBitCount)
    }

    var asInt: Int? {
        guard limbs.count <= 2 else { return nil }
        var magnitude: UInt64 = 0
        for (index, limb) in limbs.enumerated() { magnitude |= UInt64(limb) << (32 * UInt64(index)) }
        if isNegative { return magnitude <= UInt64(Int.max) + 1 ? Int(truncatingIfNeeded: 0 &- magnitude) : nil }
        return magnitude <= UInt64(Int.max) ? Int(magnitude) : nil
    }

    /// Big-endian magnitude bytes; at least one byte (Python `max(1, (bit_length + 7) // 8)`).
    var magnitudeBytes: [UInt8] {
        let count = max(1, (bitLength + 7) / 8)
        var bytes = [UInt8](repeating: 0, count: count)
        for index in 0..<count {
            let limb = index / 4 < limbs.count ? limbs[index / 4] : 0
            bytes[count - 1 - index] = UInt8(truncatingIfNeeded: limb >> UInt32(8 * (index % 4)))
        }
        return bytes
    }

    // MARK: Parsing (Python `int(text, base)` semantics, ASCII digits only)

    /// Accepts surrounding whitespace, a sign, an optional `0b`/`0o`/`0x` prefix matching `radix`
    /// and single underscores between digits.
    static func parse(_ text: String, radix: Int, maxDigits: Int = 100_000) -> BigInteger? {
        precondition((2...36).contains(radix))
        var scalars = text.unicodeScalars[...]
        while let first = scalars.first, TextClean.isPythonSpace(first) { scalars.removeFirst() }
        while let last = scalars.last, TextClean.isPythonSpace(last) { scalars.removeLast() }
        var negative = false
        if let first = scalars.first, first == "+" || first == "-" {
            negative = first == "-"
            scalars.removeFirst()
        }
        if scalars.first == "0", let second = scalars.dropFirst().first {
            let marker = Character(second).lowercased()
            if (radix == 16 && marker == "x") || (radix == 8 && marker == "o") || (radix == 2 && marker == "b") {
                scalars.removeFirst(2)
                if scalars.first == "_" { scalars.removeFirst() }
            }
        }
        guard !scalars.isEmpty, scalars.first != "_", scalars.last != "_" else { return nil }

        var digits: [UInt32] = []
        var previousUnderscore = false
        for scalar in scalars {
            if scalar == "_" {
                if previousUnderscore { return nil }
                previousUnderscore = true
                continue
            }
            previousUnderscore = false
            guard let digit = digitValue(scalar), digit < radix else { return nil }
            digits.append(UInt32(digit))
        }
        guard digits.count <= (radix == 10 ? 4300 : maxDigits) else { return nil }

        var limbs: [UInt32] = []
        if radix == 2 || radix == 8 || radix == 16 {
            let bits = radix.trailingZeroBitCount
            var buffer: UInt64 = 0
            var used = 0
            for digit in digits.reversed() {
                buffer |= UInt64(digit) << used
                used += bits
                if used >= 32 {
                    limbs.append(UInt32(truncatingIfNeeded: buffer))
                    buffer >>= 32
                    used -= 32
                }
            }
            if buffer != 0 { limbs.append(UInt32(buffer)) }
            return BigInteger(limbs: limbs, isNegative: negative)
        }
        for digit in digits {
            var carry = UInt64(digit)
            for index in 0..<limbs.count {
                let value = UInt64(limbs[index]) * UInt64(radix) + carry
                limbs[index] = UInt32(truncatingIfNeeded: value)
                carry = value >> 32
            }
            if carry > 0 { limbs.append(UInt32(carry)) }
        }
        return BigInteger(limbs: limbs, isNegative: negative)
    }

    private static func digitValue(_ scalar: Unicode.Scalar) -> Int? {
        switch scalar.value {
        case 48...57: return Int(scalar.value) - 48
        case 97...122: return Int(scalar.value) - 97 + 10
        case 65...90: return Int(scalar.value) - 65 + 10
        default: return nil
        }
    }

    // MARK: Formatting

    func toString(radix: Int, uppercase: Bool = false) -> String {
        precondition((2...36).contains(radix))
        if isZero { return "0" }
        var chunkDigits = 1
        var chunkBase = UInt64(radix)
        while chunkBase * UInt64(radix) <= UInt64(UInt32.max) { chunkBase *= UInt64(radix); chunkDigits += 1 }

        var working = limbs
        var chunks: [UInt32] = []
        while !working.isEmpty {
            var remainder: UInt64 = 0
            for index in stride(from: working.count - 1, through: 0, by: -1) {
                let value = (remainder << 32) | UInt64(working[index])
                working[index] = UInt32(value / chunkBase)
                remainder = value % chunkBase
            }
            while working.last == 0 { working.removeLast() }
            chunks.append(UInt32(remainder))
        }

        let alphabet = Array(uppercase ? "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ" : "0123456789abcdefghijklmnopqrstuvwxyz")
        var result = isNegative ? "-" : ""
        for (position, chunk) in chunks.reversed().enumerated() {
            var piece: [Character] = []
            var value = chunk
            for _ in 0..<chunkDigits {
                piece.append(alphabet[Int(value % UInt32(radix))])
                value /= UInt32(radix)
            }
            var text = String(piece.reversed())
            if position == 0 { text = String(text.drop(while: { $0 == "0" })) }
            result += text
        }
        return result
    }
}
