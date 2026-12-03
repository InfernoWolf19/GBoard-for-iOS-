import UIKit

final class KeyButton: UIButton {
    let action: KeyAction
    let isSpecial: Bool

    init(action: KeyAction) {
        self.action = action
        switch action {
        case .character, .space: self.isSpecial = false
        default: self.isSpecial = true
        }
        super.init(frame: .zero)
        layer.cornerRadius = 5
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 0
        setTitleColor(.label, for: .normal)
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.6
        isAccessibilityElement = true
        applyColors(pressed: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isHighlighted: Bool {
        didSet { applyColors(pressed: isHighlighted) }
    }

    private func applyColors(pressed: Bool) {
        let normal: UIColor
        let down: UIColor
        if isSpecial {
            normal = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.28, alpha: 1) : UIColor(white: 0.68, alpha: 1) }
            down = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
        } else {
            normal = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
            down = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.28, alpha: 1) : UIColor(white: 0.68, alpha: 1) }
        }
        backgroundColor = pressed ? down : normal
    }
}
