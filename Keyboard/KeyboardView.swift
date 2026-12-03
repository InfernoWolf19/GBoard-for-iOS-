import UIKit

protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didTrigger action: KeyAction)
    func keyboardView(_ view: KeyboardView, requestsNextKeyboardFrom button: UIView, event: UIEvent)
}

final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?

    private(set) var mode: KeyboardMode = .letters
    var shiftState: ShiftState = .off { didSet { if shiftState != oldValue { refreshTitles() } } }
    var returnTitle: String = "return" { didSet { if returnTitle != oldValue { refreshTitles() } } }
    var showsGlobeKey: Bool = true { didSet { if showsGlobeKey != oldValue { rebuild() } } }

    private let rowsStack = UIStackView()
    private var keyButtons: [KeyButton] = []
    private var repeatTimer: Timer?
    private let haptics = UIImpactFeedbackGenerator(style: .light)

    override init(frame: CGRect) {
        super.init(frame: frame)
        rowsStack.axis = .vertical
        rowsStack.distribution = .fillEqually
        rowsStack.spacing = 10
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowsStack)
        NSLayoutConstraint.activate([
            rowsStack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            rowsStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
        ])
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setMode(_ newMode: KeyboardMode) {
        guard newMode != mode else { return }
        mode = newMode
        rebuild()
    }

    // MARK: - Building

    private func rebuild() {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        keyButtons.removeAll()

        for row in KeyboardLayout.rows(for: mode, showsGlobe: showsGlobeKey) {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.distribution = .fill
            rowStack.spacing = 6

            var views: [(UIView, CGFloat)] = []
            for item in row {
                switch item {
                case .spacer(let weight):
                    views.append((UIView(), weight))
                case .key(let action, let weight):
                    let button = makeButton(for: action)
                    keyButtons.append(button)
                    views.append((button, weight))
                }
            }
            for (view, _) in views { rowStack.addArrangedSubview(view) }
            if let (ref, refWeight) = views.first {
                for (view, weight) in views.dropFirst() {
                    view.widthAnchor.constraint(equalTo: ref.widthAnchor, multiplier: weight / refWeight).isActive = true
                }
            }
            rowsStack.addArrangedSubview(rowStack)
        }
        refreshTitles()
    }

    private func makeButton(for action: KeyAction) -> KeyButton {
        let button = KeyButton(action: action)
        switch action {
        case .globe:
            button.addTarget(self, action: #selector(globeTouched(_:event:)), for: .allTouchEvents)
        case .delete:
            button.addTarget(self, action: #selector(deleteDown(_:)), for: .touchDown)
            button.addTarget(self, action: #selector(deleteUp(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        default:
            button.addTarget(self, action: #selector(keyTapped(_:)), for: .touchUpInside)
        }
        return button
    }

    private func refreshTitles() {
        let upper = shiftState != .off
        for button in keyButtons {
            let title: String
            switch button.action {
            case .character(let c):
                title = (mode == .letters && upper) ? c.uppercased() : c
            case .shift:
                title = shiftState == .capsLock ? "⇪" : (shiftState == .on ? "⬆︎" : "⇧")
            case .delete: title = "⌫"
            case .space: title = "space"
            case .returnKey: title = returnTitle
            case .globe: title = "🌐"
            case .switchMode(let target):
                switch target {
                case .letters: title = "ABC"
                case .numbers: title = "123"
                case .symbols: title = "#+="
                }
            }
            button.setTitle(title, for: .normal)
            let isLetter: Bool = { if case .character = button.action { return true } else { return false } }()
            button.titleLabel?.font = .systemFont(ofSize: isLetter ? 22 : 15, weight: .regular)
            button.accessibilityLabel = title
        }
    }

    // MARK: - Touch handling

    @objc private func keyTapped(_ sender: KeyButton) {
        haptics.impactOccurred()
        delegate?.keyboardView(self, didTrigger: sender.action)
    }

    @objc private func globeTouched(_ sender: KeyButton, event: UIEvent) {
        delegate?.keyboardView(self, requestsNextKeyboardFrom: sender, event: event)
    }

    @objc private func deleteDown(_ sender: KeyButton) {
        haptics.impactOccurred()
        delegate?.keyboardView(self, didTrigger: .delete)
        repeatTimer?.invalidate()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.delegate?.keyboardView(self, didTrigger: .delete)
            }
        }
    }

    @objc private func deleteUp(_ sender: KeyButton) {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    deinit { repeatTimer?.invalidate() }
}
