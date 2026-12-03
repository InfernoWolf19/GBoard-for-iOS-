import XCTest

/// Loads the bundled model straight from the repository checkout (tests don't bundle Resources/).
enum TestModel {
    static let url: URL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources").appendingPathComponent("openboard-en.oblm")
    static let shared: NgramModel? = NgramModel(contentsOf: url)
}

private func sentenceCtx(_ words: [String], start: Bool = false) -> TypingLogic.SentenceContext {
    TypingLogic.SentenceContext(words: words, atSentenceStart: start)
}

// MARK: - Binary format

final class NgramFormatTests: XCTestCase {
    private func le32(_ v: Int) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) } }
    private func pad4(_ b: [UInt8]) -> [UInt8] { b + [UInt8](repeating: 0, count: (4 - b.count % 4) % 4) }
    private func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            crc ^= UInt32(b)
            for _ in 0..<8 { crc = (crc & 1) != 0 ? (0xEDB8_8320 ^ (crc >> 1)) : (crc >> 1) }
        }
        return crc ^ 0xFFFF_FFFF
    }

    /// Writes a tiny model by hand, following the layout documented in tools/lm/lmformat.py (independent of the Python writer).
    /// words: <s>=0 a=1 b=2 c=3.  Bigrams: a->b q3, a->c q6, b->c q9.  Trigram: (<s> a)->b q2.
    private func tinyModel() -> Data {
        var wordBytes: [UInt8] = []
        var offs = [0]
        for w in ["<s>", "a", "b", "c"] { wordBytes += Array(w.utf8); offs.append(wordBytes.count) }
        var sections: [[UInt8]] = []
        sections.append(offs.flatMap { le32($0) })                       // wordOffsets
        sections.append(pad4(wordBytes))                                  // wordBytes
        sections.append(pad4([255, 10, 20, 30]))                          // uni
        sections.append(pad4([255, 12, 22, 32]))                          // cont
        sections.append([0, 0, 2, 3, 3].flatMap { le32($0) })            // bigIdx
        sections.append(pad4([2, 0, 3, 3, 0, 6, 3, 0, 9]))               // bigEnt (u16 id, u8 q)
        sections.append(le32((0 << 16) | 1))                              // triKeys
        sections.append([0, 1].flatMap { le32($0) })                      // triIdx
        sections.append(pad4([2, 0, 2]))                                  // triEnt
        var offsets: [Int] = []
        var off = 128
        for s in sections { offsets.append(off); off += s.count }
        let body = sections.flatMap { $0 }
        var head = [UInt8](repeating: 0, count: 128)
        func put(_ at: Int, _ v: Int) { head.replaceSubrange(at..<(at + 4), with: le32(v)) }
        head.replaceSubrange(0..<4, with: Array("OBLM".utf8))
        put(4, 1); put(8, 0); put(12, 4); put(16, 3); put(20, 1); put(24, 1); put(28, 30); put(32, 100)
        for (i, o) in offsets.enumerated() { put(40 + 4 * i, o) }
        put(76, off); put(80, Int(crc32(body)))
        return Data(head + body)
    }

    func testRoundTripOfHandWrittenModel() throws {
        let m = try XCTUnwrap(NgramModel(data: tinyModel()))
        XCTAssertEqual(m.vocabularySize, 4)
        XCTAssertEqual(m.bigramCount, 3)
        XCTAssertEqual(m.trigramCount, 1)
        XCTAssertTrue(m.verifyChecksum())
        XCTAssertTrue(m.contains("a")); XCTAssertTrue(m.contains("C")); XCTAssertFalse(m.contains("d"))
        XCTAssertEqual(try XCTUnwrap(m.unigramLogProb("c")), -1.0, accuracy: 1e-9)
        // bigram hit with a 1-word context: no backoff penalty
        XCTAssertEqual(m.logProb(of: "b", given: ["a"]), -0.1, accuracy: 1e-9)
        XCTAssertEqual(m.logProb(of: "c", given: ["a"]), -0.2, accuracy: 1e-9)
        // trigram hit
        XCTAssertEqual(m.logProb(of: "b", given: ["<s>", "a"]), -2.0 / 30, accuracy: 1e-9)
        // trigram context exists but not this word: back off to the bigram
        XCTAssertEqual(m.logProb(of: "c", given: ["<s>", "a"]), NgramModel.backoffLog10 - 0.2, accuracy: 1e-9)
        // no n-gram: back off to the continuation unigram
        XCTAssertEqual(m.logProb(of: "a", given: ["b"]), NgramModel.backoffLog10 - 12.0 / 30, accuracy: 1e-9)
        XCTAssertEqual(m.logProb(of: "zzz", given: ["a"]), NgramModel.unknownLogProb, accuracy: 1e-9)
        let next = m.nextWords(context: ["a"], limit: 2)
        XCTAssertEqual(next.map { $0.word }, ["b", "c"])
        XCTAssertEqual(m.nextWords(context: ["a"], prefix: "c", limit: 3).map { $0.word }, ["c"])
        XCTAssertEqual(m.completions(prefix: "b", limit: 3).map { $0.word }, ["b"])
        // unknown context word discards older context
        XCTAssertEqual(m.logProb(of: "b", given: ["zzz", "a"]), -0.1, accuracy: 1e-9)
    }

    func testChecksumDetectsCorruption() throws {
        var bytes = [UInt8](tinyModel())
        bytes[bytes.count - 1] ^= 0xFF
        let m = try XCTUnwrap(NgramModel(data: Data(bytes)))
        XCTAssertFalse(m.verifyChecksum())
    }

    func testRejectsInvalidData() {
        XCTAssertNil(NgramModel(data: Data()))
        XCTAssertNil(NgramModel(data: Data(repeating: 0, count: 200)))
        var bytes = [UInt8](tinyModel())
        XCTAssertNil(NgramModel(data: Data(bytes.dropLast(4))))      // truncated
        bytes[0] = 0x58
        XCTAssertNil(NgramModel(data: Data(bytes)))                  // bad magic
        var future = [UInt8](tinyModel())
        future[4] = 2
        XCTAssertNil(NgramModel(data: Data(future)))                 // unsupported version
        XCTAssertNil(NgramModel(contentsOf: URL(fileURLWithPath: "/nonexistent/model.oblm")))
    }

    func testBundledModelIsWellFormedAndWithinBudget() throws {
        let m = try XCTUnwrap(TestModel.shared, "Resources/openboard-en.oblm must exist")
        XCTAssertTrue(m.verifyChecksum())
        XCTAssertGreaterThanOrEqual(m.vocabularySize, 30_000)
        XCTAssertLessThanOrEqual(m.vocabularySize, 50_000)
        XCTAssertGreaterThan(m.bigramCount, 300_000)
        XCTAssertGreaterThan(m.trigramCount, 150_000)
        XCTAssertLessThanOrEqual(m.fileSize, 4_200_000, "model must stay within the ~4 MB budget")
        for w in ["the", "lol", "omw", "don't", "i'm", "you're", "gonna", "thanks", "idk"] {
            XCTAssertTrue(m.contains(w), "\(w) should be in the vocabulary")
        }
    }
}

