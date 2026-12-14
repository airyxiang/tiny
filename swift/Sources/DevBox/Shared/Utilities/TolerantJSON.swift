import Foundation

/// Port of `core/json_pretty.py`: strict parse first, otherwise reformat balanced `{}`/`[]`
/// segments embedded in free text and leave the rest verbatim. Key order is preserved.
enum TolerantJSON {
    struct Result: Equatable {
        var text: String
        var parsedSegments: Int
        var failedSegments: Int
        var fullyParsed: Bool { failedSegments == 0 && parsedSegments > 0 }
    }

    static func pretty(_ text: String, indent: Int = 2) -> Result {
        transform(text) { JSONWriter.write($0, indent: indent) }
    }

    static func minify(_ text: String) -> Result {
        transform(text) { JSONWriter.write($0, indent: nil) }
    }

    // MARK: Segment handling

    private static func transform(_ text: String, dump: (JSONValue) -> String) -> Result {
        if text.unicodeScalars.allSatisfy({ TextClean.isPythonSpace($0) }) {
            return Result(text: text, parsedSegments: 0, failedSegments: 0)
        }
        let scalars = Array(text.unicodeScalars)
        if let value = JSONParser.parseDocument(scalars) {
            return Result(text: dump(value), parsedSegments: 1, failedSegments: 0)
        }

        var parts: [String] = []
        var parsed = 0
        var failed = 0
        var pos = 0
        while pos < scalars.count {
            guard let open = nextOpen(scalars, from: pos) else {
                let tail = Array(scalars[pos...])
                if !tail.allSatisfy({ TextClean.isPythonSpace($0) }) { parts.append(string(tail)) }
                break
            }
            if open > pos {
                var prefix = Array(scalars[pos..<open])
                if !prefix.allSatisfy({ TextClean.isPythonSpace($0) }) {
                    while prefix.last == "\n" { prefix.removeLast() }
                    parts.append(string(prefix))
                }
            }
            guard let end = scanBalanced(scalars, start: open) else {
                let remainder = Array(scalars[open...])
                if !remainder.allSatisfy({ TextClean.isPythonSpace($0) }) {
                    parts.append("// <unparsed>")
                    parts.append(string(remainder))
                    failed += 1
                }
                break
            }
            let segment = Array(scalars[open..<end])
            if let value = JSONParser.parseDocument(segment) {
                parts.append(dump(value))
                parsed += 1
            } else {
                parts.append("// <unparsed>")
                parts.append(string(segment))
                failed += 1
            }
            pos = end
        }
        let joined = parts.filter { !$0.isEmpty }.joined(separator: "\n")
        return Result(text: joined.isEmpty ? text : joined, parsedSegments: parsed, failedSegments: failed)
    }

    private static func nextOpen(_ scalars: [Unicode.Scalar], from start: Int) -> Int? {
        var index = start
        while index < scalars.count {
            if scalars[index] == "{" || scalars[index] == "[" { return index }
            index += 1
        }
        return nil
    }

    private static func scanBalanced(_ scalars: [Unicode.Scalar], start: Int) -> Int? {
        guard start < scalars.count else { return nil }
        let open = scalars[start]
        let close: Unicode.Scalar
        if open == "{" { close = "}" } else if open == "[" { close = "]" } else { return nil }
        var depth = 0
        var inString = false
        var escape = false
        var index = start
        while index < scalars.count {
            let ch = scalars[index]
            if inString {
                if escape { escape = false }
                else if ch == "\\" { escape = true }
                else if ch == "\"" { inString = false }
            } else {
                if ch == "\"" { inString = true }
                else if ch == "{" || ch == "[" { depth += 1 }
                else if ch == "}" || ch == "]" {
                    depth -= 1
                    if depth == 0 { return ch == close ? index + 1 : nil }
                }
            }
            index += 1
        }
        return nil
    }

    private static func string(_ scalars: [Unicode.Scalar]) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }
}

