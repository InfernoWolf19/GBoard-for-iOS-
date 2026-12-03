import UIKit

extension UIControl {
    /// Runs the target/action pairs registered for `event`. `sendActions(for:)` routes through UIApplication,
    /// which does not exist in this host-less unit test bundle, so it silently does nothing here.
    @MainActor func obFire(_ event: UIControl.Event) {
        for target in allTargets {
            guard let object = target as? NSObject else { continue }
            for name in actions(forTarget: target, forControlEvent: event) ?? [] {
                object.perform(Selector(name), with: self)
            }
        }
    }
}
