import Foundation

/// One replacement against the ORIGINAL text. `range` is in Character offsets of the original string;
/// an empty range is an insertion, an empty `replacement` is a deletion.
struct WordEdit: Equatable, Sendable {
    var range: Range<Int>
    var original: String
    var replacement: String
}

struct SmartFixPlan: Equatable, Sendable {
    /// Low-risk edits that are safe to apply automatically (sorted by position).
    var safeEdits: [WordEdit]
    /// Edits the filter refused (shown to nobody; kept for diagnostics/tests).
    var rejectedEdits: [WordEdit]
    /// Non-nil when the whole rewrite was thrown away (too different).
    var rejectionReason: String?
    var isEmpty: Bool { safeEdits.isEmpty }
}

/// Word-level diff between the user's sentence and the model's corrected sentence, plus the safety filter
/// that decides which edits may be auto-applied. Pure logic, no UI, no model.
enum SmartFix {
    // MARK: Tokenising

    private enum Kind { case word, space, other }
    private struct Token { var text: String; var kind: Kind; var start: Int; var end: Int }

    private static func tokenize(_ s: String) -> [Token] {
        var tokens: [Token] = []
        var i = 0
        var cur = ""; var curKind: Kind = .other; var curStart = 0
        func flush() { if !cur.isEmpty { tokens.append(Token(text: cur, kind: curKind, start: curStart, end: i)); cur = "" } }
        for ch in s {
            let k: Kind = (ch.isLetter || ch.isNumber || ch == "'" || ch == "’") ? .word : (ch.isWhitespace ? .space : .other)
            if k == .other { flush(); tokens.append(Token(text: String(ch), kind: .other, start: i, end: i + 1)); i += 1; continue }
            if k != curKind || cur.isEmpty { flush(); curKind = k; curStart = i }
            cur.append(ch); i += 1
        }
        flush()
        return tokens
    }

    // MARK: Diff

