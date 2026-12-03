import Foundation

/// The always-available, fully on-device engine: keyboard-aware typo model + context scoring +
/// personal language model. Used standalone, and as the fallback / instant tier under the Apple model.
final class LocalEngine {
    let spell: SpellSource
    let user: UserLanguageModel

    init(spell: SpellSource, user: UserLanguageModel) {
        self.spell = spell
        self.user = user
    }

    // MARK: - Scoring

    private func score(candidate: String, typed: String, previous: String?, completion: Bool) -> Double {
        let edit: Double
        if completion {
            edit = EditDistance.cost(typed: typed, intended: String(candidate.lowercased().prefix(typed.count)))
        } else {
            edit = EditDistance.cost(typed: typed, intended: candidate)
        }
        let big = previous.map { user.bigramScore(previous: $0, next: candidate) } ?? 0
        return user.unigramScore(candidate) + 1.5 * big - 3.0 * edit
    }

    // MARK: - Suggestions

    /// Suggestions for the suggestion bar. With an empty prefix, predicts the next word.
    func suggestions(prefix: String, context: TypingLogic.SentenceContext, personalWords: [String], limit: Int = 3) -> [String] {
        let previous = context.words.last
        guard !prefix.isEmpty else {
            var next = user.nextWords(after: previous, limit: limit)
            if next.isEmpty && context.atSentenceStart { next = SeedLanguageData.sentenceStarters }
            return Array(next.prefix(limit)).map { context.atSentenceStart ? capitalized($0) : $0 }
        }

        var candidates = Set<String>()
        for c in spell.completions(for: prefix) { candidates.insert(c) }
        for c in user.words(withPrefix: prefix) { candidates.insert(c) }
        for c in personalWords where c.lowercased().hasPrefix(prefix.lowercased()) { candidates.insert(c) }
        for c in user.nextWords(after: previous, prefix: prefix, limit: 5) { candidates.insert(c) }
        var scored: [(String, Double)] = candidates.map {
            ($0, score(candidate: $0, typed: prefix, previous: previous, completion: true))
        }
        // Typo-aware alternatives when the typed text isn't a plain prefix of anything.
        if spell.isMisspelled(prefix) || scored.count < limit {
            for c in spell.guesses(for: prefix).prefix(6) where !candidates.contains(c) {
                scored.append((c, score(candidate: c, typed: prefix, previous: previous, completion: false)))
            }
        }
        let ranked = scored.sorted { $0.1 > $1.1 }.map { TypingLogic.matchCase(of: prefix, for: $0.0) }
        var seen = Set<String>()
        return Array(ranked.filter { seen.insert($0.lowercased()).inserted }.prefix(limit))
    }

    // MARK: - Autocorrect

    /// A correction for a just-finished word, or nil to leave it alone.
    func correction(for word: String, context: TypingLogic.SentenceContext, level: AutocorrectLevel,
                    personalWords: [String]) -> String? {
        guard level != .off, word.count >= 2 else { return nil }
        let lower = word.lowercased()
        // Never touch: learned/personal words, acronyms, mixed-case names, words with digits.
        if user.knows(lower) || personalWords.contains(where: { $0.lowercased() == lower }) { return nil }
        if word.count <= 4 && word == word.uppercased() && word != word.lowercased() { return nil }
        if word.dropFirst().contains(where: { $0.isUppercase }) { return nil }
        if word.first?.isUppercase == true && !context.atSentenceStart && !context.words.isEmpty { return nil }
        guard spell.isMisspelled(word) else { return nil }

        let maxEdit = level == .aggressive ? 1.8 : 1.0
        let previous = context.words.last
        var candidates = Set(spell.guesses(for: word).prefix(8))
        for c in user.words(withPrefix: String(lower.prefix(1)), limit: 20) where abs(c.count - lower.count) <= 2 { candidates.insert(c) }
        let scored: [(String, Double, Double)] = candidates.compactMap { cand in
            let edit = EditDistance.cost(typed: lower, intended: cand)
            guard edit <= maxEdit, cand.lowercased() != lower, !cand.contains(" ") else { return nil }
            // Gentle mode only fixes slips that keep the first letter or are very cheap (adjacent key).
            if level == .gentle, cand.lowercased().first != lower.first, edit > 0.5 { return nil }
            return (cand, score(candidate: cand, typed: lower, previous: previous, completion: false), edit)
        }.sorted { $0.1 > $1.1 }
        guard let best = scored.first else { return nil }
        return TypingLogic.matchCase(of: word, for: best.0)
    }

    // MARK: - Whole-text fix (used by the ✨ Fix action when the Apple model is unavailable)

    func fixSpelling(in text: String, level: AutocorrectLevel = .gentle, personalWords: [String]) -> String {
        var result = text
        // Process back-to-front so earlier ranges stay valid.
        for range in TypingLogic.wordRanges(in: text).reversed() {
            let word = String(text[range])
            let prefixText = String(text[text.startIndex..<range.lowerBound])
            let ctx = TypingLogic.context(before: prefixText + "x", maxWords: 3) // trailing token stands in for the current word
            var replacement = correction(for: word, context: ctx, level: level == .off ? .gentle : level, personalWords: personalWords) ?? word
            if replacement == "i" { replacement = "I" }
            if replacement != word, let r = Range(NSRange(range, in: text), in: result) { result.replaceSubrange(r, with: replacement) }
        }
        return Self.capitalizeSentenceStarts(Self.fixStandaloneI(result))
    }

    static func fixStandaloneI(_ text: String) -> String {
        var out = ""
        let ranges = TypingLogic.wordRanges(in: text)
        var last = text.startIndex
        for r in ranges {
            out += text[last..<r.lowerBound]
            let w = text[r]
            out += (w == "i") ? "I" : (w.hasPrefix("i'") && w.count <= 4 ? "I" + w.dropFirst() : String(w))
            last = r.upperBound
        }
        out += text[last...]
        return out
    }

    static func capitalizeSentenceStarts(_ text: String) -> String {
        var out = ""
        var capitalizeNext = true
        for ch in text {
            if capitalizeNext, ch.isLetter {
                out += ch.uppercased(); capitalizeNext = false
            } else {
                out.append(ch)
                if ch == "." || ch == "!" || ch == "?" || ch == "\n" { capitalizeNext = true }
                else if !ch.isWhitespace && !"\"“‘'([".contains(ch) { capitalizeNext = false }
            }
        }
        return out
    }

    private func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
