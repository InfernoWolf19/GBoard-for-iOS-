import UIKit

protocol SuggestionBarDelegate: AnyObject {
    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: String)
}

final class SuggestionBarView: UIView {
    weak var delegate: SuggestionBarDelegate?
    /// Called after a transient message has been shown for a while, so the owner can restore suggestions.
    var onMessageExpired: (() -> Void)?
    private var messageToken = 0

    private let stack = UIStackView()
    private let actionsButton = UIButton(type: .system)
    private var buttons: [UIButton] = []
    private var theme = Theme.light

    var actionsVisible: Bool {
        get { !actionsButton.isHidden }
        set { actionsButton.isHidden = !newValue; trailingConstraint.constant = newValue ? -44 : 0 }
    }
    private var trailingConstraint: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        trailingConstraint = stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -44)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            trailingConstraint,
        ])
        actionsButton.setTitle("✨", for: .normal)
        actionsButton.accessibilityLabel = "AI actions"
        actionsButton.showsMenuAsPrimaryAction = true
        actionsButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(actionsButton)
        NSLayoutConstraint.activate([
            actionsButton.topAnchor.constraint(equalTo: topAnchor),
            actionsButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            actionsButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            actionsButton.widthAnchor.constraint(equalToConstant: 44),
        ])
        for _ in 0..<3 {
            let b = UIButton(type: .system)
            b.titleLabel?.font = .systemFont(ofSize: 17)
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            buttons.append(b)
            stack.addArrangedSubview(b)
        }
        apply(theme: .light)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(theme: Theme) {
        self.theme = theme
        backgroundColor = theme.background.uiColor
        buttons.forEach { $0.setTitleColor(theme.text.uiColor, for: .normal) }
        actionsButton.setTitleColor(theme.accent.uiColor, for: .normal)
    }

    func update(_ suggestions: [String]) {
        messageToken += 1
        for (i, b) in buttons.enumerated() {
            let title = i < suggestions.count ? suggestions[i] : nil
            b.setTitle(title, for: .normal)
            b.isEnabled = title != nil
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
        for (i, b) in buttons.enumerated() {
            b.setTitle(i == 1 ? text : nil, for: .normal)
            b.isEnabled = false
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
