import XCTest

/// Enables OpenBoard exactly like a user would: Settings > General > Keyboard > Keyboards > Add New Keyboard >
/// OpenBoard. scripts/e2e-simulator.sh runs this first, then the typing tests. (Direct writes to the
/// preferences plist did not take effect on iOS 26.4; see docs/E2E.md.)
final class EnableKeyboardViaSettingsTests: XCTestCase {
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    private func snap(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func dump(_ name: String) {
        let a = XCTAttachment(string: settings.debugDescription)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Finds a row by label (exact, or prefix when `prefix` is true) as static text, button or cell.
    private func rowCandidates(_ title: String, prefix: Bool) -> [XCUIElement] {
        // Rows are cells whose label may carry a value ("Keyboards, 2"); the nav-bar title has the bare label,
        // so prefer cells and only then fall back to other elements.
        let p = prefix
            ? NSPredicate(format: "label BEGINSWITH %@", title)
            : NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + ",")
        return [settings.cells.matching(p).firstMatch,
                settings.buttons.matching(p).firstMatch,
                settings.staticTexts.matching(p).firstMatch]
    }

    @discardableResult
    private func tapRow(_ title: String, prefix: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        for round in 0..<4 {
            let cs = rowCandidates(title, prefix: prefix)
            let deadline = Date().addingTimeInterval(round == 0 ? 10 : 3)
            while Date() < deadline {
                if let hit = cs.first(where: { $0.exists }) {
                    Thread.sleep(forTimeInterval: 0.8) // let push animations finish
                    hit.tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    return true
                }
                Thread.sleep(forTimeInterval: 0.4)
            }
            settings.swipeUp()
        }
        dump("hierarchy-row-not-found-\(title)")
        snap("row-not-found-\(title)")
        XCTFail("Settings row not found: \(title)", file: file, line: line)
        return false
    }

    func testAddOpenBoardKeyboard() throws {
        continueAfterFailure = false
        settings.launch()
        snap("settings-0-root")
        tapRow("General")
        tapRow("Keyboard")
        snap("settings-1-keyboard")
        tapRow("Keyboards")
        snap("settings-2-keyboards")
        tapRow("Add New Keyboard", prefix: true)
        snap("settings-3-add")
        dump("hierarchy-add-new-keyboard")
        tapRow("OpenBoard")
        snap("settings-4-after-add")
        dump("hierarchy-after-add")
    }
}
