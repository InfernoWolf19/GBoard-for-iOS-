import Foundation

// Pure, UI-free logic behind the settings app: plain-language copy, input validation, row summaries,
// the Apple-model diagnostics interpreter and the legal notices. Lives in Shared/ so it is unit-tested
// (Tests/AppLogicTests.swift); it holds no state and touches no storage.

// MARK: - Plain-language copy

extension AutocorrectLevel {
    var blurb: String {
        switch self {
        case .off:
            return "Keeps exactly what you type. You still get suggestions to tap."
        case .gentle:
            return "Fixes clear slips such as swapped or doubled letters and leaves anything unusual alone."
        case .aggressive:
            return "Also fixes bigger or less certain typos, even a wrong first letter. Faster typing, but it may now and then change a word you meant."
        }
    }

    /// A before/after example shown under the description ("typed" -> "becomes"); nil when nothing changes.
    var example: (typed: String, becomes: String)? {
        switch self {
        case .off: return nil
        case .gentle: return ("teh", "the")
        case .aggressive: return ("rhe", "the")
        }
    }
}

extension OneHandedMode {
    var pickerTitle: String { self == .off ? "Off" : self.title }
}

// MARK: - Validation

enum ShortcutIssue: Equatable {
    case emptyTrigger, emptyExpansion, triggerHasWhitespace, triggerTooLong, duplicateTrigger, expansionEqualsTrigger

    var message: String {
        switch self {
        case .emptyTrigger: return "Type the short form you want to expand, for example “omw”."
        case .emptyExpansion: return "Type the text it should expand to."
        case .triggerHasWhitespace: return "A shortcut is a single word without spaces."
        case .triggerTooLong: return "Keep shortcuts to \(ShortcutValidator.maxTriggerLength) characters or fewer."
        case .duplicateTrigger: return "You already have a shortcut with this name."
        case .expansionEqualsTrigger: return "The expansion is the same as the shortcut, so nothing would change."
        }
    }
}

enum ShortcutValidator {
    static let maxTriggerLength = 24

    static func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// nil when the shortcut can be saved. `editing` is the id of the shortcut being edited (it may keep its own name).
    static func validate(trigger rawTrigger: String, expansion rawExpansion: String,
                         existing: [TextShortcut], editing: UUID? = nil) -> ShortcutIssue? {
        let trigger = clean(rawTrigger)
        let expansion = clean(rawExpansion)
        if trigger.isEmpty { return .emptyTrigger }
        if trigger.rangeOfCharacter(from: .whitespacesAndNewlines) != nil { return .triggerHasWhitespace }
        if trigger.count > maxTriggerLength { return .triggerTooLong }
        if existing.contains(where: { $0.id != editing && $0.trigger.lowercased() == trigger.lowercased() }) {
            return .duplicateTrigger
        }
        if expansion.isEmpty { return .emptyExpansion }
        if expansion.lowercased() == trigger.lowercased() { return .expansionEqualsTrigger }
        return nil
    }
}

enum DictionaryIssue: Equatable {
    case empty, containsWhitespace, tooLong, noLetters, duplicate

    var message: String {
        switch self {
        case .empty: return "Type a word to add."
        case .containsWhitespace: return "Add one word at a time (no spaces)."
        case .tooLong: return "That is too long for a word (\(DictionaryValidator.maxLength) characters at most)."
        case .noLetters: return "A word needs at least one letter."
        case .duplicate: return "That word is already in your dictionary."
        }
    }
}

enum DictionaryValidator {
    static let maxLength = 40

    static func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func validate(_ raw: String, existing: [String]) -> DictionaryIssue? {
        let word = clean(raw)
        if word.isEmpty { return .empty }
        if word.rangeOfCharacter(from: .whitespacesAndNewlines) != nil { return .containsWhitespace }
        if word.count > maxLength { return .tooLong }
        if word.rangeOfCharacter(from: .letters) == nil { return .noLetters }
        if existing.contains(where: { $0.lowercased() == word.lowercased() }) { return .duplicate }
        return nil
    }

