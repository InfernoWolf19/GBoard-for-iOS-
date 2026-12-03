import XCTest
import UIKit

private final class RecordingFeedbackBackend: FeedbackBackend {
    enum Call: Equatable { case impact(UIImpactFeedbackGenerator.FeedbackStyle), selection, sound(UInt32), prepare }
    var calls: [Call] = []
    func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) { calls.append(.impact(style)) }
    func selection() { calls.append(.selection) }
    func sound(_ id: UInt32) { calls.append(.sound(id)) }
    func prepare() { calls.append(.prepare) }
}

final class FeedbackTests: XCTestCase {
    private func make(haptics: Bool = true, sound: Bool = true, strength: HapticStrength = .light, allowed: Bool = true) -> (KeyFeedback, RecordingFeedbackBackend) {
        let b = RecordingFeedbackBackend()
        let f = KeyFeedback(backend: b)
        f.allowed = allowed
        f.settings.haptics = haptics
        f.settings.soundClicks = sound
        f.settings.hapticStrength = strength
        return (f, b)
    }

    func testNothingFiresWithoutFullAccess() {
        let (f, b) = make(allowed: false)
        for e in [FeedbackEvent.letter, .delete, .modifier, .longPress, .slide] { f.play(e) }
        XCTAssertTrue(b.calls.isEmpty)
    }

    func testLetterGivesHapticAndClickSound() {
        let (f, b) = make()
        f.play(.letter)
        XCTAssertEqual(b.calls, [.impact(.light), .sound(KeyFeedback.letterSound)])
    }

    func testDeleteAndModifierUseTheirOwnStockSounds() {
        let (f, b) = make()
        f.play(.delete); f.play(.modifier)
        XCTAssertEqual(b.calls, [.impact(.light), .sound(1155), .impact(.light), .sound(1156)])
    }

    func testHapticStrengthIsHonoured() {
        for (strength, style) in [(HapticStrength.light, UIImpactFeedbackGenerator.FeedbackStyle.light),
                                  (.medium, .medium), (.heavy, .heavy)] {
            let (f, b) = make(sound: false, strength: strength)
            f.play(.letter)
            XCTAssertEqual(b.calls, [.impact(style)])
        }
    }

    func testHapticsOffStillAllowsSound() {
        let (f, b) = make(haptics: false)
        f.play(.letter)
        XCTAssertEqual(b.calls, [.sound(1104)])
    }

    func testSoundOffStillAllowsHaptics() {
        let (f, b) = make(sound: false)
        f.play(.letter)
        XCTAssertEqual(b.calls, [.impact(.light)])
    }

    func testSlideUsesSelectionTickAndLongPressIsFirmerAndSilent() {
        let (f, b) = make()
        f.play(.slide); f.play(.longPress)
        XCTAssertEqual(b.calls, [.selection, .impact(.medium)])
    }

    func testBothOffDoesNothing() {
        let (f, b) = make(haptics: false, sound: false)
        f.play(.letter)
        XCTAssertTrue(b.calls.isEmpty)
    }

    func testPrepareOnlyWhenUseful() {
        var (f, b) = make()
        f.prepare()
        XCTAssertEqual(b.calls, [.prepare])
        (f, b) = make(allowed: false)
        f.prepare()
        XCTAssertTrue(b.calls.isEmpty)
    }

    func testActionToEventMapping() {
        XCTAssertEqual(KeyFeedback.event(for: .character("a")), .letter)
        XCTAssertEqual(KeyFeedback.event(for: .space), .letter)
        XCTAssertEqual(KeyFeedback.event(for: .delete), .delete)
        for a in [KeyAction.shift, .returnKey, .globe, .emoji, .switchMode(.numbers)] {
            XCTAssertEqual(KeyFeedback.event(for: a), .modifier)
        }
    }

    @MainActor
    func testKeyboardViewRoutesKeyEventsThroughFeedback() {
        let kb = KeyboardView()
        let fake = RecordingFeedbackBackend()
        kb.feedback.backend = fake
        kb.feedbackAllowed = true
        var s = KeyboardSettings(); s.soundClicks = true
        kb.apply(settings: s, theme: .light)
        let vc = UIViewController()
        kb.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(kb)
        NSLayoutConstraint.activate([kb.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
                                     kb.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
                                     kb.topAnchor.constraint(equalTo: vc.view.topAnchor)])
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
        window.rootViewController = vc; window.makeKeyAndVisible(); vc.view.layoutIfNeeded()
        let key = kb.keyViews.first { $0.action == .character("a") }!
        let r = key.superview!.convert(key.frame, to: kb)
        kb.touchBegan(id: 1, at: CGPoint(x: r.midX, y: r.midY))
        XCTAssertEqual(fake.calls.first, .impact(.light))
        XCTAssertTrue(fake.calls.contains(.sound(1104)))
        kb.touchCancelled(id: 1)
    }
}
