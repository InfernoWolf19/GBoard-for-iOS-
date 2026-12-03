import XCTest

/// Settings changed INSIDE the keyboard (toolbar gear -> quick settings panel). This is the path that works on
/// installs without a shared App Group (free Apple ID), so it is tested independently of the app -> keyboard sync.
final class KeyboardQuickSettingsTests: KeyboardUITestCase {

    private func openQuickSettings() {
        tapID("ob-toolbar-toggle")
        tapID("ob-tool-settings")
        XCTAssertTrue(element(ids: ["ob-settings-back"]).waitForExistence(timeout: 8), "quick settings panel did not open")
        shot("40-quick-settings")
    }

    /// Scrolls the panel until `id` sits inside the visible panel area.
    private func scrollIntoView(_ id: String) {
        let back = element(ids: ["ob-settings-back"]).frame
        let top: CGFloat = 600, bottom = back.minY - 20
        for _ in 0..<6 {
            let e = element(ids: [id])
            if e.exists, e.frame.midY > top, e.frame.midY < bottom { return }
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: bottom - 10))
            let to = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: top + 10))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        XCTFail("could not scroll \(id) into view")
    }

    func testNumberRowSwitchInKeyboardPanel() {
        openQuickSettings()
        scrollIntoView("ob-set-numberrow")
        tapID("ob-set-numberrow")
        shot("41-numberrow-toggled")
        tapID("ob-settings-back")
        XCTAssertTrue(key("1").waitForExistence(timeout: 8), "number row did not appear after switching it on in the keyboard panel")
        XCTAssertLessThan(key("1").frame.minY, key("q").frame.minY)
        type("12")
        assertText("12")
    }

    func testAutocorrectOffInKeyboardPanel() {
        openQuickSettings()
        scrollIntoView("ob-set-autocorrect")
        let seg = element(ids: ["ob-set-autocorrect"])
        seg.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5)).tap() // "Off"
        shot("42-autocorrect-off")
        tapID("ob-settings-back")
        XCTAssertTrue(key("space").waitForExistence(timeout: 8))
        type("go teh ")
        assertText("Go teh ")
    }

    func testSuggestionsSwitchHidesBar() {
        openQuickSettings()
        scrollIntoView("ob-set-suggestions")
        tapID("ob-set-suggestions")
        tapID("ob-settings-back")
        XCTAssertTrue(key("space").waitForExistence(timeout: 8))
        type("hel")
        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertFalse(element(ids: ["ob-suggestion-0"]).exists, "suggestion slots should be hidden")
    }
}
