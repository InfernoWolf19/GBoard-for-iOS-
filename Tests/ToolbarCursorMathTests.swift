import XCTest

final class ToolbarCursorMathTests: XCTestCase {
    // MARK: drag distance -> offset

    func testOneCharacterPerTenPoints() {
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 0, applied: 0), 0)
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 9.9, applied: 0), 0)
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 10, applied: 0), 1)
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 25, applied: 0), 2)
        XCTAssertEqual(CursorMath.incrementalOffset(travel: -25, applied: 0), -2)
        XCTAssertEqual(CursorMath.incrementalOffset(travel: -9.9, applied: 0), 0)
    }

    func testOnlyTheNewPartIsReported() {
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 25, applied: 2), 0)
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 35, applied: 2), 1)
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 5, applied: 2), -2, "dragging back undoes the move")
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 0, applied: 0, pointsPerStep: 0), 0)
        XCTAssertEqual(CursorMath.incrementalOffset(travel: 40, applied: 0, pointsPerStep: 20), 2)
    }

    func testSummingIncrementsEqualsTotalTravel() {
        var applied = 0
        for x in stride(from: 0.0, through: 137.0, by: 3.0) {
            applied += CursorMath.incrementalOffset(travel: CGFloat(x), applied: applied)
        }
        XCTAssertEqual(applied, 13)
    }

    // MARK: words

    func testWordJumps() {
        XCTAssertEqual(CursorMath.wordOffset(before: "", after: "hello world", forward: true), 5)
        XCTAssertEqual(CursorMath.wordOffset(before: "", after: " world foo", forward: true), 6)
        XCTAssertEqual(CursorMath.wordOffset(before: "", after: "hello, world", forward: true), 5)
        XCTAssertEqual(CursorMath.wordOffset(before: "foo bar", after: "", forward: false), -3)
        XCTAssertEqual(CursorMath.wordOffset(before: "foo bar  ", after: "", forward: false), -5)
        XCTAssertEqual(CursorMath.wordOffset(before: "don't", after: "", forward: false), -5, "apostrophes stay inside words")
        XCTAssertEqual(CursorMath.wordOffset(before: nil, after: nil, forward: true), 0)
        XCTAssertEqual(CursorMath.wordOffset(before: nil, after: nil, forward: false), 0)
        XCTAssertEqual(CursorMath.wordOffset(before: "", after: "   ", forward: true), 3)
    }

    // MARK: lines

    func testColumnAndRestOfLine() {
        XCTAssertEqual(CursorMath.column(before: "ab\ncd"), 2)
        XCTAssertEqual(CursorMath.column(before: "abc"), 3)
        XCTAssertEqual(CursorMath.column(before: "abc\n"), 0)
        XCTAssertEqual(CursorMath.restOfLine(after: "ef\ngh"), 2)
        XCTAssertEqual(CursorMath.restOfLine(after: nil), 0)
        XCTAssertEqual(CursorMath.offset(for: .lineStart, before: "ab\ncd", after: "x"), -2)
        XCTAssertEqual(CursorMath.offset(for: .lineEnd, before: "ab", after: "ef\ngh"), 2)
    }

    func testDownKeepsTheColumnOrLandsAtTheEndOfAShorterLine() {
        XCTAssertEqual(CursorMath.verticalOffset(before: "ab", after: "cd\nefgh", down: true), 5) // col 2 of next line
        XCTAssertEqual(CursorMath.verticalOffset(before: "abcd", after: "\nxy", down: true), 3)   // short line: its end
        XCTAssertEqual(CursorMath.verticalOffset(before: "ab", after: "cd", down: true), 2, "no next line: end of text")
        XCTAssertEqual(CursorMath.verticalOffset(before: "", after: "ab\n\ncd", down: true), 3, "empty line below: its start")
    }

    func testUpKeepsTheColumnOrLandsAtTheEndOfAShorterLine() {
        XCTAssertEqual(CursorMath.verticalOffset(before: "ab\ncd", after: "", down: false), -3)    // col 2 of "ab"
        XCTAssertEqual(CursorMath.verticalOffset(before: "abcde\nxy", after: "", down: false), -6)  // col 2 of long line
        XCTAssertEqual(CursorMath.verticalOffset(before: "a\nxyz", after: "", down: false), -4)     // short line: its end
        XCTAssertEqual(CursorMath.verticalOffset(before: "abc", after: "", down: false), -3, "first line: start of text")
        XCTAssertEqual(CursorMath.verticalOffset(before: "ab\n", after: "", down: false), -3, "col 0 moves to col 0 above")
    }

    func testMovesAreZeroAtTheEdgesAndCountCharactersNotBytes() {
        XCTAssertEqual(CursorMath.offset(for: .left, before: "", after: "x"), 0)
        XCTAssertEqual(CursorMath.offset(for: .left, before: nil, after: nil), 0)
        XCTAssertEqual(CursorMath.offset(for: .right, before: "x", after: ""), 0)
        XCTAssertEqual(CursorMath.offset(for: .left, before: "a😀", after: ""), -1)
        XCTAssertEqual(CursorMath.offset(for: .wordLeft, before: "hi 😀", after: ""), -4, "emoji and space are skipped, then the word \"hi\"")
        XCTAssertTrue(CursorMove.up.needsContext)
        XCTAssertFalse(CursorMove.left.needsContext)
    }
}
