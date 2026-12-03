import UIKit

/// The strip at the bottom of every keyboard panel (clipboard, snippets, cursor pad): a back button that
/// returns to the keys on the left, a title in the middle and an optional action on the right.
final class PanelBottomBar: UIView {
    static let height: CGFloat = 40

    let backButton = UIButton(type: .system)
    let titleLabel = UILabel()
    let actionButton = UIButton(type: .system)
    private let separator = UIView()

    init(title: String, backIdentifier: String, actionTitle: String? = nil) {
        super.init(frame: .zero)
        backButton.setTitle("ABC", for: .normal)
        backButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        backButton.accessibilityLabel = "Back to keyboard"
        backButton.accessibilityIdentifier = backIdentifier
        backButton.contentHorizontalAlignment = .leading
        backButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 0)

        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textAlignment = .center

        actionButton.setTitle(actionTitle, for: .normal)
        actionButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .regular)
        actionButton.contentHorizontalAlignment = .trailing
        actionButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 14)
        actionButton.isHidden = actionTitle == nil

        separator.isUserInteractionEnabled = false
        for v in [separator, titleLabel, backButton, actionButton] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            backButton.leadingAnchor.constraint(equalTo: leadingAnchor),
            backButton.topAnchor.constraint(equalTo: topAnchor),
            backButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 76),
            actionButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            actionButton.topAnchor.constraint(equalTo: topAnchor),
            actionButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            actionButton.widthAnchor.constraint(equalToConstant: 96),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: backButton.trailingAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: actionButton.leadingAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(theme: Theme) {
        backgroundColor = theme.background.uiColor
        backButton.setTitleColor(theme.accent.uiColor, for: .normal)
        actionButton.setTitleColor(theme.accent.uiColor, for: .normal)
        actionButton.setTitleColor(theme.text.uiColor.withAlphaComponent(0.3), for: .disabled)
        titleLabel.textColor = theme.text.uiColor.withAlphaComponent(0.55)
        separator.backgroundColor = theme.text.uiColor.withAlphaComponent(0.12)
    }
}