// MARK: - Context sensitivity

final class ContextAwareEngineTests: XCTestCase {
    private func engine(model: NgramModel?, user: UserLanguageModel = UserLanguageModel(fileURL: nil)) -> LocalEngine {
        LocalEngine(spell: FakeSpell(dictionary: []), user: user, model: model)
    }

    func testNextWordAfterThankIsYou() throws {
        let m = try XCTUnwrap(TestModel.shared)
        XCTAssertEqual(m.nextWords(context: ["thank"], limit: 3).first?.word, "you")
        let e = engine(model: m)
        XCTAssertEqual(e.suggestions(prefix: "", context: sentenceCtx(["thank"]), personalWords: []).first, "you")
        XCTAssertEqual(e.suggestions(prefix: "y", context: sentenceCtx(["thank"]), personalWords: []).first, "you")
    }

    func testNextWordAfterILoveIsPlausible() throws {
        let e = engine(model: try XCTUnwrap(TestModel.shared))
        let s = e.suggestions(prefix: "", context: sentenceCtx(["i", "love"]), personalWords: [])
        XCTAssertEqual(s.count, 3)
        XCTAssertTrue(s.contains("you"), "got \(s)")
        let hows = e.suggestions(prefix: "", context: sentenceCtx(["how", "are"]), personalWords: [])
        XCTAssertEqual(hows.first, "you", "got \(hows)")
    }

