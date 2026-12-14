import Foundation

/// Pure conversion logic behind the calculator panel (ports `ui/calculator.py`).
enum CalculatorLogic {
    struct Outputs: Equatable {
        var binary = ""
        var octal = ""
        var decimal = ""
        var hex = ""
        var bytes = ""
        var evm = ""
        var tron = ""
        var tronHex = ""
        var asciiCodes = ""
        var asciiText = ""
        var unicodeEscapes = ""
        var unicodeText = ""
        var timestamp = ""
        var utc = ""
    }

    static let maxDecimalDigits = 4300

    /// Computes every live conversion for the given source text (empty text clears everything).
    static func convert(_ text: String) -> Outputs {
        var out = Outputs()
        guard !text.isEmpty else { return out }

        if let address = AddressConversion.convert(text) {
            out.evm = address.evm
            out.tron = address.tron
            out.tronHex = address.tronHex
        }
        applyCodec(text, to: &out)
        guard !Task.isCancelled else { return out }
        if let number = parseNumber(text) { applyNumber(number, to: &out) }

        if let seconds = parseTimestamp(text) {
            applyTime(seconds, to: &out)
        }
        if let seconds = parseDate(text) {
            applyTime(seconds, to: &out)
        }
        return out
    }

    // MARK: Numbers

    static func parseNumber(_ text: String) -> BigInteger? {
        let clean = text.trimmingPythonWhitespace().lowercased()
        if clean.hasPrefix("0x") { return BigInteger.parse(clean, radix: 16) }
        if clean.hasPrefix("0b") { return BigInteger.parse(clean, radix: 2) }
        if clean.hasPrefix("0o") { return BigInteger.parse(clean, radix: 8) }
        return BigInteger.parse(clean, radix: 10)
    }

    static func applyNumber(_ number: BigInteger, to out: inout Outputs) {
        // 10^4300 fits in 14285 bits. Larger values cannot produce any numeric fields.
        guard number.bitLength <= 14285 else { return }
        let decimal = number.toString(radix: 10)
        // Python refuses to stringify integers beyond 4300 digits; every number field stays empty then.
        guard decimal.count - (number.isNegative ? 1 : 0) <= maxDecimalDigits else { return }
        out.binary = number.toString(radix: 2)
        out.octal = number.toString(radix: 8)
        out.decimal = decimal
        out.hex = number.toString(radix: 16, uppercase: true)
        if !number.isNegative {
            out.bytes = number.magnitudeBytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        }
    }

    // MARK: Time

    private static let floatPattern = try! NSRegularExpression(
        pattern: #"^[+-]?(?:[0-9]+(?:_[0-9]+)*(?:\.(?:[0-9]+(?:_[0-9]+)*)?)?|\.[0-9]+(?:_[0-9]+)*)(?:[eE][+-]?[0-9]+(?:_[0-9]+)*)?$"#
    )

    /// Seconds since epoch for numeric input of up to 13 integer characters (13 characters means milliseconds).
    static func parseTimestamp(_ text: String) -> Double? {
        let stripped = text.trimmingPythonWhitespace()
        let range = NSRange(stripped.startIndex..., in: stripped)
        guard floatPattern.firstMatch(in: stripped, range: range) != nil,
              let value = Double(stripped.replacingOccurrences(of: "_", with: "")),
              value.isFinite, abs(value) < 9.2e18 else { return nil }
        let integerText = String(Int(value))
        guard integerText.count <= 13 else { return nil }
        return integerText.count == 13 ? value / 1000 : value
    }

    private static let datePattern = try! NSRegularExpression(
        pattern: #"^([0-9]{4})([-/])(1[0-2]|0[1-9]|[1-9])\2(3[01]|[12][0-9]|0[1-9]|[1-9]| [1-9])(?:\s+(2[0-3]|[0-1][0-9]|[0-9]):([0-5][0-9]|[0-9]):([0-5][0-9]|[0-9]))?$"#
    )

