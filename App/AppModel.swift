import SwiftUI

/// Launch-argument hooks used by the UI tests (App/UITestKeyboardHost keeps its own `-UITestKeyboardHost` switch
/// in OpenBoardApp). None of these change behaviour for a normal launch.
///   -OBFreshState        start from default settings and a first-run state
///   -OBDemoData          fill shortcuts / dictionary / phrases with sample content (screenshots)
///   -OBRoute <name>      open a screen directly (see `Route.launchPath`)
enum AppLaunch {
    static let arguments = CommandLine.arguments

    static func value(of flag: String) -> String? {
        guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }

    static var freshState: Bool { arguments.contains("-OBFreshState") }
    static var demoData: Bool { arguments.contains("-OBDemoData") }
    static var route: String? { value(of: "-OBRoute") }

    /// `-OBColorScheme dark|light` forces the appearance (UI-test screenshots); nil follows the system.
    static var colorScheme: ColorScheme? {
        switch value(of: "-OBColorScheme") {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    /// Setup step (1...3) to open straight away, from `-OBRoute setup1/2/3`.
    static var setupStep: Int? {
        guard let r = route, r.hasPrefix("setup"), let n = Int(r.dropFirst(5)), (1...3).contains(n) else { return nil }
        return n
    }
}

/// Persistent keys of the "did the user tick this step" checklist. iOS gives apps no way to see which keyboards
/// are enabled, so the steps are confirmed by the user, never guessed.
enum SetupKeys {
    static let onboarded = "ob.onboarded"
    static let added = "ob.setup.added"
    static let fullAccess = "ob.setup.fullAccess"
    static let switched = "ob.setup.switched"
    static let all = [onboarded, added, fullAccess, switched]
}

struct SetupRequest: Identifiable, Equatable {
    var step: Int
    var id: Int { step }
}

/// Single source of truth for the settings screens. Only the app writes the App Group (through `SettingsStore`);
/// the keyboard extension only reads it.
@MainActor
final class SettingsModel: ObservableObject {
    @Published var settings: KeyboardSettings {
        didSet { if settings != oldValue { SettingsStore.save(settings) } }
    }
    /// Set to present the setup guide.
    @Published var setup: SetupRequest?

    init() {
        if AppLaunch.freshState {
            SettingsStore.save(KeyboardSettings())
            for k in SetupKeys.all { UserDefaults.standard.removeObject(forKey: k) }
        }
        var s = SettingsStore.load()
        if AppLaunch.demoData { Self.fillDemo(&s) }
        settings = s
    }

    private static func fillDemo(_ s: inout KeyboardSettings) {
        s.shortcuts = [
            TextShortcut(trigger: "omw", expansion: "On my way!"),
            TextShortcut(trigger: "brb", expansion: "Be right back"),
            TextShortcut(trigger: "addr", expansion: "221B Baker Street, London"),
        ]
        s.personalWords = ["Anna", "Kubernetes", "Zoë", "OpenBoard"]
        s.pinnedPhrases = ["Thanks, talk soon!", "I’ll be there in 10 minutes."]
    }

    /// Makes sure a custom theme exists (seeded from `seed`) and selects it.
    func selectCustomTheme(seed: Theme) {
        if settings.customTheme == nil {
            var t = seed
            t.id = "custom"; t.name = "Custom"
            settings.customTheme = t
        }
        settings.themeID = "custom"
    }

    /// Back to factory settings. The wipe tokens are kept so earlier erase requests are not replayed.
    func resetAllSettings() {
        let learning = settings.learningResetToken
        let clipboard = settings.clipboardClearToken
        var fresh = KeyboardSettings()
        fresh.learningResetToken = learning
        fresh.clipboardClearToken = clipboard
        settings = fresh
    }

    func resetLayout() {
        let d = KeyboardSettings()
        settings.keyHeightScale = d.keyHeightScale
        settings.keyCornerRadius = d.keyCornerRadius
        settings.fontScale = d.fontScale
        settings.showNumberRow = d.showNumberRow
        settings.oneHanded = d.oneHanded
        settings.keyPopups = d.keyPopups
    }
}

enum Route: Hashable {
    case appearance, customTheme, layout, typing, ai, feedback, toolbar, toolbarButtons
    case shortcuts, dictionary, privacy, about, acknowledgements

    /// Navigation stack for `-OBRoute <name>` (UI tests); nil for unknown names and for the home screen.
    static func launchPath(_ name: String?) -> [Route] {
        switch name {
        case "appearance": return [.appearance]
        case "customTheme": return [.appearance, .customTheme]
        case "layout": return [.layout]
        case "typing": return [.typing]
        case "ai": return [.ai]
        case "feedback": return [.feedback]
        case "toolbar": return [.toolbar]
        case "toolbarButtons": return [.toolbar, .toolbarButtons]
        case "shortcuts": return [.shortcuts]
        case "dictionary": return [.dictionary]
        case "privacy": return [.privacy]
        case "about": return [.about]
        case "acknowledgements": return [.about, .acknowledgements]
        default: return []
        }
    }
}
