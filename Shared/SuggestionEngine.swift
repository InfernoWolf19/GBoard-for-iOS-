import UIKit

/// Word completion and autocorrect backed by the system spell checker (fully on-device).
final class SuggestionEngine {
    private let checker = UITextChecker()
    private let language: String

    init(language: String = "en_US") {
        self.language = language
    }

    /// Up to `limit` suggestions for the partially typed word.
    func suggestions(for word: String, limit: Int = 3) -> [String] {
        guard !word.isEmpty else { return [] }
        let range = NSRange(location: 0, length: (word as NSString).length)
        var results: [String] = []
        let completions = checker.completions(forPartialWordRange: range, in: word, language: language) ?? []
        results.append(contentsOf: completions)
        if results.count < limit {
            let guesses = checker.guesses(forWordRange: range, in: word, language: language) ?? []
            results.append(contentsOf: guesses)
        }
        var seen = Set<String>()
        let unique = results.filter { seen.insert($0.lowercased()).inserted }
        return Array(unique.prefix(limit)).map { TypingLogic.matchCase(of: word, for: $0) }
    }

    /// A correction for a misspelled, completed word, or nil if the word looks fine.
    func correction(for word: String) -> String? {
        guard word.count >= 3 else { return nil }
        let range = NSRange(location: 0, length: (word as NSString).length)
        let miss = checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: language)
        guard miss.location != NSNotFound else { return nil }
        guard let guess = checker.guesses(forWordRange: range, in: word, language: language)?.first,
              guess.lowercased() != word.lowercased() else { return nil }
        return TypingLogic.matchCase(of: word, for: guess)
    }
}