    func testSentenceStartSuggestionsAreCapitalised() throws {
        let e = engine(model: try XCTUnwrap(TestModel.shared))
        let s = e.suggestions(prefix: "", context: sentenceCtx([], start: true), personalWords: [])
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s.first, "I")
        XCTAssertTrue(s.allSatisfy { $0.first?.isUppercase == true }, "got \(s)")
    }

    func testSamePrefixRanksDifferentlyByPreviousWords() throws {
        let e = engine(model: try XCTUnwrap(TestModel.shared))
        let goingTo = e.suggestions(prefix: "b", context: sentenceCtx(["going", "to"]), personalWords: [])
        let bigB = e.suggestions(prefix: "b", context: sentenceCtx(["the", "big"]), personalWords: [])
        XCTAssertEqual(goingTo.first, "be", "got \(goingTo)")
        XCTAssertNotEqual(bigB.first, "be", "got \(bigB)")
        XCTAssertNotEqual(goingTo, bigB)

        let wantTo = e.suggestions(prefix: "s", context: sentenceCtx(["i", "want", "to"]), personalWords: [])
        let theBig = e.suggestions(prefix: "s", context: sentenceCtx(["the", "big"]), personalWords: [])
        XCTAssertEqual(wantTo.first, "see", "got \(wantTo)")
        XCTAssertNotEqual(theBig.first, "see", "got \(theBig)")

        let happy = e.suggestions(prefix: "b", context: sentenceCtx(["happy"]), personalWords: [])
        XCTAssertEqual(happy.first, "birthday", "got \(happy)")
        let good = e.suggestions(prefix: "m", context: sentenceCtx(["good"]), personalWords: [])
        XCTAssertEqual(good.first, "morning", "got \(good)")
    }

    func testPrefixCompletionKeepsTypedCapitalisation() throws {
        let e = engine(model: try XCTUnwrap(TestModel.shared))
        let s = e.suggestions(prefix: "Thank", context: sentenceCtx([], start: true), personalWords: [])
        XCTAssertTrue(s.allSatisfy { $0.first?.isUppercase == true }, "got \(s)")
        XCTAssertTrue(s.contains("Thanks"), "got \(s)")
    }

    func testChatVocabularyIsCovered() throws {
        let e = engine(model: try XCTUnwrap(TestModel.shared))
        XCTAssertNotNil(TestModel.shared?.unigramLogProb("lol"))
        XCTAssertTrue(e.suggestions(prefix: "om", context: sentenceCtx([], start: true), personalWords: [], limit: 8).contains("omw"))
        XCTAssertTrue(e.suggestions(prefix: "gon", context: sentenceCtx(["i'm"]), personalWords: []).contains("gonna"))
    }

    func testTypoSuggestionsFromPrefixTyposAreKeyboardAware() throws {
        let e = engine(model: try XCTUnwrap(TestModel.shared))
        XCTAssertTrue(e.suggestions(prefix: "teh", context: sentenceCtx([]), personalWords: [], limit: 5).contains("the"))
        XCTAssertTrue(e.suggestions(prefix: "wolrd", context: sentenceCtx(["the"]), personalWords: [], limit: 5).contains("world"))
    }
}

// MARK: - Personalisation outweighs the base model

final class PersonalisationTests: XCTestCase {
    func testLearnedNextWordEventuallyBeatsBundledModel() throws {
        let m = try XCTUnwrap(TestModel.shared)
        let user = UserLanguageModel(fileURL: nil)
        let e = LocalEngine(spell: FakeSpell(dictionary: []), user: user, model: m)
        let ctx = sentenceCtx(["thank"])
        XCTAssertEqual(e.suggestions(prefix: "y", context: ctx, personalWords: []).first, "you")
        for _ in 0..<2 { user.observe(text: "thank yoda") }
        XCTAssertEqual(e.suggestions(prefix: "y", context: ctx, personalWords: []).first, "you", "two uses must not yet override")
        for _ in 0..<30 { user.observe(text: "thank yoda") }
        XCTAssertEqual(e.suggestions(prefix: "y", context: ctx, personalWords: []).first, "yoda")
    }

