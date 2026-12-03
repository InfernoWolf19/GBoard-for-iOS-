import XCTest
import UIKit

private final class TrackpadRecorder: KeyboardViewDelegate {
    var actions: [KeyAction] = []
    var moves: [Int] = []
    var activeChanges: [Bool] = []
    func keyboardView(_ view: KeyboardView, didTrigger action: KeyAction) { actions.append(action) }
    func keyboardView(_ view: KeyboardView, requestsNextKeyboardFrom button: UIView, event: UIEvent) {}
    func keyboardView(_ view: KeyboardView, didMoveCursorBy offset: Int) { moves.append(offset) }
    func keyboardView(_ view: KeyboardView, trackpadActiveDidChange active: Bool) { activeChanges.append(active) }
}

/// The space-bar trackpad state machine, driven through the same touchBegan/Moved/Ended entry points as HitTestingTests.
@MainActor
final class ToolbarTrackpadTests: XCTestCase {
    private var window: UIWindow!
    private var recorder: TrackpadRecorder!
    private var kb: KeyboardView!

    override func setUp() {
        super.setUp()
        recorder = TrackpadRecorder()
        kb = makeKeyboard()
    }

    private func makeKeyboard(settings: KeyboardSettings = KeyboardSettings()) -> KeyboardView {
        let kb = KeyboardView()
        kb.showsGlobeKey = true
        kb.apply(settings: settings, theme: .light)
        kb.delegate = recorder
        let vc = UIViewController()
        kb.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(kb)
        NSLayoutConstraint.activate([
            kb.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
            kb.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
            kb.topAnchor.constraint(equalTo: vc.view.topAnchor),
        ])
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.layoutIfNeeded()
        kb.layoutIfNeeded()
        return kb
    }

    private func center(of action: KeyAction) -> CGPoint {
        let k = kb.keyViews.first { $0.action == action }!
        let r = k.superview!.convert(k.frame, to: kb)
        return CGPoint(x: r.midX, y: r.midY)
    }

    private func at(_ dx: CGFloat) -> CGPoint {
        let c = center(of: .space)
        return CGPoint(x: c.x + dx, y: c.y)
    }

    func testHoldThenDragMovesTheCursorOneCharacterPerTenPoints() {
        kb.touchBegan(id: 1, at: at(0))
        kb.fireTrackpadHold(id: 1)
        XCTAssertTrue(kb.isTrackpadActive)
        kb.touchMoved(id: 1, to: at(25))
        XCTAssertEqual(recorder.moves, [2])
        kb.touchMoved(id: 1, to: at(47))
        XCTAssertEqual(recorder.moves, [2, 2])
        kb.touchMoved(id: 1, to: at(7))
        XCTAssertEqual(recorder.moves, [2, 2, -4], "dragging back moves the cursor back")
        kb.touchEnded(id: 1, at: at(7))
        XCTAssertFalse(kb.isTrackpadActive)
        XCTAssertTrue(recorder.actions.isEmpty, "no space is typed after a trackpad drag")
        XCTAssertEqual(recorder.moves.reduce(0, +), 0)
    }

    func testDraggingLeftMovesNegative() {
        kb.touchBegan(id: 1, at: at(0))
        kb.fireTrackpadHold(id: 1)
        kb.touchMoved(id: 1, to: at(-31))
        XCTAssertEqual(recorder.moves, [-3])
        kb.touchEnded(id: 1, at: at(-31))
        XCTAssertTrue(recorder.actions.isEmpty)
    }

    func testSmallWobbleWhileHoldingDoesNotMoveTheCursor() {
        kb.touchBegan(id: 1, at: at(0))
        kb.fireTrackpadHold(id: 1)
        for dx in [3, -4, 6, -8, 9] as [CGFloat] { kb.touchMoved(id: 1, to: at(dx)) }
        XCTAssertTrue(recorder.moves.isEmpty)
    }

    func testDriftBeforeTheHoldFiresDoesNotCountTowardTheDrag() {
        kb.touchBegan(id: 1, at: at(0))
        kb.touchMoved(id: 1, to: at(8)) // still on the space bar, trackpad not active yet
        XCTAssertTrue(recorder.moves.isEmpty)
        kb.fireTrackpadHold(id: 1)      // origin is where the finger is now (+8)
        kb.touchMoved(id: 1, to: at(17))
        XCTAssertTrue(recorder.moves.isEmpty, "only 9 pt since the hold")
        kb.touchMoved(id: 1, to: at(18))
        XCTAssertEqual(recorder.moves, [1])
    }

