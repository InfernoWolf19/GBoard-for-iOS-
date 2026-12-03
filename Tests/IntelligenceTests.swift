import XCTest

final class FakeSpell: SpellSource {
    var dictionary: Set<String>
    var guessMap: [String: [String]]
    init(dictionary: [String], guesses: [String: [String]] = [:]) {
        self.dictionary = Set(dictionary)
        self.guessMap = guesses
    }
    func isMisspelled(_ word: String) -> Bool { !dictionary.contains(word.lowercased()) }
    func guesses(for word: String) -> [String] { guessMap[word.lowercased()] ?? [] }
    func completions(for prefix: String) -> [String] {
        dictionary.filter { $0.hasPrefix(prefix.lowercased()) && $0 != prefix.lowercased() }.sorted()
    }
}

final class EditDistanceTests: XCTestCase {
    func testIdentical() { XCTAssertEqual(EditDistance.cost(typed: "hello", intended: "hello"), 0, accuracy: 0.0001) }

    func testTranspositionCheaperThanSubstitution() {
        XCTAssertEqual(EditDistance.cost(typed: "teh", intended: "the"), 0.6, accuracy: 0.0001)
    }

    func testAdjacentKeyCheaperThanDistantKey() {
        let adjacent = EditDistance.cost(typed: "hrllo", intended: "hello") // r is next to e
        let distant = EditDistance.cost(typed: "hpllo", intended: "hello")
        XCTAssertLessThan(adjacent, distant)
        XCTAssertEqual(adjacent, 0.45, accuracy: 0.0001)
        XCTAssertEqual(distant, 1.0, accuracy: 0.0001)
    }

    func testDoubledLetterIsCheapDeletion() {
        XCTAssertEqual(EditDistance.cost(typed: "helllo", intended: "hello"), 0.7, accuracy: 0.0001)
    }

    func testEmptyStrings() {
        XCTAssertEqual(EditDistance.cost(typed: "", intended: "abc"), 3)
        XCTAssertEqual(EditDistance.cost(typed: "abc", intended: ""), 3)
    }

    func testGeometry() {
        XCTAssertTrue(KeyboardGeometry.isAdjacent("q", "w"))
        XCTAssertTrue(KeyboardGeometry.isAdjacent("q", "a"))
        XCTAssertFalse(KeyboardGeometry.isAdjacent("q", "p"))
        XCTAssertFalse(KeyboardGeometry.isAdjacent("a", "a"))
        XCTAssertNil(KeyboardGeometry.distance("1", "q"))
    }
}

final class UserLanguageModelTests: XCTestCase {
    func testLearningAndKnowing() {
        let m = UserLanguageModel(fileURL: nil)
        m.observe(text: "hello Siobhan, hello again")
        XCTAssertEqual(m.count(of: "hello"), 2)
        XCTAssertTrue(m.knows("hello"))
        XCTAssertFalse(m.knows("siobhan"))
        m.observe(word: "Siobhan", previous: "hello")
        XCTAssertTrue(m.knows("SIOBHAN"))
    }

    func testRejectsNonWords() {
        let m = UserLanguageModel(fileURL: nil)
        m.observe(word: "abc123", previous: nil)
        m.observe(word: "https://x.y", previous: nil)
        m.observe(word: String(repeating: "a", count: 40), previous: nil)
        XCTAssertEqual(m.totalWords, 0)
    }

    func testNextWordsUseUserBigramsAndSeed() {
        let m = UserLanguageModel(fileURL: nil)
        XCTAssertEqual(m.nextWords(after: "thank").first, "you")
        for _ in 0..<5 { m.observe(text: "thank goodness") }
        XCTAssertEqual(m.nextWords(after: "thank").first, "goodness")
        XCTAssertEqual(m.nextWords(after: "thank", prefix: "y"), ["you"])
    }