    func testLearnedWordRanksFirstForItsPrefix() throws {
        let m = try XCTUnwrap(TestModel.shared)
        let user = UserLanguageModel(fileURL: nil)
        let e = LocalEngine(spell: FakeSpell(dictionary: []), user: user, model: m)
        let ctx = sentenceCtx(["i"])
        XCTAssertNotEqual(e.suggestions(prefix: "qu", context: ctx, personalWords: []).first, "quokka")
        for _ in 0..<200 { user.observe(word: "quokka", previous: nil) }
        XCTAssertEqual(e.suggestions(prefix: "qu", context: ctx, personalWords: []).first, "quokka")
    }

    func testPersonalWordsAppearForTheirPrefixAndKeepCapitals() throws {
        let m = try XCTUnwrap(TestModel.shared)
        let e = LocalEngine(spell: FakeSpell(dictionary: []), user: UserLanguageModel(fileURL: nil), model: m)
        let s = e.suggestions(prefix: "Siob", context: sentenceCtx([], start: true), personalWords: ["Siobhan"])
        XCTAssertEqual(s.first, "Siobhan")
    }
}

// MARK: - Real-word errors and proper handling

final class RealWordCorrectionTests: XCTestCase {
    private var engine: LocalEngine!
    override func setUpWithError() throws {
        engine = LocalEngine(spell: FakeSpell(dictionary: ["store", "world"]), user: UserLanguageModel(fileURL: nil),
                             model: try XCTUnwrap(TestModel.shared))
    }

    private func fix(_ s: String, _ level: AutocorrectLevel = .gentle) -> String { engine.fixSpelling(in: s, level: level, personalWords: []) }

    func testConfusionSetFixesWithBothSidesOfContext() {
        XCTAssertEqual(fix("Is that you're car?"), "Is that your car?")
        XCTAssertEqual(fix("Their going to be late."), "They're going to be late.")
        XCTAssertEqual(fix("I have more then enough."), "I have more than enough.")
        XCTAssertEqual(fix("Its a nice day."), "It's a nice day.")
        XCTAssertEqual(fix("I want too go home."), "I want to go home.")
        XCTAssertEqual(fix("Your welcome."), "You're welcome.")
        XCTAssertEqual(fix("I don't want to loose my job."), "I don't want to lose my job.")
        XCTAssertEqual(fix("I think its going to rain."), "I think it's going to rain.")
        XCTAssertEqual(fix("I will be their soon."), "I will be there soon.")
        XCTAssertEqual(fix("Lets go."), "Let's go.")
        XCTAssertEqual(fix("I think your right."), "I think you're right.")
        XCTAssertEqual(fix("It will effect my grade."), "It will affect my grade.")
    }

    func testCorrectTextIsNeverChanged() {
        let correct = [
            "Is that your car?", "They're going to be late.", "I have more than enough.", "It's a nice day.",
            "I want to go home too.", "You're welcome.", "I don't want to lose my job.", "The dog wants its food.",
            "I put the books over there.", "Their house is big.", "She is taller than me.", "First we eat then we go.",
            "Two of them are here.", "Where are you going?", "We were there yesterday.", "I love you too.",
            "It is too late.", "I have to go to the store.", "Who's there?", "Whose book is this?", "I will see you there.",
            "Thanks for the advice.", "He is quite tired.", "Please be quiet.", "I can't hear you.",
            "I don't know whether he will come.", "She turned off the light.", "Let's go.", "You're the best.",
            "The weather is nice.", "What is the effect of this?",
        ]
        for s in correct { XCTAssertEqual(fix(s), s, "must not change correct text") ; XCTAssertEqual(fix(s, .aggressive), s, "aggressive must not change: \(s)") }
    }