    func testHoldThenReleaseInPlaceStillTypesASpace() {
        kb.touchBegan(id: 1, at: at(0))
        kb.fireTrackpadHold(id: 1)
        kb.touchEnded(id: 1, at: at(0))
        XCTAssertEqual(recorder.actions, [.space])
        XCTAssertTrue(recorder.moves.isEmpty)
        XCTAssertFalse(kb.isTrackpadActive)
    }

    func testQuickTapTypesASpaceAndNeverStartsTheTrackpad() {
        kb.touchBegan(id: 1, at: at(0))
        XCTAssertFalse(kb.isTrackpadActive)
        kb.touchEnded(id: 1, at: at(0))
        XCTAssertEqual(recorder.actions, [.space])
        XCTAssertTrue(recorder.activeChanges.isEmpty)
    }

    func testRealTimerActivatesTheTrackpadAfterTheHoldDelay() {
        kb.touchBegan(id: 1, at: at(0))
        XCTAssertFalse(kb.isTrackpadActive)
        RunLoop.current.run(until: Date().addingTimeInterval(KeyboardView.trackpadHoldDelay + 0.25))
        XCTAssertTrue(kb.isTrackpadActive)
        kb.touchEnded(id: 1, at: at(0))
    }

    func testSlidingOffTheSpaceBarBeforeTheHoldCancelsIt() {
        kb.touchBegan(id: 1, at: at(0))
        kb.touchMoved(id: 1, to: center(of: .returnKey))
        kb.fireTrackpadHold(id: 1)
        XCTAssertFalse(kb.isTrackpadActive)
        kb.touchEnded(id: 1, at: center(of: .returnKey))
        XCTAssertEqual(recorder.actions, [.returnKey])
    }

    func testOtherKeysAreDimmedWhileActiveAndRestoredAfter() {
        kb.touchBegan(id: 1, at: at(0))
        kb.fireTrackpadHold(id: 1)
        let q = kb.keyViews.first { $0.action == .character("q") }!
        let space = kb.keyViews.first { $0.action == .space }!
        XCTAssertLessThan(q.alpha, 0.5)
        XCTAssertEqual(space.alpha, 1)
        kb.touchEnded(id: 1, at: at(0))
        XCTAssertEqual(q.alpha, 1)
        XCTAssertEqual(recorder.activeChanges, [true, false])
    }

    func testCancelEndsTheTrackpadWithoutTypingOrMoving() {
        kb.touchBegan(id: 1, at: at(0))
        kb.fireTrackpadHold(id: 1)
        kb.touchMoved(id: 1, to: at(20))
        kb.touchCancelled(id: 1)
        XCTAssertFalse(kb.isTrackpadActive)
        XCTAssertTrue(recorder.actions.isEmpty)
        XCTAssertEqual(recorder.moves, [2])
    }

    func testDisabledInSettings() {
        var s = KeyboardSettings()
        s.spaceTrackpad = false
        kb = makeKeyboard(settings: s)
        kb.touchBegan(id: 1, at: at(0))
        kb.fireTrackpadHold(id: 1)
        XCTAssertFalse(kb.isTrackpadActive)
        kb.touchMoved(id: 1, to: at(30))
        kb.touchEnded(id: 1, at: at(30))
        XCTAssertTrue(recorder.moves.isEmpty)
        XCTAssertEqual(recorder.actions, [.space])
    }

    func testTrackpadDoesNotDisturbOtherKeysTypedAtTheSameTime() {
        let g = center(of: .character("g"))
        kb.touchBegan(id: 1, at: at(0))
        kb.fireTrackpadHold(id: 1)
        kb.touchBegan(id: 2, at: g)
        kb.touchEnded(id: 2, at: g)
        XCTAssertEqual(recorder.actions, [.character("g")])
        kb.touchMoved(id: 1, to: at(12))
        XCTAssertEqual(recorder.moves, [1])
        kb.touchEnded(id: 1, at: at(12))
    }
}
