import UIKit

/// The strip of alternate characters shown on long-press.
final class AccentPickerView: UIView {
    private let cellWidth: CGFloat = 36
    private var labels: [UILabel] = []
    private(set) var highlighted: Int?
    let options: [String]
    private let theme: Theme

    init(options: [String], theme: Theme) {
        self.options = options
        self.theme = theme
        super.init(frame: CGRect(x: 0, y: 0, width: CGFloat(options.count) * 36 + 8, height: 50))
        backgroundColor = theme.key.uiColor
        layer.cornerRadius = 8
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.35
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 2)
        for (i, option) in options.enumerated() {
            let l = UILabel(frame: CGRect(x: 4 + CGFloat(i) * cellWidth, y: 4, width: cellWidth, height: 42))
            l.text = option
            l.textAlignment = .center
            l.font = .systemFont(ofSize: 24)
            l.textColor = theme.text.uiColor
            l.layer.cornerRadius = 6
            l.clipsToBounds = true
            addSubview(l)
            labels.append(l)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Highlights the option under x (in this view's coordinates); nil if outside the strip.
    func highlight(atX x: CGFloat) {
        let index = Int(floor((x - 4) / cellWidth))
        let valid = index >= 0 && index < options.count && x >= 0 && x <= bounds.width
        highlighted = valid ? index : nil
        for (i, l) in labels.enumerated() {
            let on = (i == highlighted)
            l.backgroundColor = on ? theme.accent.uiColor : .clear
            l.textColor = on ? (theme.isLightAccentContrastDark ? .black : .white) : theme.text.uiColor
        }
    }
}

private extension Theme {
    /// Choose black text on bright accent colors.
    var isLightAccentContrastDark: Bool {
        let luminance = 0.299 * accent.r + 0.587 * accent.g + 0.114 * accent.b
        return luminance > 0.6
    }
}