// MARK: - Order-preserving JSON model

indirect enum JSONValue {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JSONValue])
    case object([(key: String, value: JSONValue)])
}

enum JSONParser {
    private static let maxDepth = 512

    /// Mirrors Python `json.loads`: whole input must be exactly one value (NaN/Infinity accepted).
    static func parseDocument(_ scalars: [Unicode.Scalar]) -> JSONValue? {
        var parser = Impl(scalars: scalars)
        parser.skipWhitespace()
        guard let value = parser.parseValue(depth: 0) else { return nil }
        parser.skipWhitespace()
        return parser.pos == scalars.count ? value : nil
    }

    private struct Impl {
        let scalars: [Unicode.Scalar]
        var pos = 0

        init(scalars: [Unicode.Scalar]) { self.scalars = scalars }

        var current: Unicode.Scalar? { pos < scalars.count ? scalars[pos] : nil }

        mutating func skipWhitespace() {
            while let c = current, c == " " || c == "\t" || c == "\n" || c == "\r" { pos += 1 }
        }

        mutating func consume(_ literal: String) -> Bool {
            let chars = Array(literal.unicodeScalars)
            guard pos + chars.count <= scalars.count, Array(scalars[pos..<pos + chars.count]) == chars else { return false }
            pos += chars.count
            return true
        }

        mutating func parseValue(depth: Int) -> JSONValue? {
            guard depth <= JSONParser.maxDepth, let c = current else { return nil }
            switch c {
            case "{": return parseObject(depth: depth)
            case "[": return parseArray(depth: depth)
            case "\"": return parseString().map(JSONValue.string)
            case "t": return consume("true") ? .bool(true) : nil
            case "f": return consume("false") ? .bool(false) : nil
            case "n": return consume("null") ? .null : nil
            case "N": return consume("NaN") ? .number("NaN") : nil
            case "I": return consume("Infinity") ? .number("Infinity") : nil
            case "-":
                if consume("-Infinity") { return .number("-Infinity") }
                return parseNumber()
            case "0"..."9": return parseNumber()
            default: return nil
            }
        }

        mutating func parseNumber() -> JSONValue? {
            let start = pos
            if current == "-" { pos += 1 }
            guard let first = current, ("0"..."9").contains(first) else { return nil }
            if first == "0" { pos += 1 } else { while let c = current, ("0"..."9").contains(c) { pos += 1 } }
            var isFloat = false
            if current == ".", pos + 1 < scalars.count, ("0"..."9").contains(scalars[pos + 1]) {
                isFloat = true
                pos += 1
                while let c = current, ("0"..."9").contains(c) { pos += 1 }
            }
            if current == "e" || current == "E" {
                var look = pos + 1
                if look < scalars.count, scalars[look] == "+" || scalars[look] == "-" { look += 1 }
                if look < scalars.count, ("0"..."9").contains(scalars[look]) {
                    isFloat = true
                    pos = look
                    while let c = current, ("0"..."9").contains(c) { pos += 1 }
                }
            }
            var raw = String(String.UnicodeScalarView(scalars[start..<pos]))
            if isFloat {
                guard let d = Double(raw) else { return nil }
                raw = d.isInfinite ? (d < 0 ? "-Infinity" : "Infinity") : "\(d)"
            } else if raw == "-0" {
                raw = "0"
            }
            return .number(raw)
        }

        mutating func parseString() -> String? {
            guard current == "\"" else { return nil }
            pos += 1
            var out = String.UnicodeScalarView()
            while pos < scalars.count {
                let c = scalars[pos]
                pos += 1
                if c == "\"" { return String(out) }
                if c.value < 0x20 { return nil }
                guard c == "\\" else { out.append(c); continue }
                guard pos < scalars.count else { return nil }
                let e = scalars[pos]
                pos += 1
                switch e {
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "/": out.append("/")
                case "b": out.append("\u{08}")
                case "f": out.append("\u{0C}")
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "u":
                    guard var code = hex4() else { return nil }
                    if (0xD800...0xDBFF).contains(code), pos + 1 < scalars.count, scalars[pos] == "\\", scalars[pos + 1] == "u" {
                        let save = pos
                        pos += 2
                        if let low = hex4(), (0xDC00...0xDFFF).contains(low) {
                            code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                        } else {
                            pos = save
                        }
                    }
                    out.append(Unicode.Scalar(code) ?? "\u{FFFD}")
                default: return nil
                }
            }
            return nil
        }

