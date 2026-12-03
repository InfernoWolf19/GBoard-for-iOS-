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

    /// Scrolls the panel (a short scroll view above the bottom bar) so `id` sits inside the visible rows. Drags are
    /// slow with a hold at the end so the scroll view does not coast past the target; direction follows the offset.
    private func scrollIntoView(_ id: String) {
        let back = element(ids: ["ob-settings-back"]).frame
        let top: CGFloat = 600, bottom = back.minY - 30
        for _ in 0..<8 {
            let e = element(ids: [id])
            if e.exists, e.frame.midY > top, e.frame.midY < bottom { Thread.sleep(forTimeInterval: 0.5); return }
            let delta = e.exists ? max(-120, min(120, e.frame.midY - (top + bottom) / 2)) : 120
            let startY = delta > 0 ? bottom - 5 : top + 5
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: startY))
            let to = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: startY - delta))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
        }
        XCTFail("could not scroll \(id) into view; frame=\(element(ids: [id]).frame)")
    }

    private func setSwitch(_ id: String, on: Bool) {
        scrollIntoView(id)
        let sw = element(ids: [id])
        for _ in 0..<3 where (sw.value as? String) != (on ? "1" : "0") {
            sw.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertEqual(sw.value as? String, on ? "1" : "0", "\(id) did not change")
    }

    func testNumberRowSwitchInKeyboardPanel() {
        openQuickSettings()
        setSwitch("ob-set-numberrow", on: true)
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
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(seg.buttons["Off"].isSelected, "Off segment not selected")
        shot("42-autocorrect-off")
        tapID("ob-settings-back")
        XCTAssertTrue(key("space").waitForExistence(timeout: 8))
        type("go teh ")
        assertText("Go teh ")
    }

    func testSuggestionsSwitchHidesBar() {
        openQuickSettings()
        setSwitch("ob-set-suggestions", on: false)
        tapID("ob-settings-back")
        XCTAssertTrue(key("space").waitForExistence(timeout: 8))
        type("hel")
        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertFalse(element(ids: ["ob-suggestion-0"]).exists, "suggestion slots should be hidden")
    }
}
