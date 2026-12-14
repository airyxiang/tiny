import Foundation

enum DiffKind: Equatable {
    case equal, replace, delete, insert, pad
}

struct DiffRow: Equatable {
    var leftText: String
    var rightText: String
    var leftKind: DiffKind
    var rightKind: DiffKind
}

struct DiffOpcode: Equatable {
    enum Tag { case equal, replace, delete, insert }
    var tag: Tag
    var i1: Int, i2: Int, j1: Int, j2: Int
}

/// LCS based diff mirroring the opcode model of Python's `difflib.SequenceMatcher`.
enum DiffEngine {
    /// Above this many DP cells the middle section is reported as a single replace instead of an exact diff.
    static let maxCells = 16_000_000

    static func lines(_ text: String) -> [String] {
        var parts = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if parts.last == "" { parts.removeLast() }
        return parts.isEmpty ? [""] : parts
    }

    static func opcodes<T: Equatable>(_ a: [T], _ b: [T]) -> [DiffOpcode] {
        var start = 0
        while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
        var endA = a.count, endB = b.count
        while endA > start, endB > start, a[endA - 1] == b[endB - 1] { endA -= 1; endB -= 1 }

        var result: [DiffOpcode] = []
        if start > 0 { result.append(DiffOpcode(tag: .equal, i1: 0, i2: start, j1: 0, j2: start)) }
        result += middleOpcodes(a, b, aRange: start..<endA, bRange: start..<endB)
        if endA < a.count { result.append(DiffOpcode(tag: .equal, i1: endA, i2: a.count, j1: endB, j2: b.count)) }
        return result
    }

    private static func middleOpcodes<T: Equatable>(_ a: [T], _ b: [T], aRange: Range<Int>, bRange: Range<Int>) -> [DiffOpcode] {
        let n = aRange.count, m = bRange.count
        if n == 0 && m == 0 { return [] }
        if n == 0 { return [DiffOpcode(tag: .insert, i1: aRange.lowerBound, i2: aRange.lowerBound, j1: bRange.lowerBound, j2: bRange.upperBound)] }
        if m == 0 { return [DiffOpcode(tag: .delete, i1: aRange.lowerBound, i2: aRange.upperBound, j1: bRange.lowerBound, j2: bRange.lowerBound)] }
        if (n + 1) * (m + 1) > maxCells {
            return [DiffOpcode(tag: .replace, i1: aRange.lowerBound, i2: aRange.upperBound, j1: bRange.lowerBound, j2: bRange.upperBound)]
        }

        let width = m + 1
        var table = [UInt32](repeating: 0, count: (n + 1) * width)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                table[i * width + j] = a[aRange.lowerBound + i] == b[bRange.lowerBound + j]
                    ? table[(i + 1) * width + j + 1] + 1
                    : max(table[(i + 1) * width + j], table[i * width + j + 1])
            }
        }

        var codes: [DiffOpcode] = []
        var i = 0, j = 0
        var pendingI = aRange.lowerBound, pendingJ = bRange.lowerBound
        var inChange = false

        func closeChange(atI ci: Int, atJ cj: Int) {
            guard inChange else { return }
            let tag: DiffOpcode.Tag = (ci > pendingI && cj > pendingJ) ? .replace : (ci > pendingI ? .delete : .insert)
            codes.append(DiffOpcode(tag: tag, i1: pendingI, i2: ci, j1: pendingJ, j2: cj))
            inChange = false
        }
        func openChange(atI ci: Int, atJ cj: Int) {
            if !inChange { pendingI = ci; pendingJ = cj; inChange = true }
        }
        var equalStart: (Int, Int)?
        func closeEqual(atI ci: Int, atJ cj: Int) {
            guard let s = equalStart else { return }
            codes.append(DiffOpcode(tag: .equal, i1: s.0, i2: ci, j1: s.1, j2: cj))
            equalStart = nil
        }

        while i < n || j < m {
            let ai = aRange.lowerBound + i, bj = bRange.lowerBound + j
            if i < n, j < m, a[ai] == b[bj] {
                closeChange(atI: ai, atJ: bj)
                if equalStart == nil { equalStart = (ai, bj) }
                i += 1; j += 1
            } else {
                closeEqual(atI: ai, atJ: bj)
                openChange(atI: ai, atJ: bj)
                if j >= m || (i < n && table[(i + 1) * width + j] >= table[i * width + j + 1]) { i += 1 } else { j += 1 }
            }
        }
        closeChange(atI: aRange.upperBound, atJ: bRange.upperBound)
        closeEqual(atI: aRange.upperBound, atJ: bRange.upperBound)
        return codes
    }

    static func rows(left: [String], right: [String]) -> [DiffRow] {
        var rows: [DiffRow] = []
        for op in opcodes(left, right) {
            let m = op.i2 - op.i1, n = op.j2 - op.j1
            switch op.tag {
            case .equal:
                for off in 0..<m { rows.append(DiffRow(leftText: left[op.i1 + off], rightText: right[op.j1 + off], leftKind: .equal, rightKind: .equal)) }
            case .replace:
                let common = min(m, n)
                for off in 0..<common { rows.append(DiffRow(leftText: left[op.i1 + off], rightText: right[op.j1 + off], leftKind: .replace, rightKind: .replace)) }
                if m > n { for off in common..<m { rows.append(DiffRow(leftText: left[op.i1 + off], rightText: "", leftKind: .replace, rightKind: .pad)) } }
                if n > m { for off in common..<n { rows.append(DiffRow(leftText: "", rightText: right[op.j1 + off], leftKind: .pad, rightKind: .replace)) } }
            case .delete:
                for off in 0..<m { rows.append(DiffRow(leftText: left[op.i1 + off], rightText: "", leftKind: .delete, rightKind: .pad)) }
            case .insert:
                for off in 0..<n { rows.append(DiffRow(leftText: "", rightText: right[op.j1 + off], leftKind: .pad, rightKind: .insert)) }
            }
        }
        return rows
    }

    /// Character-offset ranges that differ inside a replaced line pair.
    static func intraline(left: String, right: String) -> (left: [Range<Int>], right: [Range<Int>]) {
        var l: [Range<Int>] = [], r: [Range<Int>] = []
        for op in opcodes(Array(left), Array(right)) where op.tag != .equal {
            if op.tag == .replace || op.tag == .delete, op.i2 > op.i1 { l.append(op.i1..<op.i2) }
            if op.tag == .replace || op.tag == .insert, op.j2 > op.j1 { r.append(op.j1..<op.j2) }
        }
        return (l, r)
    }
}
