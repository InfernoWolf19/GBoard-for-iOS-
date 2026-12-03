import XCTest

/// App -> keyboard settings pipeline: the host app writes KeyboardSettings through SettingsStore (App Group) at
/// launch (`-UITestApplySettings`), the keyboard extension must reflect them. If the App Group is not shared in
/// the simulator (e.g. unsigned build lost the entitlement) these fail and docs/E2E.md explains how to diagnose.
final class KeyboardSettingsSyncTests: KeyboardUITestCase {
    override class var autoLaunch: Bool { false }

    private func hex(_ v: Int) -> (r: Int, g: Int, b: Int) { ((v >> 16) & 255, (v >> 8) & 255, v & 255) }

    private func assertClose(_ got: (r: Int, g: Int, b: Int)?, _ want: (r: Int, g: Int, b: Int), _ what: String,
                             tolerance: Int = 10, file: StaticString = #filePath, line: UInt = #line) {
        guard let got else { return XCTFail("could not sample pixel", file: file, line: line) }
        XCTAssertTrue(abs(got.r - want.r) <= tolerance && abs(got.g - want.g) <= tolerance && abs(got.b - want.b) <= tolerance,
                      "\(what): got rgb\(got) want rgb\(want)", file: file, line: line)
    }

    /// The keyboard's own background, sampled in the blank half-key margin left of the 'a' key.
    private func keyboardBackgroundPixel() -> (r: Int, g: Int, b: Int)? {
        let a = key("a").frame
        return pixel(atX: a.minX / 2, y: a.midY)
    }

    func testNumberRowSetting() {
        launchHost(settings: ["showNumberRow": true])
        let one = key("1"), q = key("q")
        XCTAssertTrue(one.waitForExistence(timeout: 8), "number row did not appear: App Group settings not reaching the keyboard?")
        XCTAssertLessThan(one.frame.minY, q.frame.minY, "digits should be in a row above qwerty")
        for d in "1234567890" { XCTAssertTrue(key(String(d)).exists, "missing digit \(d)") }
        shot("20-number-row")
        type("12")
        assertText("12")
    }

    func testDefaultsHaveNoNumberRow() {
        launchHost()
        XCTAssertTrue(key("q").waitForExistence(timeout: 8))
        XCTAssertFalse(key("1").exists, "number row should be off by default")
    }

    func testThemeBackgroundColour() {
        launchHost(settings: ["themeID": "ocean"]) // Theme.ocean background 0x0B2A3D
        XCTAssertTrue(key("a").waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 0.8)
        shot("21-theme-ocean")
        assertClose(keyboardBackgroundPixel(), hex(0x0B2A3D), "ocean background")
    }

    func testDefaultThemeBackgroundIsLight() {
        launchHost()
        XCTAssertTrue(key("a").waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 0.8)
        assertClose(keyboardBackgroundPixel(), hex(0xE9EBEE), "light background")
    }

    func testAutocorrectOffKeepsTypo() {
        launchHost(settings: ["autocorrect": "off"])
        type("go teh ")
        assertText("Go teh ")
    }

    func testShortcutExpands() {
        launchHost(settings: ["shortcuts": [["id": UUID().uuidString, "trigger": "omw", "expansion": "On my way!"]]])
        type("omw ")
        assertText("On my way! ")
    }

    func testSuggestionBarCanBeHidden() {
        launchHost(settings: ["showSuggestions": false])
        type("hel")
        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertFalse(element(ids: ["ob-suggestion-0"]).exists, "suggestion slots should be hidden")
        shot("22-suggestions-hidden")
    }

    func testDoubleSpacePeriodCanBeDisabled() {
        launchHost(settings: ["doubleSpacePeriod": false])
        type("hello")
        let space = key("space")
        XCTAssertTrue(space.waitForExistence(timeout: 5))
        space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        assertText("Hello  ")
    }
}
