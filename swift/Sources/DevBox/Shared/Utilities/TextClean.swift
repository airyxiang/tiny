import Foundation

enum TextClean {
    /// Port of `core/text_clean.py::normalize_whitespace`: trims trailing whitespace per line,
    /// collapses blank-line runs and strips leading/trailing blank lines.
    static func normalizeWhitespace(_ text: String) -> String {
        var out: [[Unicode.Scalar]] = []
        var previousBlank = false
        for line in splitLines(text) {
            let stripped = rstrip(line)
            if stripped.isEmpty {
                if previousBlank { continue }
                previousBlank = true
            } else {
                previousBlank = false
            }
            out.append(stripped)
        }
        var joined: [Unicode.Scalar] = []
        for (index, line) in out.enumerated() {
            if index > 0 { joined.append("\n") }
            joined.append(contentsOf: line)
        }
        return scalarsToString(strip(joined))
    }

    /// Python `str.isspace` equivalent.
    static func isPythonSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace || (0x1C...0x1F).contains(scalar.value)
    }

    /// Python `str.splitlines()` (no line terminators kept).
    static func splitLines(_ text: String) -> [[Unicode.Scalar]] {
        let breaks: Set<UInt32> = [0x0A, 0x0B, 0x0C, 0x0D, 0x1C, 0x1D, 0x1E, 0x85, 0x2028, 0x2029]
        var lines: [[Unicode.Scalar]] = []
        var current: [Unicode.Scalar] = []
        var pending = false
        let scalars = Array(text.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if breaks.contains(scalar.value) {
                lines.append(current)
                current = []
                pending = false
                if scalar.value == 0x0D, index + 1 < scalars.count, scalars[index + 1].value == 0x0A { index += 1 }
            } else {
                current.append(scalar)
                pending = true
            }
            index += 1
        }
        if pending { lines.append(current) }
        return lines
    }

    private static func rstrip(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var end = scalars.count
        while end > 0, isPythonSpace(scalars[end - 1]) { end -= 1 }
        return Array(scalars[0..<end])
    }

    private static func strip(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var start = 0
        var end = scalars.count
        while start < end, isPythonSpace(scalars[start]) { start += 1 }
        while end > start, isPythonSpace(scalars[end - 1]) { end -= 1 }
        return Array(scalars[start..<end])
    }

    private static func scalarsToString(_ scalars: [Unicode.Scalar]) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }
}
