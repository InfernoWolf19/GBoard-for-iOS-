import UIKit

protocol ToolbarViewDelegate: AnyObject {
    func toolbarView(_ toolbar: ToolbarView, didTap item: ToolbarItemID)
}

/// The Gboard-style row of icon buttons that swaps in for the suggestions. Buttons share the width equally
/// (never narrower than 44 pt; the row scrolls if there are too many). Every button fills its whole cell, so
/// there are no dead zones between icons.
final class ToolbarView: UIView {
    static let minButtonWidth: CGFloat = 44

    weak var delegate: ToolbarViewDelegate?

    private final class ToolButton: UIButton {
        let item: ToolbarItemID
        var highlightColor = UIColor.clear { didSet { updateHighlight() } }
        private let pill = UIView()

        init(item: ToolbarItemID) {
            self.item = item
            super.init(frame: .zero)
            pill.isUserInteractionEnabled = false
            pill.layer.cornerRadius = 8
            pill.alpha = 0
            insertSubview(pill, at: 0)
            let config = UIImage.SymbolConfiguration(pointSize: 19, weight: .regular)
            setImage(UIImage(systemName: item.symbol, withConfiguration: config), for: .normal)
            accessibilityLabel = item.title
            accessibilityIdentifier = "ob-tool-\(item.rawValue)"
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layoutSubviews() {
            super.layoutSubviews()
            pill.frame = bounds.insetBy(dx: 4, dy: 6)
            sendSubviewToBack(pill)
        }
        override var isHighlighted: Bool { didSet { updateHighlight() } }
        private func updateHighlight() {
            pill.backgroundColor = highlightColor
            pill.alpha = isHighlighted ? 1 : 0
        }
    }

    private let scroll = UIScrollView()
    private var buttons: [ToolButton] = []
    private var theme = Theme.light
    private var aiMenu: UIMenu?

    var items: [ToolbarItemID] { buttons.map(\.item) }

    /// The button for `item`, if it is currently shown.
    func button(for item: ToolbarItemID) -> UIButton? { buttons.first { $0.item == item } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = false
        scroll.delaysContentTouches = false
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setItems(_ newItems: [ToolbarItemID]) {
        guard newItems != items else { return }
        buttons.forEach { $0.removeFromSuperview() }
        buttons = newItems.map { item in
            let b = ToolButton(item: item)
            if item == .ai {
                b.menu = aiMenu
                b.showsMenuAsPrimaryAction = true
            } else {
                b.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            }
            scroll.addSubview(b)
            return b
        }
        applyColors()
        setNeedsLayout()
    }

    /// Sets the ✨ button's menu (the same items as the suggestion bar's ✨ menu).
    func setAIMenu(_ menu: UIMenu?) {
        aiMenu = menu
        button(for: .ai)?.menu = menu
    }

    func apply(theme: Theme) {
        self.theme = theme
        applyColors()
    }

    private func applyColors() {
        for b in buttons {
            b.tintColor = b.item == .ai ? theme.accent.uiColor : theme.text.uiColor.withAlphaComponent(0.85)
            b.highlightColor = theme.specialKey.uiColor.withAlphaComponent(0.7)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        guard !buttons.isEmpty else { return }
        let width = max(Self.minButtonWidth, bounds.width / CGFloat(buttons.count))
        for (i, b) in buttons.enumerated() {
            b.frame = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: bounds.height)
        }
        scroll.contentSize = CGSize(width: width * CGFloat(buttons.count), height: bounds.height)
    }

    @objc private func tapped(_ sender: UIButton) {
        guard let b = sender as? ToolButton else { return }
        delegate?.toolbarView(self, didTap: b.item)
    }
}
