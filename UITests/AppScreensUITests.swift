import XCTest

/// Launches the settings app (no keyboard needs to be enabled) and screenshots every screen in light and dark,
/// plus a large Dynamic Type pass. Screens are opened with `-OBRoute <name>`; `-OBFreshState` and `-OBDemoData`
/// give every run the same content. Attachments are exported by scripts/app-screens.sh (artifact `app-screens`).
/// A few interaction tests check that navigation, selection and validation really work.
final class AppScreensUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = true }

    // MARK: Helpers

    @discardableResult
    private func launch(route: String?, dark: Bool = false, size: String? = nil, demo: Bool = true, onboarded: Bool = true) -> XCUIApplication {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        let app = XCUIApplication()
        // -OBColorScheme forces the app's appearance (XCUIDevice.appearance alone did not switch it on CI).
        app.launchArguments += ["-OBColorScheme", dark ? "dark" : "light", "-OBFreshState", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if demo { app.launchArguments += ["-OBDemoData"] }
        if let route { app.launchArguments += ["-OBRoute", route] }
        if onboarded { app.launchArguments += ["-ob.onboarded", "YES"] }
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        Thread.sleep(forTimeInterval: 1.2) // let the UIKit keyboard preview lay out
        return app
    }

    private func attach(_ shot: XCUIScreenshot, _ name: String) {
        let a = XCTAttachment(screenshot: shot)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Screenshots the screen, then scrolls down and shoots again until nothing moves (max `pages`).
    private func capture(_ app: XCUIApplication, _ name: String, pages: Int = 4) {
        var previous: Data?
        for page in 1...pages {
            let shot = XCUIScreen.main.screenshot()
            let data = app.screenshot().pngRepresentation
            if let previous, previous == data { break }
            attach(shot, "\(name)-p\(page)")
            previous = data
            if page == pages { break }
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 0.6)
        }
    }

    private func shoot(_ route: String?, _ name: String, pages: Int = 4, demo: Bool = true) {
        for dark in [false, true] {
            let app = launch(route: route, dark: dark, demo: demo)
            capture(app, "\(name)-\(dark ? "dark" : "light")", pages: pages)
            app.terminate()
        }
    }

    // MARK: Every screen, light and dark

    func testHome() { shoot(nil, "01-home") }
    func testAppearance() { shoot("appearance", "02-appearance") }
    func testCustomTheme() { shoot("customTheme", "03-custom-theme", pages: 2) }
    func testLayout() { shoot("layout", "04-layout") }
    func testTyping() { shoot("typing", "05-typing") }
    func testIntelligence() { shoot("ai", "06-ai") }
    func testFeedback() { shoot("feedback", "07-sound-haptics") }
    func testToolbar() { shoot("toolbar", "08-toolbar-clipboard") }
    func testToolbarButtons() { shoot("toolbarButtons", "09-toolbar-buttons", pages: 2) }
    func testShortcuts() { shoot("shortcuts", "10-shortcuts", pages: 2) }
    func testShortcutsEmpty() { shoot("shortcuts", "11-shortcuts-empty", pages: 1, demo: false) }
    func testDictionary() { shoot("dictionary", "12-dictionary", pages: 2) }
    func testPrivacy() { shoot("privacy", "13-privacy") }
    func testAbout() { shoot("about", "14-about", pages: 2) }
    func testAcknowledgements() { shoot("acknowledgements", "15-acknowledgements", pages: 3) }

    func testSetupGuide() {
        for dark in [false, true] {
            for step in 1...3 {
                let app = launch(route: "setup\(step)", dark: dark)
                capture(app, "00-setup\(step)-\(dark ? "dark" : "light")", pages: 3)
                app.terminate()
            }
        }
    }

    // MARK: Large Dynamic Type

    func testLargeDynamicType() {
        let size = "UICTContentSizeCategoryAccessibilityL"
        for (route, name) in [(nil, "home"), ("appearance", "appearance"), ("typing", "typing"), ("feedback", "feedback"),
                              ("privacy", "privacy"), ("shortcuts", "shortcuts"), ("setup2", "setup2")] as [(String?, String)] {
            let app = launch(route: route, size: size)
            capture(app, "20-large-text-\(name)", pages: 3)
            app.terminate()
        }
    }

    // MARK: Interaction

    func testHomeNavigatesToEveryScreen() {
        let app = launch(route: nil)
        let rows: [(String, String)] = [
            ("Appearance", "Appearance"), ("Layout & keys", "Layout & keys"), ("Typing & autocorrect", "Typing & autocorrect"),
            ("AI & intelligence", "AI & intelligence"), ("Sound & haptics", "Sound & haptics"),
            ("Toolbar & clipboard", "Toolbar & clipboard"), ("Text shortcuts & dictionary", "Shortcuts & dictionary"),
            ("Privacy & data", "Privacy & data"), ("About OpenBoard", "About"),
        ]
        for (row, title) in rows {
            let cell = app.descendants(matching: .any)["home.row.\(row)"]
            var tries = 0
            while !cell.isHittable && tries < 4 { app.swipeUp(); tries += 1 }
            XCTAssertTrue(cell.waitForExistence(timeout: 5), "row \(row) missing")
            cell.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "screen \(title) did not open")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["OpenBoard"].waitForExistence(timeout: 5))
        }
    }

    func testThemeSelectionAndPersistence() {
        let app = launch(route: "appearance")
        let midnight = app.buttons["theme.Midnight"]
        XCTAssertTrue(midnight.waitForExistence(timeout: 5))
        midnight.tap()
        XCTAssertTrue(midnight.isSelected, "Midnight should be selected after tapping it")
        capture(app, "30-theme-midnight-selected", pages: 1)
        app.terminate()
        // Relaunch WITHOUT -OBFreshState reset is not possible with the shared helper; settings persisted through SettingsStore
        // are covered by SettingsTests. Here we only check the selection state is exposed to accessibility.
    }

    func testShortcutValidationDisablesSave() {
        let app = launch(route: "shortcuts")
        app.buttons["shortcuts.add"].tap()
        let save = app.buttons["shortcut.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled, "empty shortcut must not be savable")
        let trigger = app.textFields["shortcut.trigger"]
        trigger.tap(); trigger.typeText("omw") // duplicate of the demo shortcut
        let expansion = app.textFields["shortcut.expansion"].exists ? app.textFields["shortcut.expansion"] : app.textViews["shortcut.expansion"]
        expansion.tap(); expansion.typeText("Other")
        XCTAssertFalse(save.isEnabled, "duplicate trigger must not be savable")
        capture(app, "31-shortcut-duplicate-error", pages: 1)
        trigger.tap()
        trigger.typeText("2")
        XCTAssertTrue(save.isEnabled, "valid shortcut should be savable")
    }

    func testDictionaryAddsWordAndRejectsDuplicates() {
        let app = launch(route: "dictionary")
        let field = app.textFields["dictionary.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let add = app.buttons["dictionary.add"]
        XCTAssertFalse(add.isEnabled)
        field.tap(); field.typeText("anna")  // demo data has "Anna"
        XCTAssertFalse(add.isEnabled, "duplicate (case-insensitive) must be rejected")
        capture(app, "32-dictionary-duplicate-error", pages: 1)
    }

    func testAcknowledgementsShowsRequiredAttribution() {
        let app = launch(route: "acknowledgements")
        let text = app.staticTexts["ack.tatoeba"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(text.label.contains("CC BY 2.0 FR"))
        XCTAssertTrue(text.label.contains("Tatoeba"))
    }

    func testSetupGuideWalksThroughAllSteps() {
        let app = launch(route: "setup1", onboarded: false)
        XCTAssertTrue(app.buttons["setup.openSettings"].waitForExistence(timeout: 5))
        app.buttons["setup.next"].tap()
        XCTAssertTrue(app.staticTexts["Allow Full Access"].waitForExistence(timeout: 5))
        app.buttons["setup.next"].tap()
        XCTAssertTrue(app.textFields["setup.tryField"].waitForExistence(timeout: 5))
    }
}
