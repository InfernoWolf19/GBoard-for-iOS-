import XCTest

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
