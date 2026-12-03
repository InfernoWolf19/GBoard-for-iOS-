import XCTest

/// Base class for end-to-end tests that drive the REAL OpenBoard keyboard extension inside the simulator.
/// The extension must already be enabled in the simulator (scripts/e2e-simulator.sh does that); if it is not,
/// `focusAndShowOpenBoard()` fails loudly rather than silently testing the stock keyboard.
class KeyboardUITestCase: XCTestCase {
    var app: XCUIApplication!
    var textView: XCUIElement { app.textViews["uitest.textview"] }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-UITestKeyboardHost", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(textView.waitForExistence(timeout: 20), "test host text view missing\n\(app.debugDescription)")
        focusAndShowOpenBoard()
    }

    override func tearDownWithError() throws {
        shot("zz-final")
        if let run = testRun, !run.hasSucceeded { attachHierarchy("failure-hierarchy") }
    }

    // MARK: - Evidence

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = "\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    func attachHierarchy(_ name: String) {
        let a = XCTAttachment(string: app.debugDescription)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    // MARK: - Finding things

    /// Any element whose accessibility identifier is one of `ids` (OpenBoard tags its views, see KeyboardView).
    func element(ids: [String]) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", ids)).firstMatch
    }

    /// A key by its label ("space", "delete", "shift", "123", "ABC", "emoji", "return", "a"...). Letters are
    /// found in either case because the keys re-label on shift.
    func key(_ name: String) -> XCUIElement {
        var ids = ["ob-key-\(name)"]
        if name.count == 1, name.first!.isLetter { ids.append("ob-key-\(name.uppercased())") }
        return element(ids: ids)
    }

    var isOpenBoardVisible: Bool { key("space").exists }

    func tapElement(_ e: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: 10), "element not found: \(e)", file: file, line: line)
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    // MARK: - Keyboard switching

    /// Focuses the text view and makes sure OpenBoard (not the stock keyboard) is the active keyboard.
    func focusAndShowOpenBoard(file: StaticString = #filePath, line: UInt = #line) {
        textView.tap()
        if key("space").waitForExistence(timeout: 12) { shot("00-openboard-visible"); return }
        shot("00-stock-keyboard-first")
        // The stock keyboard is showing: its globe key cycles to the next enabled keyboard. The extension's first
        // launch can be slow, so wait long after each tap and do not tap again until it had its chance.
        for attempt in 0..<3 {
            // On iPhones with a home indicator the stock globe is a Button OUTSIDE the Keyboard element, so search the whole app.
            let globe = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS[c] 'next keyboard' OR identifier CONTAINS[c] 'globe'")).firstMatch
            guard globe.waitForExistence(timeout: 5) else { shot("00-no-globe-attempt-\(attempt)"); continue }
            globe.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            if key("space").waitForExistence(timeout: 25) { shot("00-openboard-visible"); return }
            shot("00-after-globe-tap-\(attempt)")
            attachHierarchy("after-globe-tap-\(attempt)-hierarchy")
        }
        shot("00-openboard-NOT-found")
        attachHierarchy("openboard-not-found-hierarchy")
        XCTFail("""
            OpenBoard keyboard never appeared. Either it is not enabled in this simulator (AppleKeyboards) or the \
            extension crashed on load. Hierarchy attached.
            """, file: file, line: line)
        // Nothing below can work without the keyboard.
        continueAfterFailure = false
    }

    // MARK: - Typing

    func tapKey(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        tapElement(key(name), file: file, line: line)
    }

    /// Taps one key per character (letters, digits and punctuation that exist in the current mode).
    func type(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        for ch in text {
            switch ch {
            case " ": tapKey("space", file: file, line: line)
            case "\n": tapKey("return", file: file, line: line)
            default: tapKey(String(ch), file: file, line: line)
            }
        }
    }

    var text: String { (textView.value as? String) ?? "" }

    /// Polls until the text view holds exactly `expected` (keyboard work is async relative to the test process).
    func assertText(_ expected: String, timeout: TimeInterval = 6, _ message: String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if text == expected { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        shot("assert-failed")
        XCTAssertEqual(text, expected, message, file: file, line: line)
    }

    func waitUntil(_ timeout: TimeInterval = 6, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return condition()
    }
}
