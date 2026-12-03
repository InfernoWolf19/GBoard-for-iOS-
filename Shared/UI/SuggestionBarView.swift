import UIKit

protocol SuggestionBarDelegate: AnyObject {
    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: String)
}

/// QuickType-style bar: three suggestion slots with dividers (the first is the lead suggestion) and a ✨ menu button.
final class SuggestionBarView: UIView {
    static let height: CGFloat = 44

    weak var delegate: SuggestionBarDelegate?
    /// Called after a transient message has been shown for a while, so the owner can restore suggestions.
    var onMessageExpired: (() -> Void)?

    private final class Slot: UIButton {
        var highlightColor = UIColor.clear
        override var isHighlighted: Bool {
            didSet { backgroundColor = isHighlighted ? highlightColor : .clear }
        }
    }

    private let stack = UIStackView()
    private var slots: [Slot] = []
    private var dividers: [UIView] = []
    private let actionsButton = UIButton(type: .system)
    private var trailingConstraint: NSLayoutConstraint!
    private var messageToken = 0
    private var theme = Theme.light

    var actionsVisible: Bool {
        get { !actionsButton.isHidden }
        set {
            actionsButton.isHidden = !newValue
            trailingConstraint.constant = newValue ? -Self.height : 0
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        trailingConstraint = stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.height)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            trailingConstraint,
        ])
        for _ in 0..<3 {
            let b = Slot(type: .custom)
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
            b.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            b.accessibilityIdentifier = "ob-suggestion-\(slots.count)" // stable handle for XCUITest
            slots.append(b)
            stack.addArrangedSubview(b)
        }
        // Dividers sit between slots (and before the ✨ button).
        for _ in 0..<3 {
            let d = UIView()
            d.isUserInteractionEnabled = false
            d.translatesAutoresizingMaskIntoConstraints = false
            addSubview(d)
            dividers.append(d)
        }
        for (i, d) in dividers.enumerated() {
            let x: NSLayoutXAxisAnchor
            switch i {
            case 0: x = slots[1].leadingAnchor
            case 1: x = slots[2].leadingAnchor
            default: x = slots[2].trailingAnchor
            }
            NSLayoutConstraint.activate([
                d.leadingAnchor.constraint(equalTo: x),
                d.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
                d.centerYAnchor.constraint(equalTo: centerYAnchor),
                d.heightAnchor.constraint(equalToConstant: 22),
            ])
        }
        actionsButton.setImage(UIImage(systemName: "sparkles",
                                       withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal)
        actionsButton.accessibilityLabel = "AI actions"
        actionsButton.accessibilityIdentifier = "ob-ai-actions"
        actionsButton.showsMenuAsPrimaryAction = true
        actionsButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(actionsButton)
        NSLayoutConstraint.activate([
            actionsButton.topAnchor.constraint(equalTo: topAnchor),
            actionsButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            actionsButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            actionsButton.widthAnchor.constraint(equalToConstant: Self.height),
        ])
        apply(theme: .light)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(theme: Theme) {
        self.theme = theme
        backgroundColor = theme.background.uiColor
        for (i, s) in slots.enumerated() {
            s.setTitleColor(theme.text.uiColor, for: .normal)
            s.setTitleColor(theme.text.uiColor.withAlphaComponent(0.35), for: .disabled)
            s.titleLabel?.font = .systemFont(ofSize: 17, weight: i == 0 ? .semibold : .regular)
            s.highlightColor = theme.specialKey.uiColor.withAlphaComponent(0.6)
        }
        dividers.forEach { $0.backgroundColor = theme.text.uiColor.withAlphaComponent(0.18) }
        actionsButton.tintColor = theme.accent.uiColor
    }

    func update(_ suggestions: [String]) {
        messageToken += 1
        for (i, b) in slots.enumerated() {
            let title = i < suggestions.count ? suggestions[i] : nil
            b.setTitle(title, for: .normal)
            b.isEnabled = title != nil
            b.titleLabel?.font = .systemFont(ofSize: 17, weight: i == 0 ? .semibold : .regular)
        }
    }

    /// Sets the ✨ menu. Each item is (title, handler).
    func setMenu(_ items: [(title: String, handler: () -> Void)]) {
        actionsButton.menu = UIMenu(children: items.map { item in
            UIAction(title: item.title) { _ in item.handler() }
        })
    }

    /// Shows a short status message in the bar; `duration` nil keeps it until the next update.
    func showMessage(_ text: String, duration: TimeInterval? = 2.0) {
        messageToken += 1
        let token = messageToken
        for (i, b) in slots.enumerated() {
            b.setTitle(i == 1 ? text : nil, for: .normal)
            b.isEnabled = false
            b.titleLabel?.font = .systemFont(ofSize: 15, weight: .regular)
        }
        guard let duration else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, self.messageToken == token else { return }
            self.onMessageExpired?()
        }
    }

    @objc private func tapped(_ sender: UIButton) {
        guard let title = sender.title(for: .normal), !title.isEmpty else { return }
        delegate?.suggestionBar(self, didSelect: title)
    }
}
