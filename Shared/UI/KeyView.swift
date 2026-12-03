import UIKit

/// One key. The view fills its whole grid cell (so there are no dead zones between keys); the visible key
/// is an inset rounded body inside it. Keys never handle touches themselves: `KeyboardView` routes every
/// touch to the nearest key.
final class KeyView: UIView {
    enum Variant { case normal, special, prominent }

    static let horizontalInset: CGFloat = 3
    static let verticalInset: CGFloat = 5

    let action: KeyAction
    var onActivate: (() -> Void)?

    private let body = UIView()
    private let label = UILabel()
    private let icon = UIImageView()
    private var normalColor = UIColor.white
    private var pressedColor = UIColor.lightGray
    private var variant = Variant.normal

    var isLetter: Bool {
        if case .character(let c) = action, c.count == 1, c.first!.isLetter { return true }
        return false
    }

    /// The visible key rectangle in this view's coordinates.
    var bodyFrame: CGRect { bounds.insetBy(dx: Self.horizontalInset, dy: Self.verticalInset) }

    var isPressed = false {
        didSet { if isPressed != oldValue { body.backgroundColor = isPressed ? pressedColor : normalColor } }
    }

    init(action: KeyAction) {
        self.action = action
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        body.layer.shadowColor = UIColor.black.cgColor
        body.layer.shadowOffset = CGSize(width: 0, height: 1)
        body.layer.shadowOpacity = 0.28
        body.layer.shadowRadius = 0
        addSubview(body)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        body.addSubview(label)
        icon.contentMode = .center
        body.addSubview(icon)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        body.frame = bodyFrame
        label.frame = body.bounds.insetBy(dx: 2, dy: 0)
        icon.frame = body.bounds
        body.layer.shadowPath = UIBezierPath(roundedRect: body.bounds, cornerRadius: body.layer.cornerRadius).cgPath
    }

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }

    func configure(title: String?, symbol: String?, fontSize: CGFloat, weight: UIFont.Weight,
                   variant: Variant, theme: Theme, cornerRadius: CGFloat) {
        self.variant = variant
        let textColor: UIColor
        switch variant {
        case .normal:
            normalColor = theme.key.uiColor; pressedColor = theme.keyPressed.uiColor; textColor = theme.text.uiColor
        case .special:
            normalColor = theme.specialKey.uiColor; pressedColor = theme.specialKeyPressed.uiColor; textColor = theme.text.uiColor
        case .prominent:
            normalColor = theme.accent.uiColor
            pressedColor = theme.accent.uiColor.withAlphaComponent(0.75)
            textColor = Self.contrastingText(for: theme.accent)
        }
        body.backgroundColor = isPressed ? pressedColor : normalColor
        body.layer.cornerRadius = cornerRadius
        label.text = title
        label.font = .systemFont(ofSize: fontSize, weight: weight)
        label.textColor = textColor
        label.isHidden = title == nil
        if let symbol {
            let config = UIImage.SymbolConfiguration(pointSize: fontSize, weight: .regular)
            icon.image = UIImage(systemName: symbol, withConfiguration: config)
            icon.tintColor = textColor
            icon.isHidden = false
        } else {
            icon.image = nil
            icon.isHidden = true
        }
        setNeedsLayout()
    }

    static func contrastingText(for color: RGBA) -> UIColor {
        let luminance = 0.299 * color.r + 0.587 * color.g + 0.114 * color.b
        return luminance > 0.6 ? .black : .white
    }
}