    func testLeftContextOnlyFixesAreConservative() {
        // While typing, only the left context is known.
        let moreThen = engine.correction(for: "then", context: sentenceCtx(["i", "have", "more"]), level: .gentle, personalWords: [])
        XCTAssertEqual(moreThen, "than")
        XCTAssertNil(engine.correction(for: "then", context: sentenceCtx(["first", "we", "eat"]), level: .gentle, personalWords: []))
        // "your" after "is that" is genuinely ambiguous without the next word: leave it.
        XCTAssertNil(engine.correction(for: "your", context: sentenceCtx(["is", "that"]), level: .gentle, personalWords: []))
        XCTAssertNil(engine.correction(for: "there", context: sentenceCtx(["over"]), level: .gentle, personalWords: []))
        XCTAssertNil(engine.correction(for: "to", context: sentenceCtx(["i", "want"]), level: .gentle, personalWords: []))
        XCTAssertNil(engine.correction(for: "then", context: sentenceCtx(["more"]), level: .off, personalWords: []))
    }

    func testRetroactiveFixUsesFollowingWords() {
        let c = engine.correction(for: "your", context: sentenceCtx(["i", "think"]), rightContext: ["right"], level: .gentle, personalWords: [])
        XCTAssertEqual(c, "you're")
    }

    func testContractionsWithoutApostrophe() {
        XCTAssertEqual(engine.correction(for: "dont", context: sentenceCtx(["i"]), level: .gentle, personalWords: []), "don't")
        XCTAssertEqual(engine.correction(for: "Dont", context: sentenceCtx([], start: true), level: .gentle, personalWords: []), "Don't")
        XCTAssertEqual(engine.correction(for: "im", context: sentenceCtx(["so"]), level: .gentle, personalWords: []), "I'm")
        XCTAssertEqual(fix("i dont know."), "I don't know.")
    }

    func testTypoCorrectionUsesKeyboardModel() {
        XCTAssertEqual(fix("I went to the stroe."), "I went to the store.")
        XCTAssertEqual(engine.correction(for: "wolrd", context: sentenceCtx(["the"]), level: .gentle, personalWords: []), "world")
    }

    func testNeverCorrectNamesUrlsEmailsNumbersCapsOrRepeatedWords() {
        let ctx = sentenceCtx(["i", "met"])
        for w in ["NASA", "iPhone", "McDonald", "https://exmple.com", "john@exmple.com", "wolrd123", "12345", "#wolrd", "@wolrd"] {
            XCTAssertNil(engine.correction(for: w, context: ctx, level: .aggressive, personalWords: []), w)
        }
        XCTAssertNil(engine.correction(for: "Wolrd", context: sentenceCtx(["i", "met"]), level: .aggressive, personalWords: []), "capitalised mid-sentence = name")
        XCTAssertNil(engine.correction(for: "wolrd", context: sentenceCtx(["wolrd", "is"]), level: .gentle, personalWords: []), "already repeated by the user")
        XCTAssertNil(engine.correction(for: "wolrd", context: ctx, level: .gentle, personalWords: ["Wolrd"]))
        XCTAssertEqual(engine.correction(for: "wolrd", context: ctx, level: .gentle, personalWords: []), "world")
        // learned words stay
        let user = UserLanguageModel(fileURL: nil)
        let e2 = LocalEngine(spell: FakeSpell(dictionary: []), user: user, model: TestModel.shared)
        user.observe(word: "wolrd", previous: nil, weight: 2)
        XCTAssertNil(e2.correction(for: "wolrd", context: ctx, level: .gentle, personalWords: []))
    }

    func testRealWordCorrectionOffWhenAutocorrectOff() {
        // (fixSpelling is an explicit user action and treats .off as .gentle; the live correction path honours .off.)
        XCTAssertNil(engine.correction(for: "their", context: sentenceCtx([], start: true), rightContext: ["going", "to"], level: .off, personalWords: []))
        XCTAssertEqual(engine.correction(for: "their", context: sentenceCtx([], start: true), rightContext: ["going", "to"], level: .gentle, personalWords: []), "they're")
    }
}

// MARK: - Fallback without a model

final class NoModelFallbackTests: XCTestCase {
    func testEngineWorksWithoutModelFile() {
        let user = UserLanguageModel(fileURL: nil)
        let e = LocalEngine(spell: FakeSpell(dictionary: ["the"], guesses: ["teh": ["the"]]), user: user, model: nil)
        XCTAssertNil(e.model)
        XCTAssertEqual(e.suggestions(prefix: "", context: sentenceCtx(["thank"]), personalWords: []).first, "you")
        XCTAssertFalse(e.suggestions(prefix: "", context: sentenceCtx([], start: true), personalWords: []).isEmpty)
        XCTAssertEqual(e.correction(for: "teh", context: sentenceCtx(["i"]), level: .gentle, personalWords: []), "the")
        XCTAssertEqual(String(e.fixSpelling(in: "teh cat", personalWords: []).prefix(3)), "The")
        // Real-word fixes need the model: without it, nothing changes.
        XCTAssertEqual(e.fixSpelling(in: "Their going.", personalWords: []), "Their going.")
    }

