import XCTest
import UIKit

final class SettingsTests: XCTestCase {
    func testRoundTrip() throws {
        var s = KeyboardSettings()
        s.themeID = "ocean"
        s.keyHeightScale = 1.2
        s.showNumberRow = true
        s.shortcuts = [TextShortcut(trigger: "omw", expansion: "On my way!")]
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(KeyboardSettings.self, from: data)
        XCTAssertEqual(s, back)
    }

    func testDecodingOldOrPartialJSONFallsBackToDefaults() throws {
        let json = #"{"themeID":"dark","unknownFutureKey":123}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(KeyboardSettings.self, from: json)
        XCTAssertEqual(s.themeID, "dark")
        XCTAssertEqual(s.keyHeightScale, KeyboardSettings().keyHeightScale)
        XCTAssertTrue(s.showSuggestions)
    }

    func testCorruptDataFallsBackToDefaults() {
        let defaults = UserDefaults(suiteName: "openboard.tests.corrupt")!
        defaults.removePersistentDomain(forName: "openboard.tests.corrupt")
        defaults.set(Data([0x01, 0x02]), forKey: "openboard.settings.v1")
        XCTAssertEqual(SettingsStore.load(from: defaults), KeyboardSettings())
    }

    func testStoreSaveAndLoad() {
        let defaults = UserDefaults(suiteName: "openboard.tests.store")!
        defaults.removePersistentDomain(forName: "openboard.tests.store")
        var s = KeyboardSettings()
        s.autocorrect = .aggressive
        SettingsStore.save(s, to: defaults)
        XCTAssertEqual(SettingsStore.load(from: defaults).autocorrect, .aggressive)
    }

    func testThemeResolution() {
        var s = KeyboardSettings()
        s.themeID = "auto"
        XCTAssertEqual(Theme.resolve(settings: s, style: .dark).id, "dark")
        XCTAssertEqual(Theme.resolve(settings: s, style: .light).id, "light")
        s.themeID = "ocean"
        XCTAssertEqual(Theme.resolve(settings: s, style: .light).id, "ocean")
        s.themeID = "does-not-exist"
        XCTAssertEqual(Theme.resolve(settings: s, style: .light).id, "light")
        s.themeID = "custom"
        XCTAssertEqual(Theme.resolve(settings: s, style: .light).id, "light")
        var custom = Theme.dark
        custom.id = "custom"
        s.customTheme = custom
        XCTAssertEqual(Theme.resolve(settings: s, style: .light).background, Theme.dark.background)
    }

    func testPresetIDsAreUnique() {
        XCTAssertEqual(Set(Theme.presets.map(\.id)).count, Theme.presets.count)
    }

    func testRGBAHex() {
        let c = RGBA(hex: 0xFF8000)
        XCTAssertEqual(c.r, 1, accuracy: 0.001)
        XCTAssertEqual(c.g, 128.0 / 255, accuracy: 0.001)
        XCTAssertEqual(c.b, 0, accuracy: 0.001)
    }

    func testShortcutExpansionIsCaseInsensitive() {
        var s = KeyboardSettings()
        s.shortcuts = [TextShortcut(trigger: "omw", expansion: "On my way!"), TextShortcut(trigger: "", expansion: "x")]
        XCTAssertEqual(s.expansion(for: "OMW"), "On my way!")
        XCTAssertNil(s.expansion(for: ""))
        XCTAssertNil(s.expansion(for: "nope"))
    }

    func testAlternates() {
        XCTAssertTrue(KeyboardLayout.alternates(for: "e", uppercase: false).contains("é"))
        XCTAssertTrue(KeyboardLayout.alternates(for: "E", uppercase: true).contains("É"))
        XCTAssertTrue(KeyboardLayout.alternates(for: "q", uppercase: false).isEmpty)
    }

    func testNumberRowAddsRowOnlyInLetters() {
        XCTAssertEqual(KeyboardLayout.rows(for: .letters, showsGlobe: true, showsNumberRow: true).count, 5)
        XCTAssertEqual(KeyboardLayout.rows(for: .letters, showsGlobe: true, showsNumberRow: false).count, 4)
        XCTAssertEqual(KeyboardLayout.rows(for: .numbers, showsGlobe: true, showsNumberRow: true).count, 4)
    }
}
