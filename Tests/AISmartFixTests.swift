import XCTest

final class AISmartFixTests: XCTestCase {
    func testDiffFindsSingleReplacementWithRange() {
        let edits = SmartFix.diff(original: "a b", corrected: "a c")
        XCTAssertEqual(edits, [WordEdit(range: 2..<3, original: "b", replacement: "c")])
    }

    func testTypoFixesAreAcceptedAndRoundTrip() {
        let original = "I cant belive teh weather is so nice today"
        let corrected = "I can't believe the weather is so nice today"
        let plan = SmartFix.plan(original: original, corrected: corrected)
        XCTAssertNil(plan.rejectionReason)
        XCTAssertEqual(plan.safeEdits.count, 3)
        XCTAssertEqual(plan.safeEdits.first, WordEdit(range: 2..<6, original: "cant", replacement: "can't"))
        let applied = SmartFix.apply(plan.safeEdits, to: original)
        XCTAssertEqual(applied.text, corrected)
        XCTAssertEqual(SmartFix.apply(applied.inverse, to: applied.text).text, original, "inverse edits must undo exactly")
    }

    func testCaseAndPunctuationEditsAreSafe() {
        let plan = SmartFix.plan(original: "i think so", corrected: "I think so.")
        XCTAssertEqual(plan.safeEdits.count, 2)
        XCTAssertEqual(SmartFix.apply(plan.safeEdits, to: "i think so").text, "I think so.")
    }

    func testContractionOfCapitalisedWordIsSafe() {
        let plan = SmartFix.plan(original: "Hello Im here", corrected: "Hello I'm here")
        XCTAssertEqual(plan.safeEdits.count, 1)
    }

    func testIdenticalOrEmptyOutputsProduceNothing() {
        XCTAssertTrue(SmartFix.plan(original: "same", corrected: "same").isEmpty)
        XCTAssertNil(SmartFix.plan(original: "same", corrected: "same").rejectionReason)
        XCTAssertEqual(SmartFix.plan(original: "same", corrected: "  ").rejectionReason, "empty")
        XCTAssertTrue(SmartFix.plan(original: "teh cat ", corrected: "the cat").safeEdits.count == 1)
    }

    func testChangedNumbersAreRejected() {
        let plan = SmartFix.plan(original: "I will arrive at 5 pm", corrected: "I will arrive at 6 pm")
        XCTAssertTrue(plan.isEmpty)
        XCTAssertEqual(plan.rejectedEdits.count, 1)
        XCTAssertEqual(plan.rejectionReason, "no low-risk edits")
    }

    func testChangedNamesAreRejected() {
        let plan = SmartFix.plan(original: "I met Jon yesterday at the park", corrected: "I met John yesterday at the park")
        XCTAssertTrue(plan.isEmpty)
        XCTAssertEqual(plan.rejectedEdits.first?.original, "Jon")
    }

    func testAddedWordsAreRejected() {
        let plan = SmartFix.plan(original: "we should go now", corrected: "we should really go now")
        XCTAssertTrue(plan.isEmpty)
    }

    func testTooManyChangesRejectsWholeRewrite() {
        let plan = SmartFix.plan(original: "teh cat sat on teh mat in teh sun with teh dog",
                                 corrected: "the cat sat on the mat in the sun with the dog")
        XCTAssertEqual(plan.rejectionReason, "too many changes")
        XCTAssertTrue(plan.safeEdits.isEmpty)
    }

    func testLengthRatioRejectsRewrites() {
        let plan = SmartFix.plan(original: "hello there my friend how are you doing today", corrected: "Greetings.")
        XCTAssertEqual(plan.rejectionReason, "length changed too much")
    }

    func testDistantWordSwapIsRejected() {
        let plan = SmartFix.plan(original: "the movie was great fun", corrected: "the movie was terrible")
        XCTAssertTrue(plan.isEmpty)
    }

    func testMixedPlanKeepsOnlySafeEdits() {
        let plan = SmartFix.plan(original: "teh train leaves at 5 today", corrected: "the train leaves at 6 today")
        XCTAssertEqual(plan.safeEdits.map(\.replacement), ["the"])
        XCTAssertEqual(plan.rejectedEdits.map(\.replacement), ["6"])
        XCTAssertEqual(SmartFix.apply(plan.safeEdits, to: "teh train leaves at 5 today").text, "the train leaves at 5 today")
    }

    func testLevenshtein() {
        XCTAssertEqual(SmartFix.levenshtein(Array("kitten"), Array("sitting")), 3)
        XCTAssertEqual(SmartFix.levenshtein([], Array("ab")), 2)
    }
}