    /// Token-level LCS diff. Adjacent changed regions collapse into a single edit.
    static func diff(original: String, corrected: String) -> [WordEdit] {
        let a = tokenize(original), b = tokenize(corrected)
        let n = a.count, m = b.count
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    lcs[i][j] = a[i].text == b[j].text ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
                }
            }
        }
        var edits: [WordEdit] = []
        let oChars = Array(original), cChars = Array(corrected)
        var i = 0, j = 0
        func emit(_ ai: Int, _ aj: Int, _ bi: Int, _ bj: Int) {
            // original tokens [ai, aj) replaced by corrected tokens [bi, bj)
            var os = ai < n ? a[ai].start : oChars.count
            var oe = aj > ai ? a[aj - 1].end : os
            var cs = bi < m ? b[bi].start : cChars.count
            var ce = bj > bi ? b[bj - 1].end : cs
            // Trim whitespace-only fringes so an edit starts/ends on a word or punctuation.
            while os < oe, oChars[os].isWhitespace, cs < ce, cChars[cs].isWhitespace, oChars[os] == cChars[cs] { os += 1; cs += 1 }
            while os < oe, oChars[oe - 1].isWhitespace, cs < ce, cChars[ce - 1].isWhitespace, oChars[oe - 1] == cChars[ce - 1] { oe -= 1; ce -= 1 }
            edits.append(WordEdit(range: os..<oe, original: String(oChars[os..<oe]), replacement: String(cChars[cs..<ce])))
        }
        var hunkA: Int? = nil, hunkB = 0
        while i < n || j < m {
            if i < n, j < m, a[i].text == b[j].text {
                if let ha = hunkA { emit(ha, i, hunkB, j); hunkA = nil }
                i += 1; j += 1
            } else {
                if hunkA == nil { hunkA = i; hunkB = j }
                if j >= m || (i < n && lcs[i + 1][j] >= lcs[i][j + 1]) { i += 1 } else { j += 1 }
            }
        }
        if let ha = hunkA { emit(ha, n, hunkB, m) }
        return edits.filter { $0.original != $0.replacement }
    }

    // MARK: Safety filter

    static let maxLengthRatio = 1.35
    static let minLengthRatio = 0.7

    /// Decides which edits may be applied automatically.
    /// Whole-rewrite rejection: length ratio outside 0.7...1.35 (for sentences > 20 chars), or more than
    /// max(3, words/3) edits. Per-edit rejection: touches digits, inserts/removes whole words, changes a
    /// mid-sentence capitalised word (likely a name) beyond its case, or is a replacement too far (by edit distance)
    /// from the original word.
    static func plan(original: String, corrected rawCorrected: String) -> SmartFixPlan {
        let corrected = rawCorrected.trimmingCharacters(in: .whitespacesAndNewlines)
        let orig = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty, !corrected.isEmpty else { return SmartFixPlan(safeEdits: [], rejectedEdits: [], rejectionReason: "empty") }
        guard orig != corrected else { return SmartFixPlan(safeEdits: [], rejectedEdits: [], rejectionReason: nil) }
        // Diff against the untrimmed original so ranges index the caller's text; align by trimming the corrected text
        // the same way the original is padded.
        let lead = original.prefix(while: { $0.isWhitespace }).count
        let all = diff(original: orig, corrected: corrected).map { e -> WordEdit in
            var e = e; e.range = (e.range.lowerBound + lead)..<(e.range.upperBound + lead); return e
        }
        let ratio = Double(corrected.count) / Double(orig.count)
        if orig.count > 20, ratio > maxLengthRatio || ratio < minLengthRatio {
            return SmartFixPlan(safeEdits: [], rejectedEdits: all, rejectionReason: "length changed too much")
        }
        let words = tokenize(orig).filter { $0.kind == .word }.count
        if all.count > max(3, words / 3) {
            return SmartFixPlan(safeEdits: [], rejectedEdits: all, rejectionReason: "too many changes")
        }
        var safe: [WordEdit] = [], bad: [WordEdit] = []
        let origChars = Array(original)
        for e in all { if isSafe(e, in: origChars) { safe.append(e) } else { bad.append(e) } }
        return SmartFixPlan(safeEdits: safe, rejectedEdits: bad, rejectionReason: safe.isEmpty && !bad.isEmpty ? "no low-risk edits" : nil)
    }

    private static func isSafe(_ e: WordEdit, in chars: [Character]) -> Bool {
        let o = e.original, r = e.replacement
        if o.contains(where: \.isNumber) || r.contains(where: \.isNumber) { return false }
        let oWords = tokenize(o).filter { $0.kind == .word }, rWords = tokenize(r).filter { $0.kind == .word }
        // Punctuation / whitespace-only change.
        if oWords.isEmpty && rWords.isEmpty { return true }
        // Adding or removing whole words changes meaning.
        if oWords.count != rWords.count { return false }
        // Case-only change (i -> I, john -> John) is always fine.
        if o.lowercased() == r.lowercased() { return true }
        // Contraction fix (Im -> I'm, dont -> don't): same letters, apostrophe added.
        let strip: (String) -> String = { $0.lowercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "") }
        if strip(o) == strip(r) { return true }
        // Mid-sentence capitalised original word = probably a name: never rewrite.
        if oWords.count >= 1, isMidSentenceCapitalised(e, in: chars) { return false }
        // Multi-word replacements stay word-for-word similar.
        let d = levenshtein(Array(o.lowercased()), Array(r.lowercased()))
        let maxLen = max(o.count, r.count)
        return d <= max(2, (maxLen + 1) / 2)
    }

    private static func isMidSentenceCapitalised(_ e: WordEdit, in chars: [Character]) -> Bool {
        guard let first = e.original.first, first.isUppercase, e.range.lowerBound > 0 else { return false }
        // Walk back over spaces to the previous non-space char; sentence start if none or . ! ? newline.
        var k = e.range.lowerBound - 1
        while k >= 0, chars[k] == " " { k -= 1 }
        if k < 0 { return false }
        return !".!?\n".contains(chars[k])
    }

    static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }

    // MARK: Applying and undoing

    /// Applies edits (ranges against `text`) and returns the new text plus the inverse edits (ranges against the NEW text),
    /// so `apply(inverse, to: new)` restores the original exactly.
    static func apply(_ edits: [WordEdit], to text: String) -> (text: String, inverse: [WordEdit]) {
        let chars = Array(text)
        var out: [Character] = []
        var inverse: [WordEdit] = []
        var cursor = 0
        for e in edits.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            guard e.range.lowerBound >= cursor, e.range.upperBound <= chars.count else { continue }
            out.append(contentsOf: chars[cursor..<e.range.lowerBound])
            let start = out.count
            out.append(contentsOf: Array(e.replacement))
            inverse.append(WordEdit(range: start..<(start + e.replacement.count), original: e.replacement, replacement: e.original))
            cursor = e.range.upperBound
        }
        out.append(contentsOf: chars[cursor...])
        return (String(out), inverse)
    }
}
