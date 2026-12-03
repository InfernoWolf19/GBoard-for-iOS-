import XCTest

/// Logic behind the settings app (Shared/Settings/SettingsPresentation.swift).
final class AppLogicTests: XCTestCase {
    // MARK: shortcuts

    func testShortcutValidation() {
        let existing = [TextShortcut(trigger: "omw", expansion: "On my way!")]
        XCTAssertNil(ShortcutValidator.validate(trigger: "brb", expansion: "Be right back", existing: existing))
        XCTAssertEqual(ShortcutValidator.validate(trigger: "  ", expansion: "x", existing: existing), .emptyTrigger)
        XCTAssertEqual(ShortcutValidator.validate(trigger: "brb", expansion: " \n", existing: existing), .emptyExpansion)
        XCTAssertEqual(ShortcutValidator.validate(trigger: "on my", expansion: "x", existing: existing), .triggerHasWhitespace)
        XCTAssertEqual(ShortcutValidator.validate(trigger: String(repeating: "a", count: 25), expansion: "x", existing: []), .triggerTooLong)
        XCTAssertEqual(ShortcutValidator.validate(trigger: "same", expansion: "Same", existing: []), .expansionEqualsTrigger)
    }

    func testShortcutDuplicatesAreCaseInsensitiveButEditingMayKeepItsName() {
        let a = TextShortcut(trigger: "omw", expansion: "On my way!")
        XCTAssertEqual(ShortcutValidator.validate(trigger: "OMW", expansion: "x", existing: [a]), .duplicateTrigger)
        XCTAssertNil(ShortcutValidator.validate(trigger: "OMW", expansion: "On my way, see you soon", existing: [a], editing: a.id))
    }

    func testEveryShortcutIssueHasAMessage() {
        let all: [ShortcutIssue] = [.emptyTrigger, .emptyExpansion, .triggerHasWhitespace, .triggerTooLong, .duplicateTrigger, .expansionEqualsTrigger]
        for i in all { XCTAssertFalse(i.message.isEmpty) }
    }

    // MARK: dictionary

    func testDictionaryValidation() {
        XCTAssertNil(DictionaryValidator.validate("Zoë", existing: ["anna"]))
        XCTAssertNil(DictionaryValidator.validate("o'clock", existing: []))
        XCTAssertEqual(DictionaryValidator.validate("   ", existing: []), .empty)
        XCTAssertEqual(DictionaryValidator.validate("two words", existing: []), .containsWhitespace)
        XCTAssertEqual(DictionaryValidator.validate("1234", existing: []), .noLetters)
        XCTAssertEqual(DictionaryValidator.validate("ANNA", existing: ["anna"]), .duplicate)
        XCTAssertEqual(DictionaryValidator.validate(String(repeating: "x", count: 41), existing: []), .tooLong)
    }

    func testDictionarySortIsCaseInsensitive() {
        XCTAssertEqual(DictionaryValidator.sorted(["banana", "Apple", "cherry"]), ["Apple", "banana", "cherry"])
    }

    // MARK: summaries

    func testSummaries() {
        var s = KeyboardSettings()
        XCTAssertEqual(SettingsSummary.appearance(s), "Automatic theme")
        s.themeID = "ocean"
        XCTAssertEqual(SettingsSummary.themeName(s), "Ocean")
        s.themeID = "custom"
        XCTAssertEqual(SettingsSummary.themeName(s), "Custom")

        s.keyHeightScale = 1.15; s.showNumberRow = true; s.oneHanded = .left
        XCTAssertEqual(SettingsSummary.layout(s), "Height 115% · Number row · Left-handed")

        s.autocorrect = .aggressive; s.glideTyping = false
        XCTAssertEqual(SettingsSummary.typing(s), "Autocorrect aggressive · Glide off")

        s.haptics = false; s.soundClicks = true
        XCTAssertEqual(SettingsSummary.feedback(s), "Haptics off · Sound on")

        s.aiMode = .off
        XCTAssertEqual(SettingsSummary.ai(s), "Built-in engine only")

        XCTAssertEqual(SettingsSummary.text(KeyboardSettings()), "No shortcuts · No words")
        s.shortcuts = [TextShortcut(trigger: "a", expansion: "b")]
        s.personalWords = ["x", "y"]
        XCTAssertEqual(SettingsSummary.text(s), "1 shortcut · 2 words")
    }

    func testToolbarSummaryCountsVisibleButtons() {
        var s = KeyboardSettings()
        let visible = ToolbarLayout.visibleItems(s.toolbarItems).count
        XCTAssertEqual(SettingsSummary.toolbar(s), "\(visible) toolbar buttons · keeps 30 clips")
        s.toolbarItems = s.toolbarItems.map { var e = $0; e.visible = false; return e }
        s.clipboardMaxItems = 5
        XCTAssertEqual(SettingsSummary.toolbar(s), "0 toolbar buttons · keeps 5 clips")
    }

    func testAutocorrectCopyExistsForEveryLevel() {
        for level in AutocorrectLevel.allCases { XCTAssertFalse(level.blurb.isEmpty) }
        XCTAssertNil(AutocorrectLevel.off.example)
        XCTAssertEqual(AutocorrectLevel.gentle.example?.becomes, "the")
    }

    // MARK: Apple model report

    func testProbeReportParsing() {
        XCTAssertEqual(AppleModelReportParser.parse("[app] OK in 420ms (context 4096): the quick brown fox").status, .working)
        XCTAssertEqual(AppleModelReportParser.parse("[app] FoundationModels needs iOS 26+").status, .needsNewerOS)
        let ineligible = AppleModelReportParser.parse("[app] model unavailable: deviceNotEligible")
        XCTAssertEqual(ineligible.status, .unavailable)
        XCTAssertTrue(ineligible.headline.contains("can’t run"))
        XCTAssertTrue(AppleModelReportParser.parse("[app] model unavailable: appleIntelligenceNotEnabled").headline.contains("switched off"))
        XCTAssertTrue(AppleModelReportParser.parse("[app] model unavailable: modelNotReady").headline.contains("getting ready"))
        XCTAssertEqual(AppleModelReportParser.parse("[app] call failed: boom").status, .failed)
        XCTAssertEqual(AppleModelReportParser.parse("???").status, .unknown)
        XCTAssertEqual(AppleModelReportParser.parse("[app] OK in 1ms (context 4096): x").technical, "[app] OK in 1ms (context 4096): x")
        XCTAssertFalse(AppleModelReportParser.parse("[app] model unavailable: modelNotReady").isGood)
    }

    // MARK: legal

    /// The in-app attribution must stay word for word the one in docs/DATA_SOURCES.md.
    func testAttributionMatchesDataSourcesDoc() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let doc = try String(contentsOf: repo.appendingPathComponent("docs/DATA_SOURCES.md"), encoding: .utf8)
        let flattened = doc.replacingOccurrences(of: "\n> ", with: " ")
        XCTAssertTrue(flattened.contains(Legal.tatoebaAttribution), "attribution in Legal differs from docs/DATA_SOURCES.md")
    }

    func testAttributionHasRequiredElements() {
        let a = Legal.tatoebaAttribution
        XCTAssertTrue(a.contains("Tatoeba"))
        XCTAssertTrue(a.contains("CC BY 2.0 FR"))
        XCTAssertTrue(a.contains(Legal.tatoebaURL))
        XCTAssertTrue(a.contains(Legal.licenceURL))
        XCTAssertTrue(Legal.trademarkNotice.contains("not affiliated"))
    }
}