    /// UTC epoch seconds for `YYYY-MM-DD[ HH:MM:SS]` (also with `/`).
    static func parseDate(_ text: String) -> Double? {
        let stripped = text.trimmingPythonWhitespace()
        let nsRange = NSRange(stripped.startIndex..., in: stripped)
        guard let match = datePattern.firstMatch(in: stripped, range: nsRange) else { return nil }
        func group(_ index: Int) -> Int? {
            guard let range = Range(match.range(at: index), in: stripped) else { return nil }
            return Int(stripped[range].trimmingCharacters(in: .whitespaces))
        }
        guard let year = group(1), let month = group(3), let day = group(4), year >= 1 else { return nil }
        let hour = group(5) ?? 0, minute = group(6) ?? 0, second = group(7) ?? 0

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let date = calendar.date(from: components) else { return nil }
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else { return nil }
        return date.timeIntervalSince1970
    }

    static func applyTime(_ seconds: Double, to out: inout Outputs) {
        guard seconds.isFinite, abs(seconds) < 9.2e18 else { return }
        out.timestamp = String(Int(seconds))
        out.utc = formatUTC(seconds) ?? ""
    }

    /// `%Y-%m-%d %H:%M:%S` in UTC; nil outside Python's supported year range 1...9999.
    static func formatUTC(_ seconds: Double) -> String? {
        let floored = seconds.rounded(.down)
        guard floored > -62_135_596_800, floored < 253_402_300_800 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: floored))
        guard let y = c.year, let mo = c.month, let d = c.day, let h = c.hour, let mi = c.minute, let s = c.second else { return nil }
        return String(format: "%04d-%02d-%02d %02d:%02d:%02d", y, mo, d, h, mi, s)
    }

    // MARK: Codec

    static func applyCodec(_ text: String, to out: inout Outputs) {
        let sample = Array(text.unicodeScalars.prefix(128))
        if !sample.isEmpty {
            out.unicodeEscapes = sample.map { scalar in
                scalar.value <= 0xFFFF ? String(format: "\\u%04X", scalar.value) : String(format: "\\U%08X", scalar.value)
            }.joined()
        }
        if sample.allSatisfy({ $0.isASCII }) {
            out.asciiCodes = sample.map { String($0.value) }.joined(separator: " ")
        }
        if let decoded = decodeAsciiCodes(text) { out.asciiText = escapeControlCharacters(decoded) }
        if let decoded = decodeUnicodeEscapes(text) { out.unicodeText = escapeControlCharacters(decoded) }
    }

    static func escapeControlCharacters(_ value: String) -> String {
        var result = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if scalar.value < 32 || scalar.value == 127 {
                    result += String(format: "\\x%02X", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }

    private static func splitTokens(_ value: String) -> [String] {
        var tokens: [String] = []
        var current = String.UnicodeScalarView()
        for scalar in value.unicodeScalars {
            if TextClean.isPythonSpace(scalar) || scalar == "," || scalar == ";" {
                if !current.isEmpty { tokens.append(String(current)); current = String.UnicodeScalarView() }
            } else {
                current.append(scalar)
            }
        }
        if !current.isEmpty { tokens.append(String(current)) }
        return tokens
    }

    static func decodeAsciiCodes(_ value: String) -> String? {
        let clean = value.trimmingPythonWhitespace()
        guard !clean.isEmpty else { return nil }
        var result = String.UnicodeScalarView()
        for token in splitTokens(clean) {
            var radix = 10
            var body = token
            if token.hasPrefix("0x") || token.hasPrefix("0X") || token.hasPrefix("\\x") || token.hasPrefix("\\X") {
                radix = 16
                body = String(token.dropFirst(2))
            }
            guard !body.isEmpty, let number = BigInteger.parse(body, radix: radix),
                  let code = number.asInt, (0...127).contains(code),
                  let scalar = Unicode.Scalar(UInt32(code)) else { return nil }
            result.append(scalar)
        }
        return result.isEmpty ? nil : String(result)
    }

    static func decodeUnicodeEscapes(_ value: String) -> String? {
        let clean = value.trimmingPythonWhitespace()
        guard !clean.isEmpty else { return nil }

        if clean.contains("\\u") || clean.contains("\\U") {
            let scalars = Array(clean.unicodeScalars)
            var codes: [UInt32] = []
            var index = 0
            while index < scalars.count {
                if scalars[index] == "\\", index + 1 < scalars.count {
                    let marker = scalars[index + 1]
                    let width = marker == "u" ? 4 : (marker == "U" ? 8 : 0)
                    if width > 0, index + 2 + width <= scalars.count,
                       let code = hexValue(scalars[(index + 2)..<(index + 2 + width)]) {
                        codes.append(code)
                        index += 2 + width
                        continue
                    }
                }
                codes.append(scalars[index].value)
                index += 1
            }
            let decoded = makeString(codes)
            if decoded != clean { return decoded }
        }

        let tokens = splitTokens(clean)
        guard tokens.allSatisfy({ $0.lowercased().hasPrefix("u+") }) else { return nil }
        var codes: [UInt32] = []
        for token in tokens {
            guard let code = hexValue(Array(token.unicodeScalars.dropFirst(2))[...]) else { return nil }
            codes.append(code)
        }
        return codes.isEmpty ? nil : makeString(codes)
    }

    private static func hexValue(_ scalars: ArraySlice<Unicode.Scalar>) -> UInt32? {
        guard !scalars.isEmpty else { return nil }
        var value: UInt64 = 0
        for scalar in scalars {
            guard let digit = Character(scalar).hexDigitValue else { return nil }
            value = value << 4 | UInt64(digit)
            if value > 0xFFFF_FFFF { return nil }
        }
        return UInt32(value)
    }

    /// Builds a string from code points; surrogate pairs are combined, anything else invalid becomes U+FFFD.
    private static func makeString(_ codes: [UInt32]) -> String {
        var view = String.UnicodeScalarView()
        var index = 0
        while index < codes.count {
            let code = codes[index]
            if (0xD800...0xDBFF).contains(code), index + 1 < codes.count, (0xDC00...0xDFFF).contains(codes[index + 1]) {
                let combined = 0x10000 + ((code - 0xD800) << 10) + (codes[index + 1] - 0xDC00)
                view.append(Unicode.Scalar(combined) ?? "\u{FFFD}")
                index += 2
                continue
            }
            view.append(Unicode.Scalar(code) ?? "\u{FFFD}")
            index += 1
        }
        return String(view)
    }

    // MARK: Files

    static func formatFileSize(_ bytes: Int?) -> String {
        guard let bytes else { return "Unknown" }
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        if bytes < 1024 * 1024 * 1024 { return String(format: "%.1f MB", Double(bytes) / (1024 * 1024)) }
        return String(format: "%.1f GB", Double(bytes) / (1024 * 1024 * 1024))
    }

    /// Absolute/`~` paths and `file:` URLs, one per line.
    static func extractFilePaths(_ text: String) -> [String] {
        var paths: [String] = []
        for line in TextClean.splitLines(text) {
            var view = String.UnicodeScalarView()
            view.append(contentsOf: line)
            let candidate = String(view).trimmingPythonWhitespace()
            guard !candidate.isEmpty else { continue }
            if candidate.hasPrefix("file:") {
                if let url = URL(string: candidate), url.isFileURL, !url.path.isEmpty { paths.append(url.path) }
                continue
            }
            let expanded = (candidate as NSString).expandingTildeInPath
            if expanded.hasPrefix("/") { paths.append(expanded) }
        }
        return paths
    }
}

extension String {
    func trimmingPythonWhitespace() -> String {
        let scalars = unicodeScalars
        guard let first = scalars.firstIndex(where: { !TextClean.isPythonSpace($0) }),
              let last = scalars.lastIndex(where: { !TextClean.isPythonSpace($0) }) else { return "" }
        return String(scalars[first...last])
    }
}
