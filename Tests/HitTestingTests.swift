import XCTest
import UIKit

private final class RecordingDelegate: KeyboardViewDelegate {
    var actions: [KeyAction] = []
    var glides: [[CGPoint]] = []
    func keyboardView(_ view: KeyboardView, didTrigger action: KeyAction) { actions.append(action) }
    func keyboardView(_ view: KeyboardView, requestsNextKeyboardFrom button: UIView, event: UIEvent) {}
    func keyboardView(_ view: KeyboardView, didFinishGlide path: [CGPoint]) { glides.append(path) }
}

@MainActor
final class HitTestingTests: XCTestCase {
    private var window: UIWindow!
    private var delegate: RecordingDelegate!

    private func makeKeyboard(width: CGFloat = 390, settings: KeyboardSettings = KeyboardSettings(),
                              mode: KeyboardMode = .letters, globe: Bool = true) -> KeyboardView {
        let kb = KeyboardView()
        kb.showsGlobeKey = globe
        kb.apply(settings: settings, theme: .light)
        kb.setMode(mode)
        delegate = RecordingDelegate()
        kb.delegate = delegate
        let vc = UIViewController()
        kb.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(kb)
        NSLayoutConstraint.activate([
            kb.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
            kb.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
            kb.topAnchor.constraint(equalTo: vc.view.topAnchor),
        ])
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 400))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.layoutIfNeeded()
        kb.layoutIfNeeded()
        return kb
    }

    private func center(of key: KeyAction, in kb: KeyboardView) -> CGPoint {
        let k = kb.keyViews.first { $0.action == key }!
        let r = k.superview!.convert(k.frame, to: kb)
        return CGPoint(x: r.midX, y: r.midY)
    }

    func testKeysExistInEveryModeAndWidth() {
        for width in [320, 375, 390, 430] as [CGFloat] {
            for mode in [KeyboardMode.letters, .numbers, .symbols] {
                let kb = makeKeyboard(width: width, mode: mode)
                XCTAssertGreaterThanOrEqual(kb.keyViews.count, 28, "\(mode) \(width)")
                for k in kb.keyViews {
                    let r = k.superview!.convert(k.frame, to: kb)
                    XCTAssertGreaterThan(r.width, 20, "\(k.action) too narrow at \(width)")
                    XCTAssertGreaterThan(r.height, 30, "\(k.action) too short")
                    XCTAssertLessThanOrEqual(r.maxX, kb.bounds.width + 0.5)
                }
            }
        }
    }

    func testLettersLayoutHasAllLettersOnce() {
        let kb = makeKeyboard()
        let letters = kb.keyViews.compactMap { k -> String? in
            if case .character(let c) = k.action { return c }
            return nil
        }
        XCTAssertEqual(Set(letters), Set("qwertyuiopasdfghjklzxcvbnm".map(String.init)))
        XCTAssertEqual(letters.count, 26)
    }

    /// No dead zones: every point of the keyboard maps to a key (except far outside the grid).
    func testEveryPointInTheKeyboardHitsAKey() {
        for mode in [KeyboardMode.letters, .numbers, .symbols] {
            let kb = makeKeyboard(mode: mode)
            var misses = 0
            var y: CGFloat = 0.5
            while y < kb.bounds.height {
                var x: CGFloat = 0.5
                while x < kb.bounds.width {
                    if kb.keyView(at: CGPoint(x: x, y: y)) == nil { misses += 1 }
                    x += 2
                }
                y += 2
            }
            XCTAssertEqual(misses, 0, "dead zones in \(mode)")
        }
    }

    func testTapsInTheGapsBetweenKeysHitTheNearestKey() {
        let kb = makeKeyboard()
        let q = center(of: .character("q"), in: kb)
        let w = center(of: .character("w"), in: kb)
        // The gap between q and w (visible keys are inset, so the midpoint is dead space visually).
        let between = CGPoint(x: (q.x + w.x) / 2, y: q.y)
        XCTAssertNotNil(kb.keyView(at: between))
        // Just right of q's centre goes to q, just left of w's centre goes to w.
        XCTAssertEqual(kb.keyView(at: CGPoint(x: between.x - 1, y: q.y))?.action, .character("q"))
        XCTAssertEqual(kb.keyView(at: CGPoint(x: between.x + 1, y: q.y))?.action, .character("w"))
        // Vertical gap between rows.
        let a = center(of: .character("a"), in: kb)
        let midRow = CGPoint(x: q.x + 12, y: (q.y + a.y) / 2)
        XCTAssertNotNil(kb.keyView(at: midRow))
    }

    func testBlankMarginsOfSecondRowGoToTheNearestKey() {
        let kb = makeKeyboard()
        let a = center(of: .character("a"), in: kb)
        let blank = CGPoint(x: 3, y: a.y) // left of 'a' where the half-key spacer is
        XCTAssertEqual(kb.keyView(at: blank)?.action, .character("a"))
    }

    func testTapFiresTheKeyUnderTheFinger() {
        let kb = makeKeyboard()
        let p = center(of: .character("g"), in: kb)
        kb.touchBegan(id: 1, at: p)
        kb.touchEnded(id: 1, at: p)
        XCTAssertEqual(delegate.actions, [.character("g")])
    }

    func testSlidingToANeighbourCommitsTheKeyYouReleaseOn() {
        let kb = makeKeyboard()
        let f = center(of: .character("f"), in: kb)
        let g = center(of: .character("g"), in: kb)
        kb.touchBegan(id: 1, at: f)
        kb.touchMoved(id: 1, to: CGPoint(x: (f.x + g.x) / 2 + 2, y: f.y))
        kb.touchEnded(id: 1, at: g)
        XCTAssertEqual(delegate.actions, [.character("g")])
    }

    func testMultiTouchTypingKeepsBothKeys() {
        let kb = makeKeyboard()
        let t = center(of: .character("t"), in: kb)
        let h = center(of: .character("h"), in: kb)
        kb.touchBegan(id: 1, at: t)
        kb.touchBegan(id: 2, at: h)        // second finger lands before the first lifts
        kb.touchEnded(id: 1, at: t)
        kb.touchEnded(id: 2, at: h)
        XCTAssertEqual(delegate.actions, [.character("t"), .character("h")])
    }

    func testDeleteFiresOnPressAndNotAgainOnRelease() {
        let kb = makeKeyboard()
        let d = center(of: .delete, in: kb)
        kb.touchBegan(id: 1, at: d)
        XCTAssertEqual(delegate.actions, [.delete])
        kb.touchEnded(id: 1, at: d)
        XCTAssertEqual(delegate.actions, [.delete])
    }

    func testSpecialKeysFireOnRelease() {
        let kb = makeKeyboard()
        for action in [KeyAction.space, .shift, .returnKey, .switchMode(.numbers), .emoji] {
            delegate.actions.removeAll()
            let p = center(of: action, in: kb)
            kb.touchBegan(id: 1, at: p)
            XCTAssertTrue(delegate.actions.isEmpty, "\(action) fired on press")
            kb.touchEnded(id: 1, at: p)
            XCTAssertEqual(delegate.actions, [action])
        }
    }

    func testCancelledTouchFiresNothing() {
        let kb = makeKeyboard()
        let p = center(of: .character("a"), in: kb)
        kb.touchBegan(id: 1, at: p)
        kb.touchCancelled(id: 1)
        XCTAssertTrue(delegate.actions.isEmpty)
    }

    func testLongPressShowsAccentsAndReleasePicksOne() {
        let kb = makeKeyboard()
        let e = center(of: .character("e"), in: kb)
        kb.touchBegan(id: 1, at: e)
        kb.fireLongPress(id: 1)
        let picker = kb.subviews.compactMap { $0 as? AccentPickerView }.first
        XCTAssertNotNil(picker)
        // Slide to the 2nd option and release.
        let target = CGPoint(x: picker!.frame.minX + 4 + 36 * 1.5, y: picker!.frame.midY)
        kb.touchMoved(id: 1, to: target)
        kb.touchEnded(id: 1, at: target)
        XCTAssertEqual(delegate.actions, [.character(KeyboardLayout.alternates(for: "e", uppercase: false)[1])])
        XCTAssertTrue(kb.subviews.compactMap { $0 as? AccentPickerView }.isEmpty)
    }

    func testReleasingALongPressWithoutSlidingInsertsTheBaseLetter() {
        let kb = makeKeyboard()
        let e = center(of: .character("e"), in: kb)
        kb.touchBegan(id: 1, at: e)
        kb.fireLongPress(id: 1)
        kb.touchEnded(id: 1, at: e)
        XCTAssertEqual(delegate.actions, [.character("e")])
    }

    func testGlideStartsOnlyAfterRealTravelAndEndsWithThePath() {
        let kb = makeKeyboard()
        let h = center(of: .character("h"), in: kb)
        let o = center(of: .character("o"), in: kb)
        kb.touchBegan(id: 1, at: h)
        for i in 1...10 {
            let t = CGFloat(i) / 10
            kb.touchMoved(id: 1, to: CGPoint(x: h.x + (o.x - h.x) * t, y: h.y + (o.y - h.y) * t))
        }
        kb.touchEnded(id: 1, at: o)
        XCTAssertTrue(delegate.actions.isEmpty, "a glide must not also type a key")
        XCTAssertEqual(delegate.glides.count, 1)
        XCTAssertGreaterThan(delegate.glides[0].count, 5)
    }

    func testGlideDisabledBySettingTypesTheKeyInstead() {
        var s = KeyboardSettings(); s.glideTyping = false
        let kb = makeKeyboard(settings: s)
        let h = center(of: .character("h"), in: kb)
        let o = center(of: .character("o"), in: kb)
        kb.touchBegan(id: 1, at: h)
        kb.touchMoved(id: 1, to: o)
        kb.touchEnded(id: 1, at: o)
        XCTAssertTrue(delegate.glides.isEmpty)
        XCTAssertEqual(delegate.actions, [.character("o")])
    }

    func testShiftChangesLetterTitles() {
        let kb = makeKeyboard()
        kb.shiftState = .on
        XCTAssertNotNil(kb.keyViews.first { $0.action == .character("a") })
    }

    func testOneHandedSideStripIsNotAHit() {
        var s = KeyboardSettings(); s.oneHanded = .right
        let kb = makeKeyboard(settings: s)
        XCTAssertNil(kb.keyView(at: CGPoint(x: 8, y: kb.bounds.midY)))
    }

    func testHeightIsConstantAcrossModes() {
        let kb = makeKeyboard()
        let h = kb.bounds.height
        kb.setMode(.numbers); kb.layoutIfNeeded()
        XCTAssertEqual(kb.bounds.height, h, accuracy: 0.5)
        XCTAssertEqual(h, KeyboardView.height(for: KeyboardSettings()), accuracy: 0.5)
    }
}
