import UIKit

/// Pure text helpers, kept free of UI state so they are unit-testable.
enum TypingLogic {
    /// The word being typed: trailing letters/apostrophes of the text before the cursor.
    static func currentWord(before text: String?) -> String {
        guard let text else { return "" }
        var word: [Character] = []
        for ch in text.reversed() {
            if ch.isLetter || ch == "'" { word.append(ch) } else { break }
        }
        return String(word.reversed())
    }

    static func shouldCapitalize(before text: String?, type: UITextAutocapitalizationType) -> Bool {
        let text = text ?? ""
        switch type {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            return text.isEmpty || (text.last?.isWhitespace ?? true)
        case .sentences:
            if text.isEmpty || text.last == "\n" { return true }
            guard text.last == " " else { return false }
            var trimmed = Substring(text)
            while trimmed.last == " " { trimmed = trimmed.dropLast() }
            guard let last = trimmed.last else { return true }
            return last == "." || last == "!" || last == "?" || last == "\n"
        @unknown default:
            return false
        }
    }

    /// True when the text ends in "<non-space, non-punctuation> " — eligible for ". " on double space.
    static func allowsDoubleSpacePeriod(before text: String?) -> Bool {
        guard let text, text.hasSuffix(" ") else { return false }
        let body = text.dropLast()
        guard let prev = body.last else { return false }
        return prev.isLetter || prev.isNumber
    }

    static func matchCase(of original: String, for replacement: String) -> String {
        guard let first = original.first, first.isUppercase else { return replacement }
        return replacement.prefix(1).uppercased() + replacement.dropFirst()
    }

    struct SentenceContext: Equatable {
        /// Lowercased words before the word being typed, within the current sentence (oldest first).
        var words: [String]
        var atSentenceStart: Bool
    }

    static func context(before text: String?, maxWords: Int = 3) -> SentenceContext {
        let text = text ?? ""
        let current = currentWord(before: text)
        let base = String(text.dropLast(current.count))
        var tail = Substring(base)
        var hadBoundary = false
        if let idx = base.lastIndex(where: { ".!?\n".contains($0) }) {
            tail = base[base.index(after: idx)...]
            hadBoundary = true
        }
        let words = tail.split(whereSeparator: { !($0.isLetter || $0 == "'") }).map { String($0).lowercased() }
        let atStart = words.isEmpty && (hadBoundary || base.allSatisfy { $0.isWhitespace })
        return SentenceContext(words: Array(words.suffix(maxWords)), atSentenceStart: atStart)
    }

    /// Word ranges (letters and apostrophes) in a piece of text.
    static func wordRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        var i = text.startIndex
        while i < text.endIndex {
            let ch = text[i]
            if ch.isLetter || ch == "'" {
                if start == nil { start = i }
            } else if let s = start {
                ranges.append(s..<i); start = nil
            }
            i = text.index(after: i)
        }
        if let s = start { ranges.append(s..<text.endIndex) }
        return ranges
    }

    /// Cleans up model output used to replace the user's text.
    static func sanitizeRewrite(_ output: String, original: String) -> String? {
        var t = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let quotePairs: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("'", "'")]
        for (open, close) in quotePairs where t.count >= 2 && t.first == open && t.last == close && !original.hasPrefix(String(open)) {
            t = String(t.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !t.isEmpty, t.count <= original.count * 3 + 60 else { return nil }
        return t
    }
}
