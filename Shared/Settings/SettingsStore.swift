import Foundation

/// Settings are written by the app and read by the keyboard through an App Group.
/// Apple: a keyboard may READ the shared container without Full Access but only WRITE it with Full Access,
/// so the keyboard never writes here; it keeps its own learned data in its private container.
enum SettingsStore {
    static let appGroupID = "group.com.example.openboard"
    private static let key = "openboard.settings.v1"

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static func load(from defaults: UserDefaults = sharedDefaults) -> KeyboardSettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(KeyboardSettings.self, from: data) else {
            return KeyboardSettings()
        }
        return settings
    }

    static func save(_ settings: KeyboardSettings, to defaults: UserDefaults = sharedDefaults) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}