    func testPersistenceRoundTripAndReset() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("olm-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let m = UserLanguageModel(fileURL: url)
        m.observe(text: "quokka quokka quokka")
        m.save()
        let reloaded = UserLanguageModel(fileURL: url)
        XCTAssertEqual(reloaded.count(of: "quokka"), 3)
        reloaded.reset()
        XCTAssertEqual(reloaded.count(of: "quokka"), 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testPrefixWordsNeedRepeatUse() {
        let m = UserLanguageModel(fileURL: nil)
        m.observe(word: "zebra", previous: nil)
        XCTAssertTrue(m.words(withPrefix: "zeb").isEmpty)
        m.observe(word: "zebra", previous: nil)
        XCTAssertEqual(m.words(withPrefix: "zeb"), ["zebra"])
    }
}

final class LocalEngineTests: XCTestCase {
    private func engine(dictionary: [String], guesses: [String: [String]] = [:]) -> (LocalEngine, UserLanguageModel) {
        let user = UserLanguageModel(fileURL: nil)
        return (LocalEngine(spell: FakeSpell(dictionary: dictionary, guesses: guesses), user: user), user)
    }
    private let startCtx = TypingLogic.SentenceContext(words: [], atSentenceStart: true)
    private let midCtx = TypingLogic.SentenceContext(words: ["i"], atSentenceStart: false)

    func testFixesTransposition() {
        let (e, _) = engine(dictionary: ["the", "tech", "ten"], guesses: ["teh": ["tech", "ten", "the"]])
        XCTAssertEqual(e.correction(for: "teh", context: midCtx, level: .gentle, personalWords: []), "the")
    }

    func testPreservesCapitalisation() {
        let (e, _) = engine(dictionary: ["the"], guesses: ["teh": ["the"]])
        XCTAssertEqual(e.correction(for: "Teh", context: startCtx, level: .gentle, personalWords: []), "The")
    }

    func testOffLevelNeverCorrects() {
        let (e, _) = engine(dictionary: ["the"], guesses: ["teh": ["the"]])
        XCTAssertNil(e.correction(for: "teh", context: midCtx, level: .off, personalWords: []))
    }

    func testValidWordsAreUntouched() {
        let (e, _) = engine(dictionary: ["hello"], guesses: ["hello": ["jello"]])
        XCTAssertNil(e.correction(for: "hello", context: midCtx, level: .aggressive, personalWords: []))
    }

    func testLearnedAndPersonalWordsAreUntouched() {
        let (e, user) = engine(dictionary: ["the"], guesses: ["teh": ["the"], "blorp": ["blur"]])
        user.observe(word: "teh", previous: nil, weight: 2)
        XCTAssertNil(e.correction(for: "teh", context: midCtx, level: .gentle, personalWords: []))
        XCTAssertNil(e.correction(for: "blorp", context: midCtx, level: .aggressive, personalWords: ["Blorp"]))
    }

    func testAcronymsAndMidSentenceNamesAreUntouched() {
        let (e, _) = engine(dictionary: ["nasa"], guesses: ["nsaa": ["nasa"], "mxyz": ["max"]])
        XCTAssertNil(e.correction(for: "NSAA", context: midCtx, level: .aggressive, personalWords: []))
        XCTAssertNil(e.correction(for: "Mxyz", context: midCtx, level: .aggressive, personalWords: []))
    }

    func testGentleRefusesWildGuessesAggressiveAllowsModerateOnes() {
        let (e, _) = engine(dictionary: ["the", "weather"], guesses: ["qzx": ["the"], "wether": ["weather"], "wthr": ["weather"]])
        XCTAssertNil(e.correction(for: "qzx", context: midCtx, level: .gentle, personalWords: []))
        XCTAssertNil(e.correction(for: "wthr", context: midCtx, level: .gentle, personalWords: []))
        XCTAssertEqual(e.correction(for: "wether", context: midCtx, level: .gentle, personalWords: []), "weather")
    }

    func testContextBreaksTies() {
        let (e, user) = engine(dictionary: ["bar", "bag"], guesses: ["bat": ["bar", "bag"]])
        for _ in 0..<2 { user.observe(text: "wine bar"); user.observe(text: "dust bag") }
        let wine = TypingLogic.SentenceContext(words: ["wine"], atSentenceStart: false)
        let dust = TypingLogic.SentenceContext(words: ["dust"], atSentenceStart: false)
        XCTAssertEqual(e.correction(for: "bat", context: wine, level: .gentle, personalWords: []), "bar")
        XCTAssertEqual(e.correction(for: "bat", context: dust, level: .gentle, personalWords: []), "bag")
    }

    func testCompletionSuggestionsAndLearnedWordsRankUp() {
        let (e, user) = engine(dictionary: ["hello", "help", "helmet", "helicopter"])
        let before = e.suggestions(prefix: "hel", context: midCtx, personalWords: [])
        XCTAssertEqual(before.count, 3)
        for _ in 0..<6 { user.observe(word: "helmet", previous: nil) }
        let after = e.suggestions(prefix: "hel", context: midCtx, personalWords: [])
        XCTAssertEqual(after.first, "helmet")
    }

    func testNextWordPredictionAndSentenceStart() {
        let (e, _) = engine(dictionary: [])
        let afterThank = TypingLogic.SentenceContext(words: ["thank"], atSentenceStart: false)
        XCTAssertEqual(e.suggestions(prefix: "", context: afterThank, personalWords: []).first, "you")
        XCTAssertFalse(e.suggestions(prefix: "", context: startCtx, personalWords: []).isEmpty)
    }

    func testFixSpellingCapitalisesAndFixesI() {
        let (e, _) = engine(dictionary: ["the", "cat", "like", "it", "i"], guesses: ["teh": ["the"]])
        XCTAssertEqual(e.fixSpelling(in: "teh cat. i like it", personalWords: []), "The cat. I like it")
    }

    func testCapitalizeSentenceStartsKeepsQuotes() {
        XCTAssertEqual(LocalEngine.capitalizeSentenceStarts("\"hello. world"), "\"Hello. World")
        XCTAssertEqual(LocalEngine.fixStandaloneI("i think i'm ok"), "I think I'm ok")
    }
}

final class ContextExtractionTests: XCTestCase {
    func testContextWithinSentence() {
        let c = TypingLogic.context(before: "Hello there. How are yo")
        XCTAssertEqual(c.words, ["how", "are"])
        XCTAssertFalse(c.atSentenceStart)
    }

    func testSentenceStartDetection() {
        XCTAssertTrue(TypingLogic.context(before: "").atSentenceStart)
        XCTAssertTrue(TypingLogic.context(before: nil).atSentenceStart)
        XCTAssertTrue(TypingLogic.context(before: "Done. ").atSentenceStart)
        XCTAssertTrue(TypingLogic.context(before: "Done.\nNe").atSentenceStart)
        XCTAssertFalse(TypingLogic.context(before: "Hello, ").atSentenceStart)
    }

    func testMaxWords() {
        XCTAssertEqual(TypingLogic.context(before: "a b c d e ", maxWords: 2).words, ["d", "e"])
    }

    func testWordRanges() {
        let text = "it's a 5-star day"
        let words = TypingLogic.wordRanges(in: text).map { String(text[$0]) }
        XCTAssertEqual(words, ["it's", "a", "star", "day"])
    }

    func testSanitizeRewrite() {
        XCTAssertEqual(TypingLogic.sanitizeRewrite("  \"Hi there\"\n", original: "hi ther"), "Hi there")
        XCTAssertEqual(TypingLogic.sanitizeRewrite("'It's fine'", original: "its fine"), "It's fine")
        XCTAssertNil(TypingLogic.sanitizeRewrite("   ", original: "abc"))
        XCTAssertNil(TypingLogic.sanitizeRewrite(String(repeating: "x", count: 500), original: "abc"))
        XCTAssertEqual(TypingLogic.sanitizeRewrite("\"quoted\" start", original: "x"), "\"quoted\" start")
    }
}

@MainActor
final class RouterTests: XCTestCase {
    private func makeRouter() -> IntelligenceRouter {
        IntelligenceRouter(local: LocalEngine(spell: FakeSpell(dictionary: ["the"], guesses: ["teh": ["the"]]),
                                              user: UserLanguageModel(fileURL: nil)))
    }

    func testMergePutsAIFirstDedupesAndFiltersByPrefix() {
        let merged = IntelligenceRouter.merge(ai: ["Hello", "help", "world", "hello!"], local: ["help", "helmet"], prefix: "hel", limit: 3)
        XCTAssertEqual(merged, ["Hello", "help", "helmet"])
    }

    func testMergeWithNoPrefixKeepsPlainAIWordsOnly() {
        let merged = IntelligenceRouter.merge(ai: ["you", "a b", ""], local: ["me"], prefix: "", limit: 3)
        XCTAssertEqual(merged, ["you", "me"])
    }

    func testCircuitBreakerDisablesAIAfterRepeatedFailures() {
        let r = makeRouter()
        let now = Date()
        for _ in 0..<(IntelligenceRouter.failureLimit - 1) { r.recordFailure(AIError.timedOut, now: now) }
        XCTAssertLessThanOrEqual(r.disabledUntil, now)
        r.recordFailure(AIError.timedOut, now: now)
        XCTAssertGreaterThan(r.disabledUntil, now)
        XCTAssertFalse(r.aiUsable)
    }

    func testSuccessResetsFailureCount() {
        let r = makeRouter()
        r.recordFailure(AIError.timedOut)
        r.recordSuccess()
        XCTAssertEqual(r.consecutiveFailures, 0)
    }

    func testRewriteFallsBackToLocalFixWithoutAI() async {
        let r = makeRouter()
        r.settings.aiMode = .off
        let fix = await r.rewrite("teh", style: .fix)
        XCTAssertEqual(fix, .text("The", usedAI: false))
        let tone = await r.rewrite("teh", style: .formal)
        XCTAssertEqual(tone, .unavailable)
    }

    func testIsPlainWord() {
        XCTAssertTrue(IntelligenceRouter.isPlainWord("don't"))
        XCTAssertFalse(IntelligenceRouter.isPlainWord("two words"))
        XCTAssertFalse(IntelligenceRouter.isPlainWord(""))
    }

    func testWithTimeoutThrowsWhenTooSlow() async {
        do {
            _ = try await withTimeout(0.05) { try await Task.sleep(nanoseconds: 2_000_000_000); return 1 }
            XCTFail("expected timeout")
        } catch {
            XCTAssertEqual(error as? AIError, .timedOut)
        }
        let ok = try? await withTimeout(1) { 42 }
        XCTAssertEqual(ok, 42)
    }
}
