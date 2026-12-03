import UIKit
import AudioToolbox

protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didTrigger action: KeyAction)
    func keyboardView(_ view: KeyboardView, requestsNextKeyboardFrom button: UIView, event: UIEvent)
    func keyboardViewRequestsFullWidth(_ view: KeyboardView)
    func keyboardView(_ view: KeyboardView, didFinishGlide path: [CGPoint])
}

extension KeyboardViewDelegate {
    func keyboardViewRequestsFullWidth(_ view: KeyboardView) {}
    func keyboardView(_ view: KeyboardView, didFinishGlide path: [CGPoint]) {}
}

final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?

    private(set) var mode: KeyboardMode = .letters
    private(set) var settings = KeyboardSettings()
    private(set) var theme = Theme.light

    var shiftState: ShiftState = .off { didSet { if shiftState != oldValue { refreshTitles() } } }
    var returnTitle: String = "return" { didSet { if returnTitle != oldValue { refreshTitles() } } }
    var showsGlobeKey: Bool = true { didSet { if showsGlobeKey != oldValue { rebuild() } } }
    /// Haptics and sounds are only active when the user has granted Full Access (set by the controller).
    var feedbackAllowed = false
    /// Set by the controller to temporarily show the keyboard at full width.
    var forceFullWidth = false { didSet { if forceFullWidth != oldValue { updateWidthConstraints() } } }

    /// Frames of letter keys in this view's coordinate space (for glide typing).
    private(set) var letterKeyCenters: [String: CGPoint] = [:]
    /// Average letter-key width, measured from the laid-out keys (used to scale glide matching).
    private(set) var measuredKeyWidth: CGFloat = 0
    var keyWidthEstimate: CGFloat { measuredKeyWidth > 0 ? measuredKeyWidth : (bounds.width * oneHandedFactor) / 10.8 }

    private let rowsStack = UIStackView()
    private var keyButtons: [KeyButton] = []
    private var repeatTimer: Timer?
    private var heightConstraint: NSLayoutConstraint!
    private var widthConstraint: NSLayoutConstraint?
    private var leadingConstraint: NSLayoutConstraint!
    private var trailingConstraint: NSLayoutConstraint!
    private let sideButton = UIButton(type: .system)
    private let previewBubble = UILabel()
    private var accentPicker: AccentPickerView?
    private let glide = GlideGestureRecognizer()
    private let trailLayer = CAShapeLayer()
    private var sideLeading: NSLayoutConstraint!
    private var sideTrailing: NSLayoutConstraint!
    private let rowSpacing: CGFloat = 10

    private var oneHandedFactor: CGFloat {
        (settings.oneHanded != .off && !forceFullWidth) ? 0.84 : 1
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        rowsStack.axis = .vertical
        rowsStack.distribution = .fillEqually
        rowsStack.spacing = rowSpacing
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowsStack)

        leadingConstraint = rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3)
        trailingConstraint = rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3)
        heightConstraint = heightAnchor.constraint(equalToConstant: 216)
        heightConstraint.priority = .required
        NSLayoutConstraint.activate([
            rowsStack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            rowsStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            leadingConstraint, trailingConstraint, heightConstraint,
        ])

        sideButton.setTitle("⤢", for: .normal)
        sideButton.titleLabel?.font = .systemFont(ofSize: 20)
        sideButton.accessibilityLabel = "Full width keyboard"
        sideButton.addTarget(self, action: #selector(sideTapped), for: .touchUpInside)
        sideButton.translatesAutoresizingMaskIntoConstraints = false
        sideButton.isHidden = true
        addSubview(sideButton)
        sideLeading = sideButton.leadingAnchor.constraint(equalTo: leadingAnchor)
        sideTrailing = sideButton.trailingAnchor.constraint(equalTo: trailingAnchor)
        NSLayoutConstraint.activate([
            sideButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            sideButton.widthAnchor.constraint(equalToConstant: 36),
        ])

        previewBubble.textAlignment = .center
        previewBubble.layer.cornerRadius = 8
        previewBubble.clipsToBounds = true
        previewBubble.isHidden = true
        addSubview(previewBubble)

        trailLayer.fillColor = nil
        trailLayer.lineWidth = 5
        trailLayer.lineCap = .round
        trailLayer.lineJoin = .round
        trailLayer.zPosition = 20
        layer.addSublayer(trailLayer)
        glide.startAllowed = { [weak self] p in self?.glideMayStart(at: p) ?? false }
        glide.addTarget(self, action: #selector(glideChanged(_:)))
        addGestureRecognizer(glide)

        apply(settings: KeyboardSettings(), theme: .light)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Configuration

    func apply(settings newSettings: KeyboardSettings, theme newTheme: Theme) {
        let layoutChanged = newSettings.showNumberRow != settings.showNumberRow
            || newSettings.oneHanded != settings.oneHanded
            || newSettings.keyHeightScale != settings.keyHeightScale
            || newSettings.fontScale != settings.fontScale
            || newSettings.longPressAccents != settings.longPressAccents
        settings = newSettings
        theme = newTheme
        backgroundColor = theme.background.uiColor
        if layoutChanged { rebuild() } else { restyle() }
        updateWidthConstraints()
    }

    func setMode(_ newMode: KeyboardMode) {
        guard newMode != mode else { return }
        mode = newMode
        rebuild()
    }

    private func updateWidthConstraints() {
        widthConstraint?.isActive = false
        widthConstraint = nil
        let narrow = settings.oneHanded != .off && !forceFullWidth
        leadingConstraint.isActive = false
        trailingConstraint.isActive = false
        if narrow {
            widthConstraint = rowsStack.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.84)
            widthConstraint?.isActive = true
            if settings.oneHanded == .left {
                leadingConstraint.isActive = true
            } else {
                trailingConstraint.isActive = true
            }
        } else {
            leadingConstraint.isActive = true
            trailingConstraint.isActive = true
        }
        sideButton.isHidden = !narrow
        sideTrailing.isActive = narrow && settings.oneHanded == .left
        sideLeading.isActive = narrow && settings.oneHanded == .right
    }

    // MARK: - Building

    private var rowHeight: CGFloat { 46 * CGFloat(settings.keyHeightScale) }

    /// Total height for the given settings; used by the app's preview.
    static func height(for settings: KeyboardSettings) -> CGFloat {
        let rows = settings.showNumberRow ? 5 : 4
        return CGFloat(rows) * 46 * CGFloat(settings.keyHeightScale) + CGFloat(rows - 1) * 10 + 12
    }

    private func rebuild() {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        keyButtons.removeAll()

        let rows = KeyboardLayout.rows(for: mode, showsGlobe: showsGlobeKey,
                                       showsNumberRow: settings.showNumberRow && mode == .letters)
        heightConstraint.constant = CGFloat(rows.count) * rowHeight + CGFloat(rows.count - 1) * rowSpacing + 12

        for row in rows {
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
        restyle()
        setNeedsLayout()
    }

    private func makeButton(for action: KeyAction) -> KeyButton {
        let button = KeyButton(action: action)
        switch action {
        case .globe:
            button.addTarget(self, action: #selector(globeTouched(_:event:)), for: .allTouchEvents)
        case .delete:
            button.addTarget(self, action: #selector(deleteDown(_:)), for: .touchDown)
            button.addTarget(self, action: #selector(deleteUp(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        case .character(let c):
            button.addTarget(self, action: #selector(keyDown(_:)), for: .touchDown)
            button.addTarget(self, action: #selector(keyTapped(_:)), for: .touchUpInside)
            button.addTarget(self, action: #selector(keyReleased(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
            if settings.longPressAccents, !KeyboardLayout.alternates(for: c, uppercase: false).isEmpty {
                let press = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
                press.minimumPressDuration = 0.35
                button.addGestureRecognizer(press)
            }
        default:
            button.addTarget(self, action: #selector(keyTapped(_:)), for: .touchUpInside)
            button.addTarget(self, action: #selector(feedbackOnDown), for: .touchDown)
        }
        return button
    }

    private func restyle() {
        for button in keyButtons {
            button.apply(theme: theme, cornerRadius: CGFloat(settings.keyCornerRadius))
        }
        previewBubble.backgroundColor = theme.key.uiColor
        previewBubble.textColor = theme.text.uiColor
        sideButton.setTitleColor(theme.accent.uiColor, for: .normal)
        trailLayer.strokeColor = theme.accent.uiColor.withAlphaComponent(0.7).cgColor
    }

    private func displayTitle(for c: String) -> String {
        (mode == .letters && shiftState != .off) ? c.uppercased() : c
    }

    private func refreshTitles() {
        for button in keyButtons {
            let title: String
            switch button.action {
            case .character(let c): title = displayTitle(for: c)
            case .shift: title = shiftState == .capsLock ? "⇪" : (shiftState == .on ? "⬆︎" : "⇧")
            case .delete: title = "⌫"
            case .space: title = "space"
            case .returnKey: title = returnTitle
            case .globe: title = "🌐"
            case .emoji: title = "🙂"
            case .switchMode(let target):
                switch target {
                case .letters: title = "ABC"
                case .numbers: title = "123"
                case .symbols: title = "#+="
                }
            }
            button.setTitle(title, for: .normal)
            let isChar: Bool = { if case .character = button.action { return true } else { return false } }()
            let base: CGFloat = isChar ? 22 : 15
            button.titleLabel?.font = .systemFont(ofSize: base * CGFloat(settings.fontScale), weight: .regular)
            button.accessibilityLabel = title
        }
        updateLetterKeyCenters()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateLetterKeyCenters()
    }

    private func updateLetterKeyCenters() {
        var centers: [String: CGPoint] = [:]
        var widths: [CGFloat] = []
        for button in keyButtons {
            guard case .character(let c) = button.action,
                  c.count == 1, c.first!.isLetter, button.bounds.width > 0 else { continue }
            centers[c.lowercased()] = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: self)
            widths.append(button.bounds.width)
        }
        letterKeyCenters = centers
        if !widths.isEmpty { measuredKeyWidth = widths.reduce(0, +) / CGFloat(widths.count) }
    }

    // MARK: - Feedback

    @objc private func feedbackOnDown() { performFeedback() }

    private func performFeedback() {
        guard feedbackAllowed else { return }
        if settings.haptics {
            let style: UIImpactFeedbackGenerator.FeedbackStyle
            switch settings.hapticStrength {
            case .light: style = .light
            case .medium: style = .medium
            case .heavy: style = .heavy
            }
            UIImpactFeedbackGenerator(style: style).impactOccurred()
        }
        if settings.soundClicks { AudioServicesPlaySystemSound(1104) }
    }

    // MARK: - Touch handling

    @objc private func keyDown(_ sender: KeyButton) {
        performFeedback()
        guard settings.keyPopups, case .character(let c) = sender.action else { return }
        showPreview(for: sender, text: displayTitle(for: c))
    }

    @objc private func keyReleased(_ sender: KeyButton) {
        previewBubble.isHidden = true
    }

    @objc private func keyTapped(_ sender: KeyButton) {
        previewBubble.isHidden = true
        delegate?.keyboardView(self, didTrigger: sender.action)
    }

    @objc private func globeTouched(_ sender: KeyButton, event: UIEvent) {
        delegate?.keyboardView(self, requestsNextKeyboardFrom: sender, event: event)
    }

    @objc private func sideTapped() {
        delegate?.keyboardViewRequestsFullWidth(self)
    }

    @objc private func deleteDown(_ sender: KeyButton) {
        performFeedback()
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

    // MARK: - Glide typing

    private func glideMayStart(at point: CGPoint) -> Bool {
        guard settings.glideTyping, mode == .letters, accentPicker == nil else { return false }
        return keyButtons.contains { button in
            guard case .character(let c) = button.action, c.count == 1, c.first!.isLetter else { return false }
            return button.convert(button.bounds, to: self).contains(point)
        }
    }

    @objc private func glideChanged(_ g: GlideGestureRecognizer) {
        switch g.state {
        case .began, .changed:
            previewBubble.isHidden = true
            let path = UIBezierPath()
            if let first = g.path.first {
                path.move(to: first)
                for p in g.path.dropFirst() { path.addLine(to: p) }
            }
            trailLayer.path = path.cgPath
        case .ended:
            let points = g.path
            trailLayer.path = nil
            delegate?.keyboardView(self, didFinishGlide: points)
        default:
            trailLayer.path = nil
        }
    }

    // MARK: - Popups

    private func showPreview(for key: KeyButton, text: String) {
        let rect = key.convert(key.bounds, to: self)
        let w = max(rect.width * 1.5, 46)
        let h: CGFloat = 54
        let x = min(max(rect.midX - w / 2, 0), bounds.width - w)
        previewBubble.frame = CGRect(x: x, y: rect.minY - h - 2, width: w, height: h)
        previewBubble.font = .systemFont(ofSize: 30 * CGFloat(settings.fontScale))
        previewBubble.text = text
        previewBubble.isHidden = false
        bringSubviewToFront(previewBubble)
    }

    @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
        guard let key = gesture.view as? KeyButton, case .character(let c) = key.action else { return }
        switch gesture.state {
        case .began:
            previewBubble.isHidden = true
            let options = KeyboardLayout.alternates(for: c, uppercase: mode == .letters && shiftState != .off)
            guard !options.isEmpty else { return }
            let picker = AccentPickerView(options: options, theme: theme)
            let rect = key.convert(key.bounds, to: self)
            let x = min(max(rect.midX - picker.bounds.width / 2, 0), bounds.width - picker.bounds.width)
            picker.frame.origin = CGPoint(x: x, y: rect.minY - picker.bounds.height - 4)
            addSubview(picker)
            accentPicker = picker
            performFeedback()
        case .changed:
            guard let picker = accentPicker else { return }
            let p = gesture.location(in: picker)
            picker.highlight(atX: p.x)
        case .ended:
            if let picker = accentPicker {
                let choice = picker.highlighted.map { picker.options[$0] } ?? displayTitle(for: c)
                delegate?.keyboardView(self, didTrigger: .character(choice))
            }
            accentPicker?.removeFromSuperview()
            accentPicker = nil
        default:
            accentPicker?.removeFromSuperview()
            accentPicker = nil
        }
    }

    deinit { repeatTimer?.invalidate() }
}
