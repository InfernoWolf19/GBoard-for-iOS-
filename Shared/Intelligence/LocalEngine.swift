import Foundation

/// The always-available, fully on-device engine: keyboard-aware typo model + context scoring +
/// personal language model. Used standalone, and as the fallback / instant tier under the Apple model.
final class LocalEngine {
    let spell: SpellSource
    let user: UserLanguageModel
    /// Bundled memory-mapped n-gram model. When nil the engine falls back to the original seed-list behaviour.
    let model: NgramModel?

    init(spell: SpellSource, user: UserLanguageModel, model: NgramModel? = NgramModel.shared) {
        self.spell = spell
        self.user = user
        self.model = model
    }

    // MARK: - Tunables (log10 units, same scale as the n-gram model)

    /// Cost of one unit of keyboard edit distance in the noisy-channel score (about 100x less likely per unit).
    static let typoWeight = 2.0
    /// A personal word counts as if the user had typed it this many times.
    static let personalWordCount = 8
    static func unigramBonus(_ count: Int) -> Double { count > 0 ? 1.2 * log(1 + 2 * Double(count)) : 0 }
    static func bigramBonus(_ count: Int) -> Double { count > 0 ? 1.5 * log(1 + 2 * Double(count)) : 0 }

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
        if let model { return modelSuggestions(model, prefix: prefix, context: context, personalWords: personalWords, limit: limit) }
        return legacySuggestions(prefix: prefix, context: context, personalWords: personalWords, limit: limit)
    }

    private func legacySuggestions(prefix: String, context: TypingLogic.SentenceContext, personalWords: [String], limit: Int) -> [String] {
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
        correction(for: word, context: context, rightContext: [], level: level, personalWords: personalWords)
    }

    /// Like `correction(for:context:level:personalWords:)` but may also use the (lowercased) words that FOLLOW `word`,
    /// which makes real-word fixes (their/there ...) much more reliable. Used for whole-text fixes and retroactive fixes.
    func correction(for word: String, context: TypingLogic.SentenceContext, rightContext: [String], level: AutocorrectLevel,
                    personalWords: [String]) -> String? {
        guard level != .off, word.count >= 2 else { return nil }
        if let model {
            return modelCorrection(model, word: word, context: context, right: rightContext, level: level, personalWords: personalWords)
        }
        return legacyCorrection(for: word, context: context, level: level, personalWords: personalWords)
    }

    private func legacyCorrection(for word: String, context: TypingLogic.SentenceContext, level: AutocorrectLevel,
                                  personalWords: [String]) -> String? {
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
        let ranges = TypingLogic.wordRanges(in: text)
        for (idx, range) in ranges.enumerated().reversed() {
            let word = String(text[range])
            let prefixText = String(text[text.startIndex..<range.lowerBound])
            let ctx = TypingLogic.context(before: prefixText + "x", maxWords: 3) // trailing token stands in for the current word
            var right: [String] = []
            var j = idx + 1
            var prevEnd = range.upperBound
            while j < ranges.count && right.count < 2 {
                if text[prevEnd..<ranges[j].lowerBound].contains(where: { ".!?\n".contains($0) }) { break }
                right.append(text[ranges[j]].lowercased())
                prevEnd = ranges[j].upperBound
                j += 1
            }
            var replacement = correction(for: word, context: ctx, rightContext: right, level: level == .off ? .gentle : level,
                                         personalWords: personalWords) ?? word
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

    // MARK: - N-gram model path

    /// Up to two preceding tokens for the n-gram model, with a sentence-start marker when the whole sentence is visible.
    func lmContext(_ context: TypingLogic.SentenceContext) -> [String] {
        var words = Array(context.words.suffix(2))
        if context.words.count < 3 { words.insert(NgramModel.sentenceStart, at: 0) }
        return Array(words.suffix(2))
    }

    /// n-gram log10 probability plus personalisation bonuses. Personal counts grow without bound (logarithmically) so
    /// what the user types repeatedly eventually outweighs the bundled statistics.
    private func personalScore(_ model: NgramModel, _ cand: String, lmContext: [String], previous: String?, personal: Set<String>) -> Double {
        var s = model.logProb(of: cand, given: lmContext)
        var count = user.count(of: cand)
        if personal.contains(cand) { count = max(count, Self.personalWordCount) }
        s += Self.unigramBonus(count)
        if let p = previous { s += Self.bigramBonus(user.bigramCount(previous: p, next: cand)) }
        return s
    }

    private static func properI(_ s: String) -> String {
        if s == "i" { return "I" }
        if s.hasPrefix("i'") { return "I" + s.dropFirst() }
        return s
    }

    private func modelSuggestions(_ model: NgramModel, prefix: String, context: TypingLogic.SentenceContext,
                                  personalWords: [String], limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        let previous = context.words.last
        let lctx = lmContext(context)
        let lower = prefix.lowercased()
        let personal = Set(personalWords.map { $0.lowercased() })
        var forms: [String: String] = [:]      // lowercase -> preferred display form (keeps capitals of names)
        var typoCost: [String: Double] = [:]
        var names = Set<String>()

        if lower.isEmpty {
            for r in model.nextWords(context: lctx, limit: 12) { names.insert(r.word) }
            for w in user.learnedNextWords(after: previous, limit: 6) { names.insert(w) }
        } else {
            for r in model.nextWords(context: lctx, prefix: lower, limit: 12) { names.insert(r.word) }
            let comps = model.completions(prefix: lower, limit: 8)
            for r in comps { names.insert(r.word) }
            for w in user.words(withPrefix: lower, limit: 5) { names.insert(w) }
            for w in user.learnedNextWords(after: previous, prefix: lower, limit: 4) { names.insert(w) }
            for w in personalWords where w.lowercased().hasPrefix(lower) {
                names.insert(w.lowercased()); forms[w.lowercased()] = w
            }
            if names.count < limit {   // rare words the bundled vocabulary lacks: ask the system dictionary (slow, so only when needed)
                for c in spell.completions(for: prefix).prefix(6) {
                    names.insert(c.lowercased()); if c != c.lowercased() { forms[c.lowercased()] = c }
                }
            }
            if lower.count >= 2 && comps.count < limit && !model.contains(lower) {
                for s in model.similarWords(to: lower, maxCost: 1.8, limit: 8) { names.insert(s.word); typoCost[s.word] = s.cost }
                if typoCost.isEmpty {
                    for g in spell.guesses(for: prefix).prefix(4) where !g.contains(" ") {
                        let gl = g.lowercased()
                        names.insert(gl); typoCost[gl] = min(EditDistance.cost(typed: lower, intended: gl), 2.5)
                        if g != gl { forms[gl] = g }
                    }
                }
            }
        }

        var scored: [(String, Double)] = []
        for n in names {
            if n == lower || n == "<s>" { continue }
            if lower.isEmpty && n == previous { continue }
            let s = personalScore(model, n, lmContext: lctx, previous: previous, personal: personal)
            scored.append((n, s - Self.typoWeight * (typoCost[n] ?? 0)))
        }
        scored.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        var seen = Set<String>()
        var out: [String] = []
        for (n, _) in scored {
            guard seen.insert(n).inserted else { continue }
            var form = Self.properI(forms[n] ?? n)
            if lower.isEmpty { if context.atSentenceStart { form = capitalized(form) } }
            else { form = TypingLogic.matchCase(of: prefix, for: form) }
            out.append(form)
            if out.count == limit { break }
        }
        return out
    }

    private func modelCorrection(_ model: NgramModel, word: String, context: TypingLogic.SentenceContext, right: [String],
                                 level: AutocorrectLevel, personalWords: [String]) -> String? {
        // Never touch URLs, emails, handles, numbers, hashtags: only plain words (letters and apostrophes).
        guard word.allSatisfy({ $0.isLetter || $0 == "'" }) else { return nil }
        let lower = word.lowercased()
        if personalWords.contains(where: { $0.lowercased() == lower }) { return nil }
        // Shouting / acronyms, mixed-case names (iPhone, McDonald), and capitalised names in mid-sentence.
        if word == word.uppercased() && word != lower { return nil }
        if word.dropFirst().contains(where: { $0.isUppercase }) { return nil }
        if word.first?.isUppercase == true && !context.atSentenceStart && !context.words.isEmpty { return nil }
        let learned = user.knows(lower)

        if !learned, let fix = ConfusionSets.contractions[lower] {
            return TypingLogic.matchCase(of: word, for: fix)
        }
        if model.contains(lower) || !spell.isMisspelled(word) {
            return realWordFix(model, word: word, lower: lower, left: lmContext(context), right: right, level: level)
        }
        // Not a known word: typo correction.
        if learned || context.words.contains(lower) { return nil }   // the user has used (repeated) it: it's intentional
        let maxEdit = level == .aggressive ? 1.8 : 1.0
        var cands: [String: Double] = [:]
        for s in model.similarWords(to: lower, maxCost: maxEdit, includeAdjacentFirstLetter: level == .aggressive, limit: 12) {
            cands[s.word] = s.cost
        }
        for g in spell.guesses(for: word).prefix(6) where !g.contains(" ") {
            let gl = g.lowercased()
            if cands[gl] == nil { cands[gl] = EditDistance.cost(typed: lower, intended: gl) }
        }
        for c in user.words(withPrefix: String(lower.prefix(1)), limit: 20) where abs(c.count - lower.count) <= 2 && cands[c] == nil {
            cands[c] = EditDistance.cost(typed: lower, intended: c)
        }
        let previous = context.words.last
        let lctx = lmContext(context)
        var best: (word: String, score: Double)?
        for (cand, cost) in cands {
            guard cand != lower, cost <= maxEdit else { continue }
            // Gentle mode only fixes slips that keep the first letter or are very cheap (adjacent key).
            if level == .gentle, cand.first != lower.first, cost > 0.5 { continue }
            let s = personalScore(model, cand, lmContext: lctx, previous: previous, personal: []) - Self.typoWeight * cost
            if best == nil || s > best!.score || (s == best!.score && cand < best!.word) { best = (cand, s) }
        }
        guard let b = best else { return nil }
        return Self.properI(TypingLogic.matchCase(of: word, for: b.word))
    }

    /// Real-word error correction (their/there, your/you're ...): replaces a valid word only when the n-gram evidence for a
    /// confusable alternative beats the typed word by a clear margin AND the alternative is backed by a real bigram/trigram.
    func realWordFix(_ model: NgramModel, word: String, lower: String, left: [String], right: [String], level: AutocorrectLevel) -> String? {
        guard let group = ConfusionSets.groupOf[lower], let base = model.windowScore(of: lower, left: left, right: right) else { return nil }
        var best: (word: String, score: Double)?
        for alt in group where alt != lower {
            guard let s = model.windowScore(of: alt, left: left, right: right), s.supported else { continue }
            if best == nil || s.score > best!.score { best = (alt, s.score) }
        }
        guard let b = best else { return nil }
        let margins = ConfusionSets.margins(for: level)
        let need = base.usedRight ? margins.withRight : margins.leftOnly
        guard b.score - base.score >= need else { return nil }
        return Self.properI(TypingLogic.matchCase(of: word, for: b.word))
    }

    private func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