    /// Case-insensitive alphabetical order, for display.
    static func sorted(_ words: [String]) -> [String] {
        words.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

// MARK: - Row summaries (shown under each Home row)

enum SettingsSummary {
    static func themeName(_ s: KeyboardSettings) -> String {
        switch s.themeID {
        case "auto": return "Automatic"
        case "custom": return "Custom"
        default: return Theme.presets.first { $0.id == s.themeID }?.name ?? "Light"
        }
    }

    static func appearance(_ s: KeyboardSettings) -> String { "\(themeName(s)) theme" }

    static func layout(_ s: KeyboardSettings) -> String {
        var parts = ["Height \(Int((s.keyHeightScale * 100).rounded()))%"]
        if s.showNumberRow { parts.append("Number row") }
        if s.oneHanded != .off { parts.append("\(s.oneHanded.title)-handed") }
        return parts.joined(separator: " · ")
    }

    static func typing(_ s: KeyboardSettings) -> String {
        var parts = ["Autocorrect \(s.autocorrect.title.lowercased())"]
        parts.append(s.glideTyping ? "Glide on" : "Glide off")
        return parts.joined(separator: " · ")
    }

    static func ai(_ s: KeyboardSettings) -> String {
        s.aiMode == .auto ? "Built-in engine + Apple on-device model" : "Built-in engine only"
    }

    static func feedback(_ s: KeyboardSettings) -> String {
        var parts: [String] = []
        parts.append(s.haptics ? "Haptics \(s.hapticStrength.title.lowercased())" : "Haptics off")
        parts.append(s.soundClicks ? "Sound on" : "Sound off")
        return parts.joined(separator: " · ")
    }

    static func toolbar(_ s: KeyboardSettings) -> String {
        let n = ToolbarLayout.visibleItems(s.toolbarItems).count
        return "\(n) toolbar \(n == 1 ? "button" : "buttons") · keeps \(s.clipboardMaxItems) clips"
    }

    static func text(_ s: KeyboardSettings) -> String {
        "\(count(s.shortcuts.count, "shortcut")) · \(count(s.personalWords.count, "word"))"
    }

    static func count(_ n: Int, _ noun: String) -> String {
        n == 0 ? "No \(noun)s" : "\(n) \(noun)\(n == 1 ? "" : "s")"
    }
}

// MARK: - Apple on-device model diagnostics

struct AppleModelReport: Equatable {
    enum Status: Equatable { case working, unavailable, needsNewerOS, failed, unknown }
    var status: Status
    var headline: String
    var advice: String
    /// The raw line from `AppleModelProbe`, for the "Technical details" disclosure.
    var technical: String

    var isGood: Bool { status == .working }
}

enum AppleModelReportParser {
    /// Turns the probe's technical line into something a person can act on.
    static func parse(_ raw: String) -> AppleModelReport {
        let lower = raw.lowercased()
        func report(_ s: AppleModelReport.Status, _ h: String, _ a: String) -> AppleModelReport {
            AppleModelReport(status: s, headline: h, advice: a, technical: raw)
        }
        if lower.contains("needs ios 26") {
            return report(.needsNewerOS, "Needs iOS 26 or later",
                          "Apple’s on-device model arrives with iOS 26. Until then OpenBoard uses its built-in engine, which works fully on its own.")
        }
        if lower.contains("model unavailable") {
            if lower.contains("devicenoteligible") || lower.contains("not eligible") {
                return report(.unavailable, "This iPhone can’t run Apple’s model",
                              "Apple Intelligence needs an iPhone 15 Pro or newer. OpenBoard keeps working with its built-in engine.")
            }
            if lower.contains("notenabled") || lower.contains("not enabled") {
                return report(.unavailable, "Apple Intelligence is switched off",
                              "Turn on Apple Intelligence in Settings > Apple Intelligence & Siri, then check again.")
            }
            if lower.contains("notready") || lower.contains("not ready") {
                return report(.unavailable, "The model is still getting ready",
                              "iOS is downloading or preparing it. Keep the phone on Wi-Fi and charging, then check again later.")
            }
            return report(.unavailable, "Apple’s model isn’t available right now",
                          "OpenBoard falls back to its built-in engine automatically.")
        }
        if lower.contains(" ok in ") {
            return report(.working, "Apple’s on-device model works",
                          "It answered from inside the app. The keyboard asks it for ✨ rewrites and falls back to the built-in engine if iOS doesn’t allow that inside a keyboard.")
        }
        if lower.contains("call failed") {
            return report(.failed, "The model didn’t answer",
                          "It is available but the test request failed. OpenBoard falls back to its built-in engine. Try again in a moment.")
        }
        return report(.unknown, "Couldn’t tell", "The check returned something unexpected. OpenBoard uses its built-in engine either way.")
    }
}

// MARK: - Legal

enum Legal {
    /// Required attribution for the bundled language model, word for word from docs/DATA_SOURCES.md
    /// (Tests/AppLogicTests.swift fails if the two drift apart).
    static let tatoebaAttribution = "Language-model statistics derived from sentences of the Tatoeba Project (https://tatoeba.org), (c) Tatoeba contributors, licensed under CC BY 2.0 FR (https://creativecommons.org/licenses/by/2.0/fr/)."
    static let tatoebaURL = "https://tatoeba.org"
    static let licenceURL = "https://creativecommons.org/licenses/by/2.0/fr/"
    static let changesNotice = "Changes: the sentences were reduced to word counts, pruned and quantised into the bundled model. No sentence from Tatoeba is stored or shipped."
    static let supplementNotice = "A small set of everyday chat sentences (about 300) was written for this project and is dedicated to the public domain (CC0)."
    static let trademarkNotice = "OpenBoard is an original keyboard. It is not affiliated with, endorsed by or sponsored by Google or Apple. Google and Gboard are trademarks of Google LLC. Apple, iPhone, iOS and SF Symbols are trademarks of Apple Inc."
}
