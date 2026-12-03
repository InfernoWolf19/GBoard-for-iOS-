import UIKit
import AudioToolbox

enum FeedbackEvent: Equatable {
    case letter      // letters, digits, symbols, space
    case delete
    case modifier    // shift, mode switch, return, globe, emoji
    case longPress   // accent strip appeared
    case slide       // finger slid onto another key
}

/// The hardware side, abstracted so the policy below can be unit-tested.
protocol FeedbackBackend {
    func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle)
    func selection()
    func sound(_ id: UInt32)
    func prepare()
}

final class SystemFeedbackBackend: FeedbackBackend {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let selectionGenerator = UISelectionFeedbackGenerator()

    func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let g: UIImpactFeedbackGenerator
        switch style {
        case .heavy: g = heavy
        case .medium: g = medium
        default: g = light
        }
        g.impactOccurred()
        g.prepare() // keep the Taptic Engine warm for the next key
    }

    func selection() { selectionGenerator.selectionChanged(); selectionGenerator.prepare() }
    func sound(_ id: UInt32) { AudioServicesPlaySystemSound(id) }
    func prepare() { light.prepare(); medium.prepare(); heavy.prepare(); selectionGenerator.prepare() }
}

/// Decides what haptic/sound each key event produces. Haptics and sound need Full Access in a keyboard
/// extension (Apple: no speaker access without it; haptics reported to need it), so nothing fires without it.
final class KeyFeedback {
    var backend: FeedbackBackend
    /// True when `hasFullAccess` (set by the controller).
    var allowed = false
    var settings = KeyboardSettings()

    // The stock iOS keyboard sounds.
    static let letterSound: UInt32 = 1104
    static let deleteSound: UInt32 = 1155
    static let modifierSound: UInt32 = 1156

    init(backend: FeedbackBackend = SystemFeedbackBackend()) { self.backend = backend }

    func prepare() { if allowed && settings.haptics { backend.prepare() } }

    func play(_ event: FeedbackEvent) {
        guard allowed else { return }
        if settings.haptics { haptic(for: event) }
        if settings.soundClicks, let id = Self.soundID(for: event) { backend.sound(id) }
    }

    static func soundID(for event: FeedbackEvent) -> UInt32? {
        switch event {
        case .letter: return letterSound
        case .delete: return deleteSound
        case .modifier: return modifierSound
        case .longPress, .slide: return nil
        }
    }

    private func style(for strength: HapticStrength) -> UIImpactFeedbackGenerator.FeedbackStyle {
        switch strength {
        case .light: return .light
        case .medium: return .medium
        case .heavy: return .heavy
        }
    }

    private func haptic(for event: FeedbackEvent) {
        switch event {
        case .letter, .modifier, .delete:
            backend.impact(style(for: settings.hapticStrength))
        case .longPress:
            backend.impact(.medium)
        case .slide:
            backend.selection()
        }
    }

    static func event(for action: KeyAction) -> FeedbackEvent {
        switch action {
        case .character, .space: return .letter
        case .delete: return .delete
        default: return .modifier
        }
    }
}
