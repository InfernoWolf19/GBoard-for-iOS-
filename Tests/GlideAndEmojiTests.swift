import XCTest
import UIKit

private struct FixedLexicon: GlideLexicon {
    let words: [String]
    func candidateWords(first: Character, last: Character, sequence: [Character], variants: [String]) -> [String] { words }
}

final class GlideDecoderTests: XCTestCase {
    /// QWERTY key centres in points, built from the same geometry the typo model uses.
    private var centers: [String: CGPoint] {
        var out: [String: CGPoint] = [:]
        for (ch, pos) in KeyboardGeometry.positions {
            out[String(ch)] = CGPoint(x: 20 + pos.x * 36, y: 25 + pos.y * 50)
        }
        return out
    }
    private let keyWidth: CGFloat = 34

    /// A finger path through a word's key centres, with a little deterministic wobble.
    private func path(for word: String, wobble: CGFloat = 3) -> [CGPoint] {
        var pts: [CGPoint] = []
        var last: Character?
        for ch in word where ch != last {
            if let c = centers[String(ch)] { pts.append(c) }
            last = ch
        }
        var out: [CGPoint] = []
        for i in 0..<(pts.count - 1) {
            for step in 0..<12 {
                let t = CGFloat(step) / 12
                let jitter = CGFloat((i * 7 + step * 3) % 5 - 2) / 2 * wobble
                out.append(CGPoint(x: pts[i].x + (pts[i + 1].x - pts[i].x) * t + jitter,
                                   y: pts[i].y + (pts[i + 1].y - pts[i].y) * t - jitter))
            }
        }
        out.append(pts[pts.count - 1])
        return out
    }

    func testResampleKeepsEndpointsAndCount() {
        let r = GlideDecoder.resample([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)], count: 21)
        XCTAssertEqual(r.count, 21)
        XCTAssertEqual(r.first, CGPoint(x: 0, y: 0))
        XCTAssertEqual(r.last!.x, 100, accuracy: 0.001)
        XCTAssertEqual(r.last!.y, 100, accuracy: 0.001)
        XCTAssertEqual(r[10].x, 100, accuracy: 0.5) // halfway along total length 200 is the corner
    }

    func testResampleDegenerateInputs() {
        XCTAssertTrue(GlideDecoder.resample([]).isEmpty)
        XCTAssertEqual(GlideDecoder.resample([CGPoint(x: 5, y: 5)], count: 4).count, 4)
        XCTAssertEqual(GlideDecoder.resample([CGPoint(x: 5, y: 5), CGPoint(x: 5, y: 5)], count: 4).count, 4)
    }

    func testKeySequenceStartsAndEndsOnTheRightKeys() {
        let seq = GlideDecoder.keySequence(path: path(for: "hello"), centers: centers)
        XCTAssertEqual(seq.first, "h")
        XCTAssertEqual(seq.last, "o")
        XCTAssertTrue(seq.contains("e"))
    }

    func testVariantsIncludeOriginalAndDroppedLetters() {
        let v = GlideDecoder.variants(from: Array("abcd"))
        XCTAssertEqual(v.first, "abcd")
        XCTAssertTrue(v.contains("acd"))
        XCTAssertTrue(v.contains("abd"))
        XCTAssertTrue(v.contains("ad"))
        XCTAssertEqual(Set(v).count, v.count)
        XCTAssertLessThanOrEqual(GlideDecoder.variants(from: Array("abcdefghijkl")).count, 40)
    }

    func testIdealPathCollapsesDoubleLettersAndFailsOnUnknownKeys() {
        XCTAssertEqual(GlideDecoder.idealPath(for: "hello", centers: centers)?.count, 4)
        XCTAssertNil(GlideDecoder.idealPath(for: "h3llo", centers: ["h": .zero]))
        XCTAssertEqual(GlideDecoder.idealPath(for: "a", centers: centers)?.count, 2)
    }

    func testDecodesTheIntendedWord() {
        let lexicon = FixedLexicon(words: ["hello", "hells", "jello", "hola", "hullo", "hero"])
        let result = GlideDecoder.decode(path: path(for: "hello"), centers: centers, keyWidth: keyWidth, lexicon: lexicon)
        XCTAssertEqual(result.first?.word, "hello")
        XCTAssertFalse(result.contains { $0.word == "jello" }) // wrong first letter
        XCTAssertFalse(result.contains { $0.word == "hells" }) // wrong last letter
    }

    func testShapeSeparatesSimilarWords() {
        let lexicon = FixedLexicon(words: ["world", "would", "wild", "word"])
        let result = GlideDecoder.decode(path: path(for: "world"), centers: centers, keyWidth: keyWidth, lexicon: lexicon)
        XCTAssertEqual(result.first?.word, "world")
        let other = GlideDecoder.decode(path: path(for: "would"), centers: centers, keyWidth: keyWidth, lexicon: lexicon)
        XCTAssertEqual(other.first?.word, "would")
    }

    func testPriorBreaksNearTies() {
        // 'ad' vs 'aid' differ by one intermediate key; with a path that skims i, the prior decides.
        let lexicon = FixedLexicon(words: ["sad", "said"])
        let p = path(for: "sad")
        let preferSaid = GlideDecoder.decode(path: p, centers: centers, keyWidth: 500, lexicon: lexicon,
                                             prior: { $0 == "said" ? 100 : 0 })
        XCTAssertEqual(preferSaid.first?.word, "said")
        let preferSad = GlideDecoder.decode(path: p, centers: centers, keyWidth: 500, lexicon: lexicon,
                                            prior: { $0 == "sad" ? 100 : 0 })
        XCTAssertEqual(preferSad.first?.word, "sad")
    }

    func testFarWordsRankBelowNearOnesAndStrictCutoffDropsThem() {
        let lexicon = FixedLexicon(words: ["hello", "hxxxxo"])
        let p = path(for: "hello")
        let ranked = GlideDecoder.decode(path: p, centers: centers, keyWidth: keyWidth, lexicon: lexicon)
        XCTAssertEqual(ranked.first?.word, "hello")
        if let far = ranked.first(where: { $0.word == "hxxxxo" }), let near = ranked.first {
            XCTAssertGreaterThan(far.shape, near.shape)
        }
        let strict = GlideDecoder.decode(path: p, centers: centers, keyWidth: keyWidth, lexicon: lexicon, maxShape: 0.9)
        XCTAssertEqual(strict.map(\.word), ["hello"])
    }

    func testEmptyPathOrKeyWidthReturnsNothing() {
        let lexicon = FixedLexicon(words: ["hello"])
        XCTAssertTrue(GlideDecoder.decode(path: [], centers: centers, keyWidth: keyWidth, lexicon: lexicon).isEmpty)
        XCTAssertTrue(GlideDecoder.decode(path: path(for: "hello"), centers: centers, keyWidth: 0, lexicon: lexicon).isEmpty)
    }

    func testSpellLexiconFindsWordsFromNoisySequence() {
        let spell = FakeSpell(dictionary: ["hello", "help"], guesses: ["helo": ["hello", "help"]])
        let lex = SpellGlideLexicon(spell: spell, user: UserLanguageModel(fileURL: nil))
        let words = lex.candidateWords(first: "h", last: "o", sequence: Array("helo"), variants: ["helo"])
        XCTAssertTrue(words.contains("hello"))
    }

    /// Regression: a real swipe crosses many keys between letters, so guessing from the swept sequence finds nothing;
    /// words must be found by prefix enumeration and ranked by shape.
    func testNoisySweptSequenceStillFindsTheWordByPrefix() {
        let spell = FakeSpell(dictionary: ["hello", "help", "hero", "hollow"], guesses: [:])
        let lex = SpellGlideLexicon(spell: spell, user: UserLanguageModel(fileURL: nil))
        // The finger crossed g,t,r on the way from h to e, so the sequence is not 'helo'.
        let words = lex.candidateWords(first: "h", last: "o", sequence: Array("hgtrelkio"), variants: ["hgtrelkio"])
        XCTAssertTrue(words.contains("hello"))
        XCTAssertTrue(words.contains("hero"))
        XCTAssertFalse(words.contains("help"), "last letter must match")
    }
}

