import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Records a one-finger drag that starts on a letter key. A plain tap never becomes a glide.
final class GlideGestureRecognizer: UIGestureRecognizer {
    private(set) var path: [CGPoint] = []
    /// Return true if a glide may start at this point (a letter key is under it).
    var startAllowed: ((CGPoint) -> Bool)?
    var minimumTravel: CGFloat = 18
    private var startPoint = CGPoint.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard (event.allTouches?.count ?? 1) == 1, let touch = touches.first, let view else {
            state = .failed
            return
        }
        let p = touch.location(in: view)
        guard startAllowed?(p) ?? false else { state = .failed; return }
        path = [p]
        startPoint = p
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view, !path.isEmpty else { return }
        let p = touch.location(in: view)
        path.append(p)
        switch state {
        case .possible:
            if hypot(p.x - startPoint.x, p.y - startPoint.y) > minimumTravel { state = .began }
        case .began, .changed:
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first, let view, state == .began || state == .changed {
            path.append(touch.location(in: view))
        }
        state = (state == .began || state == .changed) ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = (state == .began || state == .changed) ? .cancelled : .failed
    }

    override func reset() {
        path = []
        startPoint = .zero
    }
}
