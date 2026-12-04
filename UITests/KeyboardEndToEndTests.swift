import XCTest

/// Drives the real keyboard extension with real touches and asserts the exact text it inserts.
final class KeyboardEndToEndTests: KeyboardUITestCase {

    /// Proves: the extension loads, draws its keys, and every letter key is on screen with a real frame.
    func testKeyboardIsOpenBoardAndAllKeysAreOnScreen() {
        let screen = XCUIScreen.main.screenshot().image.size
        for ch in "qwertyuiopasdfghjklzxcvbnm" {
            let k = key(String(ch))
            XCTAssertTrue(k.exists, "missing key \(ch)")
            XCTAssertGreaterThan(k.frame.width, 20, "key \(ch) too narrow")
            XCTAssertGreaterThan(k.frame.height, 30, "key \(ch) too short")
            XCTAssertLessThanOrEqual(k.frame.maxX, screen.width + 1)
        }
        for name in ["space", "delete", "shift", "123", "emoji", "return"] {
            XCTAssertTrue(key(name).exists, "missing key \(name)")
        }
        shot("01-keys")
    }

    /// Proves: tapping letter keys inserts text; auto-capitalisation at the start; lower case mid-sentence; space.
    func testLettersSpaceAndAutoCapitalisation() {
        type("hello")
        assertText("Hello")
        type(" world")
        assertText("Hello world")
        shot("02-letters")
    }

    /// Proves: shift capitalises exactly one following letter, then releases.
    func testShiftCapitalisesOneLetter() {
        type("hello ")
        assertText("Hello ")
        tapKey("shift")
        type("w")
        assertText("Hello W")
        type("o")
        assertText("Hello Wo")
    }

    /// Proves: double-space turns into ". " and the next letter is auto-capitalised.
    func testDoubleSpaceInsertsPeriodThenCapitalises() {
        type("hello")
        let space = key("space")
        XCTAssertTrue(space.waitForExistence(timeout: 5))
        // Two taps exactly 250 ms apart (a human double-space), synthesized as one event record. XCUIElement.tap()
        // waits for the app to settle between taps, which on a loaded CI simulator can exceed the 1 s window.
        let f = space.frame
        let p = NSValue(cgPoint: CGPoint(x: f.midX, y: f.midY))
        var err: NSString?
        XCTAssertTrue(OBSynthesizeTaps([p, p], 0.25, &err), "tap synthesizer failed: \(err ?? "?")")
        assertText("Hello. ")
        type("a")
        assertText("Hello. A")
    }

    /// Proves: backspace deletes one char, and holding it repeats.
    func testBackspaceAndRepeat() {
        type("hello")
        tapKey("delete")
        assertText("Hell")
        type("abcdefghijklmnop")
        let before = text.count
        let del = key("delete")
        XCTAssertTrue(del.waitForExistence(timeout: 5))
        del.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
        XCTAssertTrue(waitUntil { self.text.count <= before - 5 }, "holding delete did not repeat; text=\(text)")
        shot("03-after-delete-hold")
    }

    /// Proves: number and symbol modes switch, their keys insert, and ABC returns to letters.
    func testNumbersAndSymbols() {
        tapKey("123")
        XCTAssertTrue(key("1").waitForExistence(timeout: 5))
        shot("04-numbers")
        type("123")
        assertText("123")
        tapKey("#+=")
        XCTAssertTrue(key("[").waitForExistence(timeout: 5))
        shot("05-symbols")
        type("[")
        assertText("123[")
        tapKey("ABC")
        XCTAssertTrue(key("space").waitForExistence(timeout: 5))
        type("a")
        assertText("123[a")
    }

    /// Proves: obvious typo is autocorrected on space ("teh " -> "the ").
    func testAutocorrectFixesTypo() {
        type("go teh ")
        assertText("Go the ")
    }

    /// Proves: the suggestion bar shows candidates and tapping one replaces the word being typed.
    func testSuggestionBarTapInsertsSuggestion() {
        type("hel")
        let slot0 = element(ids: ["ob-suggestion-0"])
        XCTAssertTrue(slot0.waitForExistence(timeout: 8), "suggestion bar missing")
        XCTAssertTrue(waitUntil(8) { !slot0.label.isEmpty }, "no suggestion appeared for 'hel'")
        // Let async suggestion updates settle before reading the label.
        Thread.sleep(forTimeInterval: 0.8)
        let label = slot0.label
        shot("06-suggestions")
        XCTAssertFalse(label.isEmpty)
        slot0.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        assertText(label + " ")
    }

    /// Proves: long-press shows the accent strip, dragging to an option and releasing inserts it.
    func testLongPressAccent() {
        type("go ")
        assertText("Go ")
        let e = key("e")
        XCTAssertTrue(e.waitForExistence(timeout: 5))
        let start = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // The strip is clamped to the left edge for "e": option N is centred at x = 2 + 4 + 36N + 18.
        let targetX: CGFloat = 60 // second option: é
        let dest = start.withOffset(CGVector(dx: targetX - e.frame.midX, dy: -30))
        start.press(forDuration: 1.0, thenDragTo: dest, withVelocity: .slow, thenHoldForDuration: 0.4)
        assertText("Go é")
        shot("07-accent")
    }

    /// Proves: the emoji panel opens, an emoji inserts, and ABC returns to the letter keyboard.
    func testEmojiPanel() {
        tapKey("emoji")
        let back = app.buttons["ABC"]
        XCTAssertTrue(back.waitForExistence(timeout: 6), "emoji panel did not appear")
        XCTAssertFalse(key("space").exists, "letter keys should be hidden behind the emoji panel")
        shot("08-emoji-panel")
        let grin = app.staticTexts["😀"].firstMatch
        XCTAssertTrue(grin.waitForExistence(timeout: 6), "emoji not found in panel")
        grin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        assertText("😀")
        back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(key("space").waitForExistence(timeout: 6), "letters did not return after ABC")
    }

    /// Proves: return inserts a newline and the next letter is auto-capitalised.
    func testReturnInsertsNewline() {
        type("hello")
        tapKey("return")
        assertText("Hello\n")
        type("a")
        assertText("Hello\nA")
    }
}