final class EmojiTests: XCTestCase {
    func testCategoriesAreNonEmptyWithoutDuplicates() {
        XCTAssertGreaterThanOrEqual(EmojiData.categories.count, 8)
        for c in EmojiData.categories {
            XCTAssertFalse(c.emojis.isEmpty, c.id)
            XCTAssertEqual(Set(c.emojis).count, c.emojis.count, "duplicates in \(c.id)")
        }
        XCTAssertEqual(Set(EmojiData.categories.map(\.id)).count, EmojiData.categories.count)
    }

    func testRecentsMoveToFrontAndCap() {
        var list: [String] = []
        for e in ["😀", "😂", "😀"] { list = EmojiRecents.adding(e, to: list) }
        XCTAssertEqual(list, ["😀", "😂"])
        for i in 0..<40 { list = EmojiRecents.adding("e\(i)", to: list) }
        XCTAssertEqual(list.count, EmojiRecents.maxCount)
        XCTAssertEqual(list.first, "e39")
    }

    func testRecentsPersistence() {
        let d = UserDefaults(suiteName: "openboard.tests.emoji")!
        d.removePersistentDomain(forName: "openboard.tests.emoji")
        EmojiRecents.save(["🔥"], to: d)
        XCTAssertEqual(EmojiRecents.load(from: d), ["🔥"])
    }

    func testBottomRowWeightsStillSumToTen() {
        for globe in [true, false] {
            let bottom = KeyboardLayout.rows(for: .letters, showsGlobe: globe).last!
            XCTAssertEqual(bottom.reduce(0) { $0 + $1.weight }, 10, accuracy: 0.001)
            XCTAssertTrue(bottom.contains(.key(.emoji, weight: globe ? 1.0 : 1.25)))
        }
    }
}