    func testMissingFileYieldsNilModel() {
        XCTAssertNil(NgramModel(contentsOf: URL(fileURLWithPath: "/definitely/not/here.oblm")))
    }
}

// MARK: - Speed

final class LanguageModelLatencyTests: XCTestCase {
    func testLookupsAreFast() throws {
        let m = try XCTUnwrap(TestModel.shared)
        let words = ["the", "thank", "you", "love", "going", "to", "be", "lol", "omw", "weather"]
        var sink = 0.0
        let start = Date()
        for i in 0..<5000 {
            sink += m.logProb(of: words[i % words.count], given: [words[(i + 3) % words.count], words[(i + 7) % words.count]])
        }
        let t = Date().timeIntervalSince(start)
        print("LM-LATENCY 5000 logProb lookups: \(Int(t * 1000)) ms (\(Int(t * 1e6 / 5000)) us each)")
        XCTAssertLessThan(t, 3.0, "5000 trigram-backoff lookups should take far less than 3 s even in a debug build")
        XCTAssertLessThan(sink, 0)
    }

    func testKeystrokeSuggestionsAreFast() throws {
        let m = try XCTUnwrap(TestModel.shared)
        let e = LocalEngine(spell: FakeSpell(dictionary: []), user: UserLanguageModel(fileURL: nil), model: m)
        let contexts: [[String]] = [["thank"], ["i", "love"], ["going", "to"], ["see", "you"], ["what", "time"], []]
        let prefixes = ["", "t", "th", "tha", "b", "s", "pr", "wolrd", "teh", "unbel"]
        let n = 1000
        var produced = 0
        let start = Date()
        for i in 0..<n {
            produced += e.suggestions(prefix: prefixes[i % prefixes.count], context: sentenceCtx(contexts[i % contexts.count]),
                                      personalWords: []).count
        }
        let t = Date().timeIntervalSince(start)
        print("LM-LATENCY \(n) engine.suggestions calls (mixed prefixes incl. typos): \(Int(t * 1000)) ms, avg \(t * 1000 / Double(n)) ms")
        XCTAssertGreaterThan(produced, n)
        // Budget is 8 ms per keystroke on device; the CI simulator on a shared runner gets a little headroom.
        XCTAssertLessThan(t / Double(n), 0.012)
    }

    func testCorrectionsAreFast() throws {
        let m = try XCTUnwrap(TestModel.shared)
        let e = LocalEngine(spell: FakeSpell(dictionary: []), user: UserLanguageModel(fileURL: nil), model: m)
        let typos = ["wolrd", "teh", "recieve", "beacuse", "thnks", "goign", "freind", "definately", "adress", "tommorow"]
        let n = 200
        let start = Date()
        for i in 0..<n { _ = e.correction(for: typos[i % typos.count], context: sentenceCtx(["the"]), level: .aggressive, personalWords: []) }
        let t = Date().timeIntervalSince(start)
        print("LM-LATENCY \(n) aggressive corrections: \(Int(t * 1000)) ms, avg \(t * 1000 / Double(n)) ms")
        // Rare path (only for words the vocabulary lacks); aggressive mode scans neighbouring-key first letters too.
        XCTAssertLessThan(t / Double(n), 0.05, "optimised build: a correction runs on the space-bar path and must stay well under a frame budget on a phone")
    }

    func testMemoryMappedModelIsNotCopiedIntoHeap() throws {
        // Loading must be near-instant: nothing is parsed up front.
        let start = Date()
        let m = try XCTUnwrap(NgramModel(contentsOf: TestModel.url))
        let t = Date().timeIntervalSince(start)
        print("LM-LATENCY load: \(Int(t * 1000)) ms")
        XCTAssertLessThan(t, 0.5)
        XCTAssertGreaterThan(m.vocabularySize, 0)
    }
}
