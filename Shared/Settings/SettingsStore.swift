import Foundation

/// Where settings live, and how the app and the keyboard agree on them.
///
/// - The app writes to the App Group so the keyboard can read it (Apple: a keyboard may READ a shared container
///   without Full Access, but WRITE only with Full Access).
/// - The App Group only exists if the install was signed with that entitlement. Many sideloading setups (notably
///   free Apple IDs) cannot provide it; then `UserDefaults(suiteName:)` silently returns a PRIVATE store and the
///   app's settings never reach the keyboard. `isSharedContainerAvailable` detects this reliably.
/// - So the keyboard also has its own settings panel that saves to its private container. Every save is stamped
///   with a time and the keyboard uses whichever copy changed most recently.
enum SettingsStore {
    /// Comes from Info.plist (OBAppGroupID = group.<your bundle prefix>.openboard) so it always matches the signed
    /// entitlement; the fallback covers unit tests, whose host bundle has no such key.
    static let appGroupID: String = {
        (Bundle.main.object(forInfoDictionaryKey: "OBAppGroupID") as? String)
            .flatMap { $0.isEmpty || $0.contains("$(") ? nil : $0 } ?? "group.com.example.openboard"
    }()
    private static let legacyKey = "openboard.settings.v1"
    private static let envelopeKey = "openboard.settings.v2"

    struct Envelope: Codable, Equatable {
        var modifiedAt: Double
        var settings: KeyboardSettings
    }

    /// True only when this process really has the App Group container (the entitlement survived signing).
    static var isSharedContainerAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    /// The keyboard's (or app's) own private defaults.
    static var localDefaults: UserDefaults { .standard }

    // MARK: - Envelope I/O

    static func readEnvelope(from defaults: UserDefaults) -> Envelope? {
        if let data = defaults.data(forKey: envelopeKey),
           let envelope = try? JSONDecoder().decode(Envelope.self, from: data) {
            return envelope
        }
        // Settings saved by older builds: plain JSON, treated as the oldest possible change.
        if let data = defaults.data(forKey: legacyKey),
           let settings = try? JSONDecoder().decode(KeyboardSettings.self, from: data) {
            return Envelope(modifiedAt: 0, settings: settings)
        }
        return nil
    }

    static func writeEnvelope(_ settings: KeyboardSettings, to defaults: UserDefaults, at date: Date = Date()) {
        let envelope = Envelope(modifiedAt: date.timeIntervalSince1970, settings: settings)
        if let data = try? JSONEncoder().encode(envelope) { defaults.set(data, forKey: envelopeKey) }
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: legacyKey) }
    }

    // MARK: - App side

    static func load(from defaults: UserDefaults = sharedDefaults) -> KeyboardSettings {
        readEnvelope(from: defaults)?.settings ?? KeyboardSettings()
    }

    static func save(_ settings: KeyboardSettings, to defaults: UserDefaults = sharedDefaults, at date: Date = Date()) {
        writeEnvelope(settings, to: defaults, at: date)
    }

    // MARK: - Keyboard side

    /// The settings the keyboard should use: the most recently changed of the app's copy (if the App Group works)
    /// and the keyboard's own copy (changed from its in-keyboard settings panel).
    static func loadForKeyboard(shared: UserDefaults?, local: UserDefaults = localDefaults) -> KeyboardSettings {
        let fromApp = shared.flatMap(readEnvelope(from:))
        let fromKeyboard = readEnvelope(from: local)
        switch (fromApp, fromKeyboard) {
        case let (a?, k?): return a.modifiedAt >= k.modifiedAt ? a.settings : k.settings
        case let (a?, nil): return a.settings
        case let (nil, k?): return k.settings
        case (nil, nil): return KeyboardSettings()
        }
    }

    static func loadForKeyboard() -> KeyboardSettings {
        loadForKeyboard(shared: isSharedContainerAvailable ? sharedDefaults : nil)
    }

    /// Saves a change made inside the keyboard. Also updates the app's copy when that is possible (App Group present
    /// and Full Access granted), so the app shows the same values.
    static func saveFromKeyboard(_ settings: KeyboardSettings, local: UserDefaults = localDefaults,
                                 shared: UserDefaults? = nil, at date: Date = Date()) {
        writeEnvelope(settings, to: local, at: date)
        if let shared { writeEnvelope(settings, to: shared, at: date) }
    }
}