        mutating func hex4() -> UInt32? {
            guard pos + 4 <= scalars.count else { return nil }
            var value: UInt32 = 0
            for i in 0..<4 {
                guard let digit = hexValue(scalars[pos + i]) else { return nil }
                value = value << 4 | digit
            }
            pos += 4
            return value
        }

        func hexValue(_ c: Unicode.Scalar) -> UInt32? {
            switch c {
            case "0"..."9": return c.value - 48
            case "a"..."f": return c.value - 97 + 10
            case "A"..."F": return c.value - 65 + 10
            default: return nil
            }
        }

        mutating func parseArray(depth: Int) -> JSONValue? {
            pos += 1
            var items: [JSONValue] = []
            skipWhitespace()
            if current == "]" { pos += 1; return .array(items) }
            while true {
                skipWhitespace()
                guard let value = parseValue(depth: depth + 1) else { return nil }
                items.append(value)
                skipWhitespace()
                if current == "," { pos += 1; continue }
                if current == "]" { pos += 1; return .array(items) }
                return nil
            }
        }

        mutating func parseObject(depth: Int) -> JSONValue? {
            pos += 1
            var pairs: [(key: String, value: JSONValue)] = []
            var indexByKey: [String: Int] = [:]
            skipWhitespace()
            if current == "}" { pos += 1; return .object(pairs) }
            while true {
                skipWhitespace()
                guard let key = parseString() else { return nil }
                skipWhitespace()
                guard current == ":" else { return nil }
                pos += 1
                skipWhitespace()
                guard let value = parseValue(depth: depth + 1) else { return nil }
                if let existing = indexByKey[key] { pairs[existing].value = value }
                else { indexByKey[key] = pairs.count; pairs.append((key, value)) }
                skipWhitespace()
                if current == "," { pos += 1; continue }
                if current == "}" { pos += 1; return .object(pairs) }
                return nil
            }
        }
    }
}

enum JSONWriter {
    /// `indent == nil` produces Python's `separators=(",", ":")` output; otherwise `indent=N`.
    static func write(_ value: JSONValue, indent: Int?) -> String {
        var out = ""
        emit(value, indent: indent, level: 0, into: &out)
        return out
    }

    private static func emit(_ value: JSONValue, indent: Int?, level: Int, into out: inout String) {
        switch value {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let n): out += n
        case .string(let s): out += quote(s)
        case .array(let items):
            if items.isEmpty { out += "[]"; return }
            out += "["
            for (i, item) in items.enumerated() {
                if i > 0 { out += "," }
                newline(indent, level + 1, &out)
                emit(item, indent: indent, level: level + 1, into: &out)
            }
            newline(indent, level, &out)
            out += "]"
        case .object(let pairs):
            if pairs.isEmpty { out += "{}"; return }
            out += "{"
            for (i, pair) in pairs.enumerated() {
                if i > 0 { out += "," }
                newline(indent, level + 1, &out)
                out += quote(pair.key)
                out += indent == nil ? ":" : ": "
                emit(pair.value, indent: indent, level: level + 1, into: &out)
            }
            newline(indent, level, &out)
            out += "}"
        }
    }

    private static func newline(_ indent: Int?, _ level: Int, _ out: inout String) {
        guard let indent else { return }
        out += "\n" + String(repeating: " ", count: indent * level)
    }

    private static func quote(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 { out += String(format: "\\u%04x", scalar.value) }
                else { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }
}
