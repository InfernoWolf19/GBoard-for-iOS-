import XCTest

/// FALLBACK used by scripts/e2e-simulator.sh only when writing AppleKeyboards directly did not work:
/// adds OpenBoard through the real Settings app (General > Keyboard > Keyboards > Add New Keyboard...).
final class EnableKeyboardViaSettingsTests: XCTestCase {
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    private func tapRow(_ title: String, timeout: TimeInterval = 10) -> Bool {
        let candidates: [XCUIElement] = [
            settings.cells.staticTexts[title].firstMatch,
            settings.staticTexts[title].firstMatch,
            settings.buttons[title].firstMatch,
        ]
        for _ in 0..<8 {
            for c in candidates where c.waitForExistence(timeout: timeout / 8) {
                c.tap()
                return true
            }
            settings.swipeUp()
        }
        return false
    }

    private func snap(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testAddOpenBoardKeyboard() throws {
        continueAfterFailure = false
        settings.launch()
        snap("settings-0-root")
        XCTAssertTrue(tapRow("General"), "General row not found")
        XCTAssertTrue(tapRow("Keyboard"), "Keyboard row not found")
        snap("settings-1-keyboard")
        XCTAssertTrue(tapRow("Keyboards"), "Keyboards row not found")
        snap("settings-2-keyboards")
        XCTAssertTrue(tapRow("Add New Keyboard…") || tapRow("Add New Keyboard..."), "Add New Keyboard row not found")
        snap("settings-3-add")
        XCTAssertTrue(tapRow("OpenBoard"), "OpenBoard not offered under third-party keyboards (extension not registered?)")
        snap("settings-4-added")
    }
}
