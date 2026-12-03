import XCTest

/// Enables OpenBoard exactly like a user would: Settings > General > Keyboard > Keyboards > Add New Keyboard >
/// OpenBoard. scripts/e2e-simulator.sh runs this first, then the typing tests. (Direct writes to the
/// preferences plist did not take effect on iOS 26.4; see docs/E2E.md.)
final class EnableKeyboardViaSettingsTests: XCTestCase {
    func testAddOpenBoardKeyboard() throws {
        continueAfterFailure = false
        let s = SettingsAppNavigator(self)
        s.settings.launch()
        s.snap("settings-0-root")
        s.tapRow("General")
        s.tapRow("Keyboard")
        s.snap("settings-1-keyboard")
        s.tapRow("Keyboards")
        s.snap("settings-2-keyboards")
        s.tapRow("Add New Keyboard", prefix: true)
        s.snap("settings-3-add")
        s.dump("hierarchy-add-new-keyboard")
        s.tapRow("OpenBoard")
        s.snap("settings-4-after-add")
        s.dump("hierarchy-after-add")
    }
}
