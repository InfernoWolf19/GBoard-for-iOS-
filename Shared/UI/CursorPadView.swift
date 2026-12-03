import UIKit

protocol CursorPadDelegate: AnyObject {
    func cursorPad(_ pad: CursorPadView, didRequest move: CursorMove)
    func cursorPadDidTapDelete(_ pad: CursorPadView)
    func cursorPadDidTapBack(_ pad: CursorPadView)
}

enum CursorPadAction: Equatable {
    case move(CursorMove)
    case delete

    var symbol: String {
        switch self {
        case .move(.left): return "chevron.left"
        case .move(.right): return "chevron.right"
        case .move(.up): return "chevron.up"
        case .move(.down): return "chevron.down"
        case .move(.wordLeft): return "chevron.left.2"
        case .move(.wordRight): return "chevron.right.2"
        case .move(.lineStart): return "arrow.left.to.line"
        case .move(.lineEnd): return "arrow.right.to.line"
        case .delete: return "delete.left"
        }
    }

    var label: String {
        switch self {
        case .move(.left): return "Left"
        case .move(.right): return "Right"
        case .move(.up): return "Up one line"
        case .move(.down): return "Down one line"
        case .move(.wordLeft): return "Previous word"
        case .move(.wordRight): return "Next word"
        case .move(.lineStart): return "Start of line"
        case .move(.lineEnd): return "End of line"
        case .delete: return "Delete"
        }
    }

    var identifier: String {
        switch self {
        case .move(.left): return "left"
        case .move(.right): return "right"
        case .move(.up): return "up"
        case .move(.down): return "down"
        case .move(.wordLeft): return "word-left"
        case .move(.wordRight): return "word-right"
        case .move(.lineStart): return "line-start"
        case .move(.lineEnd): return "line-end"
        case .delete: return "delete"
        }
    }
}

/// A key-like button that fills its whole grid cell (no dead zones); the visible body is inset.
final class CursorPadButton: UIControl {
    let action: CursorPadAction
    private let body = UIView()
    private let icon = UIImageView()
    private var normalColor = UIColor.white
    private var pressedColor = UIColor.lightGray

    init(action: CursorPadAction) {
        self.action = action
        super.init(frame: .zero)
        body.isUserInteractionEnabled = false
        body.layer.cornerRadius = 6
        body.layer.shadowColor = UIColor.black.cgColor
        body.layer.shadowOffset = CGSize(width: 0, height: 1)
        body.layer.shadowOpacity = 0.28
        body.layer.shadowRadius = 0
        icon.contentMode = .center
        icon.image = UIImage(systemName: action.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium))
        addSubview(body)
        body.addSubview(icon)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = action.label
        accessibilityIdentifier = "ob-cursor-\(action.identifier)"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        body.frame = bounds.insetBy(dx: KeyView.horizontalInset, dy: KeyView.verticalInset)
        icon.frame = body.bounds
    }

    func apply(theme: Theme, emphasized: Bool) {
        normalColor = (emphasized ? theme.specialKey : theme.key).uiColor
        pressedColor = (emphasized ? theme.specialKeyPressed : theme.keyPressed).uiColor
        icon.tintColor = theme.text.uiColor
        body.backgroundColor = isHighlighted ? pressedColor : normalColor
    }

    override var isHighlighted: Bool {
        didSet { body.backgroundColor = isHighlighted ? pressedColor : normalColor }
    }
}

/// Cursor pad panel: word/line jumps, arrows and a delete key. Everything repeats while held. This is what a
/// keyboard can do on iOS: it can MOVE the insertion point but cannot select text or select all.
final class CursorPadView: UIView {
    weak var delegate: CursorPadDelegate?

    private(set) var buttons: [CursorPadButton] = []
    private let bottomBar = PanelBottomBar(title: "Hold a button to repeat", backIdentifier: "ob-cursor-back")
    private var repeatTimer: Timer?
    private(set) var isRepeating = false

    static let layout: [[CursorPadAction]] = [
        [.move(.wordLeft), .move(.up), .move(.wordRight)],
        [.move(.left), .delete, .move(.right)],
        [.move(.lineStart), .move(.down), .move(.lineEnd)],
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        for action in Self.layout.flatMap({ $0 }) {
            let b = CursorPadButton(action: action)
            b.addTarget(self, action: #selector(pressed(_:)), for: .touchDown)
            b.addTarget(self, action: #selector(released), for: [.touchUpInside, .touchUpOutside, .touchCancel])
            addSubview(b)
            buttons.append(b)
        }
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        addSubview(bottomBar)
        NSLayoutConstraint.activate([
            bottomBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        apply(theme: .light)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { repeatTimer?.invalidate() }

    func button(for action: CursorPadAction) -> CursorPadButton? { buttons.first { $0.action == action } }

    func apply(theme: Theme) {
        backgroundColor = theme.background.uiColor
        bottomBar.apply(theme: theme)
        for b in buttons { b.apply(theme: theme, emphasized: b.action != .move(.up) && b.action != .move(.down) && b.action != .move(.left) && b.action != .move(.right)) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - PanelBottomBar.height))
        let rows = Self.layout.count
        let cols = Self.layout[0].count
        let w = area.width / CGFloat(cols), h = area.height / CGFloat(rows)
        for (i, b) in buttons.enumerated() {
            b.frame = CGRect(x: CGFloat(i % cols) * w, y: CGFloat(i / cols) * h, width: w, height: h)
        }
    }

    // MARK: - Actions

    @objc private func pressed(_ sender: CursorPadButton) {
        fire(sender.action)
        startRepeat(sender.action)
    }

    @objc private func released() { stopRepeat() }
    @objc private func backTapped() { stopRepeat(); delegate?.cursorPadDidTapBack(self) }

    private func fire(_ action: CursorPadAction) {
        switch action {
        case .move(let move): delegate?.cursorPad(self, didRequest: move)
        case .delete: delegate?.cursorPadDidTapDelete(self)
        }
    }

    private func startRepeat(_ action: CursorPadAction) {
        stopRepeat()
        isRepeating = true
        let interval: TimeInterval
        if case .move(let m) = action, m.needsContext { interval = 0.16 } else { interval = 0.07 }
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            guard let self, self.isRepeating else { return }
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.fire(action)
            }
        }
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
        isRepeating = false
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { stopRepeat() }
    }
}
