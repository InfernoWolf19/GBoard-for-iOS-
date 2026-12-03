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
}
