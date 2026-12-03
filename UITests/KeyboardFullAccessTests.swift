import XCTest

/// Full Access: turned on through Settings > General > Keyboard > Keyboards > OpenBoard > Allow Full Access.
/// scripts/e2e-simulator.sh runs `EnableFullAccessViaSettingsTests` once, then `KeyboardFullAccessTests`.
final class EnableFullAccessViaSettingsTests: XCTestCase {
    func testAllowFullAccess() throws {
        continueAfterFailure = false
        let s = SettingsAppNavigator(self)
        s.openKeyboardsList()
        s.tapRow("OpenBoard")
        s.snap("fullaccess-0-openboard-page")
        s.dump("hierarchy-fullaccess-page")
        let toggle = s.settings.switches.matching(NSPredicate(format: "label BEGINSWITH %@", "Allow Full Access")).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "'Allow Full Access' switch not found (see hierarchy attachment)")
        // The matched Switch is the whole row; the real UISwitch sits at its trailing edge. Tapping the row centre does nothing.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
        // iOS asks for confirmation ("Allow Full Access for OpenBoard?").
        let alert = s.settings.alerts.firstMatch
        if alert.waitForExistence(timeout: 6) {
            s.snap("fullaccess-alert")
            s.dump("hierarchy-fullaccess-alert")
            alert.buttons["Allow"].firstMatch.tap()
        } else {
            s.snap("fullaccess-no-alert")
        }
        Thread.sleep(forTimeInterval: 1.5)
        s.snap("fullaccess-1-after")
        s.dump("hierarchy-fullaccess-after")
        XCTAssertEqual(toggle.value as? String, "1", "Full Access switch did not turn on")
    }
}

final class KeyboardFullAccessTests: KeyboardUITestCase {
    /// With Full Access on, the clipboard panel must not show the "needs Full Access" state any more.
    func testClipboardPanelHasNoNoAccessStateWithFullAccess() {
        tapID("ob-toolbar-toggle")
        tapID("ob-tool-clipboard")
        XCTAssertTrue(element(ids: ["ob-clip-back"]).waitForExistence(timeout: 6), "clipboard panel did not open")
        Thread.sleep(forTimeInterval: 1.0)
        shot("30-clipboard-with-full-access")
        XCTAssertFalse(element(ids: ["ob-clip-noaccess"]).exists, "still shows the no-Full-Access state: Full Access not granted/seen by the keyboard")
    }
}
