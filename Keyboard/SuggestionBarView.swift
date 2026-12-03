import UIKit

protocol SuggestionBarDelegate: AnyObject {
    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: String)
}

final class SuggestionBarView: UIView {
    weak var delegate: SuggestionBarDelegate?
    var onDiagnostics: (() -> Void)?
    private let stack = UIStackView()
    private var buttons: [UIButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -44),
        ])
        let diag = UIButton(type: .system)
        diag.setTitle("🧪", for: .normal)
        diag.accessibilityLabel = "Run AI diagnostics"
        diag.addTarget(self, action: #selector(diagTapped), for: .touchUpInside)
        diag.translatesAutoresizingMaskIntoConstraints = false
        addSubview(diag)
        NSLayoutConstraint.activate([
            diag.topAnchor.constraint(equalTo: topAnchor),
            diag.bottomAnchor.constraint(equalTo: bottomAnchor),
            diag.trailingAnchor.constraint(equalTo: trailingAnchor),
            diag.widthAnchor.constraint(equalToConstant: 44),
        ])
        for _ in 0..<3 {
            let b = UIButton(type: .system)
            b.titleLabel?.font = .systemFont(ofSize: 17)
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.setTitleColor(.label, for: .normal)
            b.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            buttons.append(b)
            stack.addArrangedSubview(b)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ suggestions: [String]) {
        for (i, b) in buttons.enumerated() {
            let title = i < suggestions.count ? suggestions[i] : nil
            b.setTitle(title, for: .normal)
            b.isEnabled = title != nil
        }
    }

    @objc private func diagTapped() { onDiagnostics?() }

    @objc private func tapped(_ sender: UIButton) {
        guard let title = sender.title(for: .normal), !title.isEmpty else { return }
        delegate?.suggestionBar(self, didSelect: title)
    }
}
