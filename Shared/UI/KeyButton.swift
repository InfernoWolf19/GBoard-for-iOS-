import UIKit

final class KeyButton: UIButton {
    let action: KeyAction
    let isSpecial: Bool
    private var normalColor = UIColor.white
    private var pressedColor = UIColor.lightGray

    init(action: KeyAction) {
        self.action = action
        switch action {
        case .character, .space: self.isSpecial = false
        default: self.isSpecial = true
        }
        super.init(frame: .zero)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 0
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.6
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(theme: Theme, cornerRadius: CGFloat) {
        normalColor = (isSpecial ? theme.specialKey : theme.key).uiColor
        pressedColor = (isSpecial ? theme.specialKeyPressed : theme.keyPressed).uiColor
        layer.cornerRadius = cornerRadius
        setTitleColor(theme.text.uiColor, for: .normal)
        backgroundColor = isHighlighted ? pressedColor : normalColor
    }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? pressedColor : normalColor }
    }
}
