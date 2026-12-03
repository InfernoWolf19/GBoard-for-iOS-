import Foundation

enum AutocorrectLevel: String, Codable, CaseIterable, Identifiable {
    case off, gentle, aggressive
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum OneHandedMode: String, Codable, CaseIterable, Identifiable {
    case off, left, right
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum HapticStrength: String, Codable, CaseIterable, Identifiable {
    case light, medium, heavy
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum AIMode: String, Codable, CaseIterable, Identifiable {
    /// Use Apple's on-device model when it works here, otherwise the local engine.
    case auto
    /// Local engine only.
    case off
    var id: String { rawValue }
    var title: String { self == .auto ? "On-device AI (automatic)" : "Off (local engine only)" }
}

struct TextShortcut: Codable, Equatable, Identifiable {
    var id = UUID()
    var trigger: String
    var expansion: String
}

struct KeyboardSettings: Codable, Equatable {
    // Appearance
    var themeID = "auto"
    var customTheme: Theme?
    var keyCornerRadius = 6.0
    var keyHeightScale = 1.0
    var fontScale = 1.0
    var showNumberRow = false
    var oneHanded = OneHandedMode.off
    var keyPopups = true
    // Typing
    var autoCapitalize = true
    var doubleSpacePeriod = true
    var longPressAccents = true
    var glideTyping = true
    var showSuggestions = true
    var autocorrect = AutocorrectLevel.gentle
    var learnFromTyping = true
    // Feedback (haptics and sound need Full Access)
    var haptics = true
    var hapticStrength = HapticStrength.light
    var soundClicks = false
    // AI
    var aiMode = AIMode.auto
    var aiRewriteActions = true
    // Personalisation
    var shortcuts: [TextShortcut] = []
    var personalWords: [String] = []
    /// Bumped by the app to ask the keyboard to wipe its learned data (the app can't reach the keyboard's container).
    var learningResetToken = 0
    // Toolbar, clipboard, cursor
    var toolbarItems: [ToolbarEntry] = ToolbarLayout.defaultEntries
    var pinnedPhrases: [String] = []
    var clipboardExpiry = ClipExpiry.day
    var clipboardMaxItems = 30
    /// Bumped by the app to ask the keyboard to wipe its clipboard history (private container).
    var clipboardClearToken = 0
    /// Long-press the space bar, then drag to move the cursor.
    var spaceTrackpad = true

    init() {}

    enum CodingKeys: String, CodingKey {
        case themeID, customTheme, keyCornerRadius, keyHeightScale, fontScale, showNumberRow, oneHanded,
             keyPopups, autoCapitalize, doubleSpacePeriod, longPressAccents, glideTyping, showSuggestions,
             autocorrect, learnFromTyping, haptics, hapticStrength, soundClicks, aiMode, aiRewriteActions,
             shortcuts, personalWords, learningResetToken, toolbarItems, pinnedPhrases, clipboardExpiry,
             clipboardMaxItems, clipboardClearToken, spaceTrackpad
    }

    /// Tolerant decoding: missing keys (from older saved versions) fall back to defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = KeyboardSettings()
        themeID = c.value(.themeID, d.themeID)
        customTheme = try? c.decodeIfPresent(Theme.self, forKey: .customTheme)
        keyCornerRadius = c.value(.keyCornerRadius, d.keyCornerRadius)
        keyHeightScale = c.value(.keyHeightScale, d.keyHeightScale)
        fontScale = c.value(.fontScale, d.fontScale)
        showNumberRow = c.value(.showNumberRow, d.showNumberRow)
        oneHanded = c.value(.oneHanded, d.oneHanded)
        keyPopups = c.value(.keyPopups, d.keyPopups)
        autoCapitalize = c.value(.autoCapitalize, d.autoCapitalize)
        doubleSpacePeriod = c.value(.doubleSpacePeriod, d.doubleSpacePeriod)
        longPressAccents = c.value(.longPressAccents, d.longPressAccents)
        glideTyping = c.value(.glideTyping, d.glideTyping)
        showSuggestions = c.value(.showSuggestions, d.showSuggestions)
        autocorrect = c.value(.autocorrect, d.autocorrect)
        learnFromTyping = c.value(.learnFromTyping, d.learnFromTyping)
        haptics = c.value(.haptics, d.haptics)
        hapticStrength = c.value(.hapticStrength, d.hapticStrength)
        soundClicks = c.value(.soundClicks, d.soundClicks)
        aiMode = c.value(.aiMode, d.aiMode)
        aiRewriteActions = c.value(.aiRewriteActions, d.aiRewriteActions)
        shortcuts = c.value(.shortcuts, d.shortcuts)
        personalWords = c.value(.personalWords, d.personalWords)
        learningResetToken = c.value(.learningResetToken, d.learningResetToken)
        toolbarItems = ToolbarLayout.normalized(c.value(.toolbarItems, d.toolbarItems))
        pinnedPhrases = c.value(.pinnedPhrases, d.pinnedPhrases)
        clipboardExpiry = c.value(.clipboardExpiry, d.clipboardExpiry)
        clipboardMaxItems = min(200, max(1, c.value(.clipboardMaxItems, d.clipboardMaxItems)))
        clipboardClearToken = c.value(.clipboardClearToken, d.clipboardClearToken)
        spaceTrackpad = c.value(.spaceTrackpad, d.spaceTrackpad)
    }

    /// Expands a typed shortcut trigger (case-insensitive), or nil.
    func expansion(for word: String) -> String? {
        let w = word.lowercased()
        return shortcuts.first { $0.trigger.lowercased() == w && !$0.trigger.isEmpty }?.expansion
    }
}

private extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}
