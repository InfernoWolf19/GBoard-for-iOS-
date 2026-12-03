import Foundation

/// QWERTY geometry used by the typo model: neighbouring keys are likelier mistakes.
enum KeyboardGeometry {
    private static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    private static let offsets: [Double] = [0, 0.5, 1.5]

    static let positions: [Character: (x: Double, y: Double)] = {
        var map: [Character: (x: Double, y: Double)] = [:]
        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() {
                map[ch] = (Double(c) + offsets[r], Double(r))
            }
        }
        return map
    }()

    static func distance(_ a: Character, _ b: Character) -> Double? {
        guard let p = positions[a], let q = positions[b] else { return nil }
        return ((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y)).squareRoot()
    }

    static func isAdjacent(_ a: Character, _ b: Character) -> Bool {
        guard a != b, let d = distance(a, b) else { return false }
        return d < 1.6
    }

    /// Cost of typing `typed` when `intended` was meant.
    static func substitutionCost(typed: Character, intended: Character) -> Double {
        if typed == intended { return 0 }
        return isAdjacent(typed, intended) ? 0.45 : 1.0
    }
}

/// Weighted Damerau-Levenshtein (optimal string alignment) with keyboard-aware costs.
enum EditDistance {
    static func cost(typed: String, intended: String) -> Double {
        let a = Array(typed.lowercased()), b = Array(intended.lowercased())
        if a.isEmpty { return Double(b.count) }
        if b.isEmpty { return Double(a.count) }
        var d = Array(repeating: Array(repeating: 0.0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = Double(i) }
        for j in 0...b.count { d[0][j] = Double(j) }
        for i in 1...a.count {
            for j in 1...b.count {
                let sub = d[i - 1][j - 1] + KeyboardGeometry.substitutionCost(typed: a[i - 1], intended: b[j - 1])
                // Extra letter typed (e.g. doubled key) is cheaper than a wholly wrong one.
                let extraCost = (i >= 2 && a[i - 1] == a[i - 2]) ? 0.7 : 1.0
                let del = d[i - 1][j] + extraCost
                let ins = d[i][j - 1] + 1.0
                var best = min(sub, del, ins)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    best = min(best, d[i - 2][j - 2] + 0.6) // transposition (teh -> the)
                }
                d[i][j] = best
            }
        }
        return d[a.count][b.count]
    }
}
