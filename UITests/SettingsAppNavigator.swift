import XCTest

/// Drives the system Settings app (shared by the enable-keyboard and Full Access flows).
struct SettingsAppNavigator {
    let test: XCTestCase
    let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    init(_ test: XCTestCase) { self.test = test }

    func snap(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        test.add(a)
    }

    func dump(_ name: String) {
        let a = XCTAttachment(string: settings.debugDescription)
        a.name = name
        a.lifetime = .keepAlways
        test.add(a)
    }

    /// Rows are cells whose label may carry a value ("Keyboards, 2"); the nav-bar title has the bare label,
    /// so prefer cells and only then fall back to other elements.
    private func rowCandidates(_ title: String, prefix: Bool) -> [XCUIElement] {
        let p = prefix
            ? NSPredicate(format: "label BEGINSWITH %@", title)
            : NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + ",")
        return [settings.cells.matching(p).firstMatch,
                settings.buttons.matching(p).firstMatch,
                settings.staticTexts.matching(p).firstMatch]
    }

    @discardableResult
    func tapRow(_ title: String, prefix: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> Bool {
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

    /// Opens General > Keyboard > Keyboards.
    func openKeyboardsList() {
        settings.launch()
        tapRow("General")
        tapRow("Keyboard")
        tapRow("Keyboards")
    }
}
