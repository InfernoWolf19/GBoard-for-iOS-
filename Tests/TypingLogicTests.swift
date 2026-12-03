import XCTest
import UIKit

final class TypingLogicTests: XCTestCase {
    func testCurrentWord() {
        XCTAssertEqual(TypingLogic.currentWord(before: "hello wor"), "wor")
        XCTAssertEqual(TypingLogic.currentWord(before: "hello "), "")
        XCTAssertEqual(TypingLogic.currentWord(before: "don'"), "don'")
        XCTAssertEqual(TypingLogic.currentWord(before: nil), "")
    }

    func testSentenceCapitalization() {
        let t = UITextAutocapitalizationType.sentences
        XCTAssertTrue(TypingLogic.shouldCapitalize(before: nil, type: t))
        XCTAssertTrue(TypingLogic.shouldCapitalize(before: "Hi. ", type: t))
        XCTAssertTrue(TypingLogic.shouldCapitalize(before: "Hi!\n", type: t))
        XCTAssertFalse(TypingLogic.shouldCapitalize(before: "Hi", type: t))
        XCTAssertFalse(TypingLogic.shouldCapitalize(before: "Hi, ", type: t))
        XCTAssertFalse(TypingLogic.shouldCapitalize(before: "Hi.", type: t))
    }

    func testOtherCapitalizationModes() {
        XCTAssertFalse(TypingLogic.shouldCapitalize(before: nil, type: .none))
        XCTAssertTrue(TypingLogic.shouldCapitalize(before: "abc", type: .allCharacters))
        XCTAssertTrue(TypingLogic.shouldCapitalize(before: "abc ", type: .words))
        XCTAssertFalse(TypingLogic.shouldCapitalize(before: "abc", type: .words))
    }

    func testDoubleSpacePeriod() {
        XCTAssertTrue(TypingLogic.allowsDoubleSpacePeriod(before: "hello "))
        XCTAssertFalse(TypingLogic.allowsDoubleSpacePeriod(before: "hello. "))
        XCTAssertFalse(TypingLogic.allowsDoubleSpacePeriod(before: "hello"))
        XCTAssertFalse(TypingLogic.allowsDoubleSpacePeriod(before: " "))
    }

    func testMatchCase() {
        XCTAssertEqual(TypingLogic.matchCase(of: "Teh", for: "the"), "The")
        XCTAssertEqual(TypingLogic.matchCase(of: "teh", for: "the"), "the")
    }

    func testLayoutRowWeightsSumToTen() {
        for mode in [KeyboardMode.letters, .numbers, .symbols] {
            for globe in [true, false] {
                for row in KeyboardLayout.rows(for: mode, showsGlobe: globe, showsNumberRow: true) {
                    XCTAssertEqual(row.reduce(0) { $0 + $1.weight }, 10, accuracy: 0.001, "\(mode) globe=\(globe)")
                }
            }
        }
    }

    func testSuggestionEngineBasics() {
        let engine = SuggestionEngine()
        XCTAssertTrue(engine.suggestions(for: "").isEmpty)
        XCTAssertNil(engine.correction(for: "hello"))
        XCTAssertNil(engine.correction(for: "it"))
    }

    func testProbeReturnsStatusWithoutCrashing() async {
        let result = await AppleModelProbe.run(process: "test")
        XCTAssertTrue(result.hasPrefix("[test]"))
    }
}
