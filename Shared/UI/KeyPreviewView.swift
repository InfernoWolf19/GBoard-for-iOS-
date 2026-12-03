import UIKit

/// iOS-style key balloon shown above a pressed key.
final class KeyPreviewView: UIView {
    private let shape = CAShapeLayer()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        shape.shadowColor = UIColor.black.cgColor
        shape.shadowOpacity = 0.3
        shape.shadowRadius = 3
        shape.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(shape)
        label.textAlignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// - Parameters:
    ///   - keyRect: the visible key, in the container's coordinates.
    ///   - minY: the highest y the balloon may reach (negative values reach into the suggestion bar).
    func show(text: String, keyRect: CGRect, container: CGRect, minY: CGFloat, theme: Theme, fontSize: CGFloat) {
        let bubbleW = max(keyRect.width * 1.55, 46)
        let naturalH = keyRect.height * 1.2
        var bubbleTop = keyRect.minY - naturalH - 6
        bubbleTop = max(bubbleTop, minY)
        let bubbleH = keyRect.minY - 6 - bubbleTop
        let x = min(max(keyRect.midX - bubbleW / 2, container.minX + 2), container.maxX - bubbleW - 2)

        let path = UIBezierPath()
        let textRect: CGRect
        if bubbleH >= 28 {
            let bubble = CGRect(x: x, y: bubbleTop, width: bubbleW, height: bubbleH)
            let neck = CGRect(x: keyRect.minX, y: bubble.maxY - 10, width: keyRect.width,
                              height: keyRect.maxY - bubble.maxY + 10)
            path.append(UIBezierPath(roundedRect: bubble, cornerRadius: 9))
            path.append(UIBezierPath(roundedRect: neck, cornerRadius: 6))
            textRect = bubble
        } else {
            // No room above (top row without a suggestion bar): just enlarge the key under the finger.
            let grown = keyRect.insetBy(dx: -6, dy: -4).offsetBy(dx: 0, dy: -2)
            path.append(UIBezierPath(roundedRect: grown, cornerRadius: 8))
            textRect = grown
        }
        let bounds = path.bounds.insetBy(dx: -8, dy: -8)
        frame = bounds
        let local = CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY)
        path.apply(local)
        shape.frame = CGRect(origin: .zero, size: bounds.size)
        shape.path = path.cgPath
        shape.fillColor = theme.key.uiColor.cgColor
        label.text = text
        label.font = .systemFont(ofSize: fontSize)
        label.textColor = theme.text.uiColor
        label.frame = textRect.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
    }
}
