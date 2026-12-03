import XCTest
import UIKit

final class SettingsStoreSyncTests: XCTestCase {
    private func fresh(_ name: String) -> UserDefaults {
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testKeyboardUsesTheMostRecentlyChangedCopy() {
        let app = fresh("ob.sync.app"), kb = fresh("ob.sync.kb")
        var a = KeyboardSettings(); a.showNumberRow = true
        var k = KeyboardSettings(); k.soundClicks = true
        SettingsStore.save(a, to: app, at: Date(timeIntervalSince1970: 100))
        SettingsStore.saveFromKeyboard(k, local: kb, at: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(SettingsStore.loadForKeyboard(shared: app, local: kb), k, "keyboard change is newer")
        SettingsStore.save(a, to: app, at: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(SettingsStore.loadForKeyboard(shared: app, local: kb), a, "a later app change wins again")
    }

    /// The free-Apple-ID case: no App Group, so the keyboard only has its own copy - and it must still work.
    func testWithoutAppGroupTheKeyboardsOwnSettingsApply() {
        let kb = fresh("ob.sync.kbonly")
        var k = KeyboardSettings(); k.showNumberRow = true; k.soundClicks = true
        SettingsStore.saveFromKeyboard(k, local: kb)
        XCTAssertEqual(SettingsStore.loadForKeyboard(shared: nil, local: kb), k)
    }

    func testDefaultsWhenNothingSaved() {
        XCTAssertEqual(SettingsStore.loadForKeyboard(shared: fresh("ob.sync.e1"), local: fresh("ob.sync.e2")), KeyboardSettings())
        XCTAssertEqual(SettingsStore.loadForKeyboard(shared: nil, local: fresh("ob.sync.e3")), KeyboardSettings())
    }

    func testLegacyV1SettingsAreReadAsOldest() throws {
        let app = fresh("ob.sync.legacy"), kb = fresh("ob.sync.legacykb")
        var old = KeyboardSettings(); old.themeID = "ocean"
        app.set(try JSONEncoder().encode(old), forKey: "openboard.settings.v1")
        XCTAssertEqual(SettingsStore.load(from: app).themeID, "ocean")
        var k = KeyboardSettings(); k.themeID = "forest"
        SettingsStore.saveFromKeyboard(k, local: kb, at: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(SettingsStore.loadForKeyboard(shared: app, local: kb).themeID, "forest")
    }

    func testKeyboardSaveMirrorsToSharedCopyWhenAllowed() {
        let app = fresh("ob.sync.mirror"), kb = fresh("ob.sync.mirrorkb")
        var k = KeyboardSettings(); k.glideTyping = false
        SettingsStore.saveFromKeyboard(k, local: kb, shared: app)
        XCTAssertEqual(SettingsStore.load(from: app).glideTyping, false, "app shows what was changed in the keyboard")
    }

    func testContainerDetectionDoesNotCrash() {
        // On a device this is false when the App Group entitlement is missing. The simulator does not enforce
        // App Group entitlements and returns a container anyway, so only check that the call is safe here.
        _ = SettingsStore.isSharedContainerAvailable
    }

    func testNewSettingsToolbarButtonIsAddedToOldSavedLists() {
        let old = [ToolbarEntry(.clipboard), ToolbarEntry(.emoji)]
        XCTAssertTrue(ToolbarLayout.visibleItems(old).contains(.settings))
    }
}

private final class RecordingQuickSettingsDelegate: QuickSettingsPanelDelegate {
    var changes: [KeyboardSettings] = []
    var backs = 0
    func quickSettings(_ panel: QuickSettingsPanelView, didChange settings: KeyboardSettings) { changes.append(settings) }
    func quickSettingsDidTapBack(_ panel: QuickSettingsPanelView) { backs += 1 }
}

@MainActor
final class QuickSettingsPanelTests: XCTestCase {
    private var panel: QuickSettingsPanelView!
    private var delegate: RecordingQuickSettingsDelegate!
    private var window: UIWindow!

    override func setUp() {
        super.setUp()
        panel = QuickSettingsPanelView()
        delegate = RecordingQuickSettingsDelegate()
        panel.delegate = delegate
        panel.configure(settings: KeyboardSettings(), theme: .light, hasFullAccess: false)
        let vc = UIViewController()
        panel.frame = CGRect(x: 0, y: 0, width: 390, height: 260)
        vc.view.addSubview(panel)
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        panel.layoutIfNeeded()
    }

    private func find<T: UIView>(_ id: String, as: T.Type = T.self) -> T? {
        func walk(_ v: UIView) -> UIView? {
            if v.accessibilityIdentifier == id { return v }
            for s in v.subviews { if let f = walk(s) { return f } }
            return nil
        }
        return walk(panel) as? T
    }

    func testEverySettingTheUserReportedBrokenHasAControl() {
        for id in ["sound", "haptics", "numberrow", "keyheight", "onehanded", "autocorrect", "suggestions", "glide"] {
            XCTAssertNotNil(find("ob-set-\(id)"), "missing control \(id)")
        }
    }

    func testSoundSwitchChangesTheSetting() throws {
        let sw = try XCTUnwrap(find("ob-set-sound", as: UISwitch.self))
        XCTAssertFalse(sw.isOn)
        sw.isOn = true
        sw.obFire(.valueChanged)
        XCTAssertEqual(delegate.changes.last?.soundClicks, true)
    }

    func testNumberRowSwitchChangesTheSetting() throws {
        let sw = try XCTUnwrap(find("ob-set-numberrow", as: UISwitch.self))
        sw.isOn = true
        sw.obFire(.valueChanged)
        XCTAssertEqual(delegate.changes.last?.showNumberRow, true)
    }

    func testSegmentsMapToTheRightValues() throws {
        let strength = try XCTUnwrap(find("ob-set-hapticstrength", as: UISegmentedControl.self))
        strength.selectedSegmentIndex = 2; strength.obFire(.valueChanged)
        XCTAssertEqual(delegate.changes.last?.hapticStrength, .heavy)
        let height = try XCTUnwrap(find("ob-set-keyheight", as: UISegmentedControl.self))
        XCTAssertEqual(height.selectedSegmentIndex, 1, "default height is M")
        height.selectedSegmentIndex = 2; height.obFire(.valueChanged)
        XCTAssertEqual(delegate.changes.last?.keyHeightScale, 1.15)
        let ac = try XCTUnwrap(find("ob-set-autocorrect", as: UISegmentedControl.self))
        ac.selectedSegmentIndex = 0; ac.obFire(.valueChanged)
        XCTAssertEqual(delegate.changes.last?.autocorrect, .off)
        let oh = try XCTUnwrap(find("ob-set-onehanded", as: UISegmentedControl.self))
        oh.selectedSegmentIndex = 2; oh.obFire(.valueChanged)
        XCTAssertEqual(delegate.changes.last?.oneHanded, .right)
    }

    func testChangesAccumulate() throws {
        try XCTUnwrap(find("ob-set-sound", as: UISwitch.self)).isOn = true
        find("ob-set-sound", as: UISwitch.self)!.obFire(.valueChanged)
        try XCTUnwrap(find("ob-set-numberrow", as: UISwitch.self)).isOn = true
        find("ob-set-numberrow", as: UISwitch.self)!.obFire(.valueChanged)
        XCTAssertEqual(delegate.changes.last?.soundClicks, true)
        XCTAssertEqual(delegate.changes.last?.showNumberRow, true)
    }

    func testThemeSwatchSelectsTheme() throws {
        try XCTUnwrap(find("ob-set-theme-ocean", as: UIButton.self)).obFire(.touchUpInside)
        XCTAssertEqual(delegate.changes.last?.themeID, "ocean")
    }

    func testConfigureReflectsSettings() throws {
        var s = KeyboardSettings(); s.soundClicks = true; s.showNumberRow = true; s.hapticStrength = .medium
        panel.configure(settings: s, theme: .dark, hasFullAccess: true)
        XCTAssertTrue(try XCTUnwrap(find("ob-set-sound", as: UISwitch.self)).isOn)
        XCTAssertTrue(try XCTUnwrap(find("ob-set-numberrow", as: UISwitch.self)).isOn)
        XCTAssertEqual(try XCTUnwrap(find("ob-set-hapticstrength", as: UISegmentedControl.self)).selectedSegmentIndex, 1)
    }

    func testFullAccessNoticeOnlyWithoutFullAccess() throws {
        let notice = try XCTUnwrap(find("ob-set-fullaccess-notice", as: UILabel.self))
        XCTAssertFalse(notice.superview!.isHidden)
        panel.configure(settings: KeyboardSettings(), theme: .light, hasFullAccess: true)
        XCTAssertTrue(notice.superview!.isHidden)
    }

    func testBackButton() {
        panel.bottomBar.backButton.obFire(.touchUpInside)
        XCTAssertEqual(delegate.backs, 1)
    }
}
