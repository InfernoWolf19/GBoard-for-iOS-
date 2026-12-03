import UIKit

protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didTrigger action: KeyAction)
    func keyboardView(_ view: KeyboardView, requestsNextKeyboardFrom button: UIView, event: UIEvent)
    func keyboardViewRequestsFullWidth(_ view: KeyboardView)
    func keyboardView(_ view: KeyboardView, didFinishGlide path: [CGPoint])
    /// Space-bar trackpad: move the cursor by `offset` characters (negative = left).
    func keyboardView(_ view: KeyboardView, didMoveCursorBy offset: Int)
    /// The space-bar trackpad turned on/off (the controller may hide the suggestion bar's content, etc).
    func keyboardView(_ view: KeyboardView, trackpadActiveDidChange active: Bool)
}

extension KeyboardViewDelegate {
    func keyboardView(_ view: KeyboardView, didMoveCursorBy offset: Int) {}
    func keyboardView(_ view: KeyboardView, trackpadActiveDidChange active: Bool) {}
    func keyboardViewRequestsFullWidth(_ view: KeyboardView) {}
    func keyboardView(_ view: KeyboardView, didFinishGlide path: [CGPoint]) {}
}

/// The key grid. Every touch is handled here (not by individual keys): it is routed to the nearest key, so
/// there are no dead zones between keys, fast multi-finger typing works, and you can slide to correct a key.
final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?

    private(set) var mode: KeyboardMode = .letters
    private(set) var settings = KeyboardSettings()
    private(set) var theme = Theme.light

    var shiftState: ShiftState = .off { didSet { if shiftState != oldValue { refreshKeys() } } }
    var returnTitle: String = "return" { didSet { if returnTitle != oldValue { refreshKeys() } } }
    /// True for Go / Search / Send / Done: the return key is drawn in the accent colour.
    var returnProminent = false { didSet { if returnProminent != oldValue { refreshKeys() } } }
    var showsGlobeKey = true { didSet { if showsGlobeKey != oldValue { rebuild() } } }
    /// Haptics and sounds are only active when the user has granted Full Access (set by the controller).
    let feedback = KeyFeedback()
    var feedbackAllowed: Bool {
        get { feedback.allowed }
        set { feedback.allowed = newValue }
    }
    /// Space above this view (the suggestion bar) that key balloons may extend into.
    var topOverflowAllowance: CGFloat = 0
    var forceFullWidth = false { didSet { if forceFullWidth != oldValue { updateWidthConstraints() } } }

    /// Centre of each letter key in this view's coordinates (used by glide typing).
    var letterKeyCenters: [String: CGPoint] {
        var centers: [String: CGPoint] = [:]
        for (key, rect) in keyFrames() {
            guard case .character(let c) = key.action, key.isLetter, rect.width > 0 else { continue }
            centers[c.lowercased()] = CGPoint(x: rect.midX, y: rect.midY)
        }
        return centers
    }

    /// Average letter-key cell width, measured from the laid-out keys.
    var keyWidthEstimate: CGFloat {
        let widths = keyFrames().filter { $0.0.isLetter && $0.1.width > 0 }.map { $0.1.width }
        return widths.isEmpty ? bounds.width / 10.8 : widths.reduce(0, +) / CGFloat(widths.count)
    }

    // Layout
    private let rowsStack = UIStackView()
    private(set) var keyViews: [KeyView] = []
    private var heightConstraint: NSLayoutConstraint!
    private var widthConstraint: NSLayoutConstraint?
    private var leadingConstraint: NSLayoutConstraint!
    private var trailingConstraint: NSLayoutConstraint!
    private var sideLeading: NSLayoutConstraint!
    private var sideTrailing: NSLayoutConstraint!
    private let sideButton = UIButton(type: .system)
    private let trailLayer = CAShapeLayer()

    // Touch tracking
    private final class Track {
        var key: KeyView?
        var path: [CGPoint]
        var isGlide = false
        var allowsGlide = false
        var firedOnPress = false
        var picker: AccentPickerView?
        var preview: KeyPreviewView?
        var longPressTimer: Timer?
        var repeatTimer: Timer?
        /// Space-bar trackpad state: set once the space bar has been held long enough.
        var trackpadOriginX: CGFloat?
        var trackpadApplied = 0
        var trackpadMoved = false
        init(path: [CGPoint]) { self.path = path }
    }
    private var tracks: [AnyHashable: Track] = [:]

    /// Hold time on the space bar before dragging moves the cursor.
    static let trackpadHoldDelay: TimeInterval = 0.35
    /// True while a finger is driving the space-bar trackpad.
    private(set) var isTrackpadActive = false {
        didSet {
            guard isTrackpadActive != oldValue else { return }
            for key in keyViews where key.action != .space { key.alpha = isTrackpadActive ? 0.35 : 1 }
            delegate?.keyboardView(self, trackpadActiveDidChange: isTrackpadActive)
        }
    }

    private var oneHandedFactor: CGFloat { (settings.oneHanded != .off && !forceFullWidth) ? 0.84 : 1 }

    // MARK: - Init

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        isMultipleTouchEnabled = true

        rowsStack.axis = .vertical
        rowsStack.distribution = .fillEqually
        rowsStack.spacing = 0
        rowsStack.isUserInteractionEnabled = false
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowsStack)

        leadingConstraint = rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor)
        trailingConstraint = rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor)
        heightConstraint = heightAnchor.constraint(equalToConstant: 216)
        NSLayoutConstraint.activate([
            rowsStack.topAnchor.constraint(equalTo: topAnchor),
            rowsStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            leadingConstraint, trailingConstraint, heightConstraint,
        ])

        sideButton.setImage(UIImage(systemName: "arrow.up.left.and.arrow.down.right"), for: .normal)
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
            sideButton.heightAnchor.constraint(equalToConstant: 44),
        ])

        trailLayer.fillColor = nil
        trailLayer.lineWidth = 6
        trailLayer.lineCap = .round
        trailLayer.lineJoin = .round
        trailLayer.zPosition = 20
        layer.addSublayer(trailLayer)

        rebuild()
        updateWidthConstraints()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { tracks.values.forEach { invalidateTimers($0) } }

    // MARK: - Configuration

    /// Total keyboard height; constant across modes so the keyboard never jumps.
    static func height(for settings: KeyboardSettings) -> CGFloat {
        (settings.showNumberRow ? 244 : 218) * CGFloat(settings.keyHeightScale)
    }

    func apply(settings newSettings: KeyboardSettings, theme newTheme: Theme) {
        let layoutChanged = newSettings.showNumberRow != settings.showNumberRow
            || newSettings.keyHeightScale != settings.keyHeightScale
        settings = newSettings
        feedback.settings = newSettings
        theme = newTheme
        backgroundColor = theme.background.uiColor
        heightConstraint.constant = Self.height(for: settings)
        if layoutChanged { rebuild() } else { refreshKeys() }
        updateWidthConstraints()
    }

    func setMode(_ newMode: KeyboardMode) {
        guard newMode != mode else { return }
        cancelAllTouches()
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
            (settings.oneHanded == .left ? leadingConstraint : trailingConstraint).isActive = true
        } else {
            leadingConstraint.isActive = true
            trailingConstraint.isActive = true
        }
        sideButton.isHidden = !narrow
        sideTrailing.isActive = narrow && settings.oneHanded == .left
        sideLeading.isActive = narrow && settings.oneHanded == .right
        sideButton.tintColor = theme.accent.uiColor
    }

    // MARK: - Building

    private func rebuild() {
        cancelAllTouches()
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        keyViews.removeAll()

        let rows = KeyboardLayout.rows(for: mode, showsGlobe: showsGlobeKey,
                                       showsNumberRow: settings.showNumberRow && mode == .letters)
        for row in rows {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.distribution = .fill
            rowStack.spacing = 0
            var views: [(UIView, CGFloat)] = []
            for item in row {
                switch item {
                case .spacer(let weight):
                    views.append((UIView(), weight))
                case .key(let action, let weight):
                    let key = KeyView(action: action)
                    key.onActivate = { [weak self] in
                        guard let self else { return }
                        self.delegate?.keyboardView(self, didTrigger: action)
                    }
                    keyViews.append(key)
                    views.append((key, weight))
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
        refreshKeys()
        setNeedsLayout()
    }

    private func displayTitle(for c: String) -> String {
        (mode == .letters && shiftState != .off) ? c.uppercased() : c
    }

    private func refreshKeys() {
        backgroundColor = theme.background.uiColor
        trailLayer.strokeColor = theme.accent.uiColor.withAlphaComponent(0.65).cgColor
        sideButton.tintColor = theme.accent.uiColor
        let scale = CGFloat(settings.fontScale)
        let radius = CGFloat(settings.keyCornerRadius)
        for key in keyViews {
            var title: String?
            var symbol: String?
            var size: CGFloat = 16 * scale
            var weight = UIFont.Weight.medium
            var variant = KeyView.Variant.special
            var accessibility = ""
            switch key.action {
            case .character(let c):
                title = displayTitle(for: c); size = 23 * scale; weight = .regular; variant = .normal
                accessibility = title ?? c
            case .shift:
                symbol = shiftState == .capsLock ? "capslock.fill" : (shiftState == .on ? "shift.fill" : "shift")
                size = 17 * scale
                variant = shiftState == .off ? .special : .normal
                accessibility = "shift"
            case .delete:
                symbol = "delete.left"; size = 18 * scale; accessibility = "delete"
            case .space:
                title = "space"; weight = .regular; variant = .normal; accessibility = "space"
            case .returnKey:
                title = returnTitle; variant = returnProminent ? .prominent : .special; accessibility = returnTitle
            case .globe:
                symbol = "globe"; size = 18 * scale; accessibility = "next keyboard"
            case .emoji:
                symbol = "face.smiling"; size = 18 * scale; accessibility = "emoji"
            case .switchMode(let target):
                switch target {
                case .letters: title = "ABC"
                case .numbers: title = "123"
                case .symbols: title = "#+="
                }
                accessibility = title ?? ""
            }
            key.configure(title: title, symbol: symbol, fontSize: size, weight: weight,
                          variant: variant, theme: theme, cornerRadius: radius)
            key.accessibilityLabel = accessibility
            key.accessibilityIdentifier = "ob-key-" + accessibility // stable handle for XCUITest (UITests/)
        }
    }

    // MARK: - Hit testing

    /// Key cell frames in this view's coordinates. Computed fresh each time: the stack lays its children out
    /// after this view's own layout pass, so anything cached during layout would be stale.
    private func keyFrames() -> [(KeyView, CGRect)] {
        keyViews.compactMap { key in
            guard let parent = key.superview else { return nil }
            return (key, parent.convert(key.frame, to: self))
        }
    }

    /// The key a touch at `point` belongs to. Cells tile the keyboard, so the gaps between visible keys belong
    /// to a neighbour; points in the blank half-key margins of the second row go to the nearest key.
    func keyView(at point: CGPoint) -> KeyView? {
        var best: (KeyView, CGFloat)?
        for (key, rect) in keyFrames() {
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            let d = hypot(dx, dy)
            if d == 0 { return key }
            if best == nil || d < best!.1 { best = (key, d) }
        }
        guard let best, best.1 <= 24 else { return nil }
        return best.0
    }

    // MARK: - Touch entry points

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { touchBegan(id: t, at: t.location(in: self), event: event) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            // Touch hardware samples faster than the screen refreshes; iOS delivers the in-between samples as
            // coalesced touches. Using them keeps the corners of a glide path that a busy frame would drop.
            let samples = event?.coalescedTouches(for: t) ?? [t]
            for sample in samples { touchMoved(id: t, to: sample.location(in: self), event: event) }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { touchEnded(id: t, at: t.location(in: self), event: event) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { touchCancelled(id: t) }
    }

    // MARK: - Touch state machine (also driven directly by tests)

    func touchBegan(id: AnyHashable, at point: CGPoint, event: UIEvent? = nil) {
        guard let key = keyView(at: point) else { return }
        let track = Track(path: [point])
        track.key = key
        track.allowsGlide = settings.glideTyping && mode == .letters && tracks.isEmpty && key.isLetter
        tracks[id] = track
        key.isPressed = true
        feedback.play(KeyFeedback.event(for: key.action))
        switch key.action {
        case .character(let c):
            showPreview(for: track, key: key, text: displayTitle(for: c))
            scheduleLongPress(track, id: id)
        case .delete:
            track.firedOnPress = true
            delegate?.keyboardView(self, didTrigger: .delete)
            startRepeat(track)
        case .globe:
            if let event { delegate?.keyboardView(self, requestsNextKeyboardFrom: key, event: event) }
        case .space:
            scheduleTrackpad(track, id: id)
        default:
            break
        }
    }

    func touchMoved(id: AnyHashable, to point: CGPoint, event: UIEvent? = nil) {
        guard let track = tracks[id] else { return }
        track.path.append(point)
        if track.isGlide { updateTrail(track.path); return }
        if let originX = track.trackpadOriginX {
            let step = CursorMath.incrementalOffset(travel: point.x - originX, applied: track.trackpadApplied)
            if step != 0 {
                track.trackpadApplied += step
                track.trackpadMoved = true
                feedback.play(.slide)
                delegate?.keyboardView(self, didMoveCursorBy: step)
            }
            return
        }
        if let picker = track.picker { picker.highlight(atX: point.x - picker.frame.minX); return }
        if track.allowsGlide, Self.pathLength(track.path) > max(28, keyWidthEstimate * 1.2) {
            beginGlide(track)
            return
        }
        if let key = track.key, case .globe = key.action, let event {
            delegate?.keyboardView(self, requestsNextKeyboardFrom: key, event: event)
        }
        guard let current = keyView(at: point), current !== track.key else { return }
        if case .delete? = track.key?.action, track.firedOnPress { return } // stay on delete while held
        // Slide to a neighbouring key: move the press (and balloon) without firing anything yet.
        track.longPressTimer?.invalidate()
        track.longPressTimer = nil
        track.key?.isPressed = false
        track.preview?.removeFromSuperview()
        track.preview = nil
        track.key = current
        current.isPressed = true
        feedback.play(.slide)
        if case .character(let c) = current.action {
            showPreview(for: track, key: current, text: displayTitle(for: c))
            scheduleLongPress(track, id: id)
        }
    }

    func touchEnded(id: AnyHashable, at point: CGPoint, event: UIEvent? = nil) {
        guard let track = tracks.removeValue(forKey: id) else { return }
        track.path.append(point)
        defer { finish(track) }
        if track.trackpadOriginX != nil {
            // Held and dragged: the cursor moved, no space. Held and released in place: a plain space.
            if !track.trackpadMoved { delegate?.keyboardView(self, didTrigger: .space) }
            return
        }
        if track.isGlide {
            delegate?.keyboardView(self, didFinishGlide: track.path)
            return
        }
        if let picker = track.picker {
            if case .character(let c)? = track.key?.action {
                let choice = picker.highlighted.map { picker.options[$0] } ?? displayTitle(for: c)
                delegate?.keyboardView(self, didTrigger: .character(choice))
            }
            return
        }
        guard let key = keyView(at: point) ?? track.key else { return }
        switch key.action {
        case .delete where track.firedOnPress: return
        case .globe:
            if let event { delegate?.keyboardView(self, requestsNextKeyboardFrom: key, event: event) }
        default:
            delegate?.keyboardView(self, didTrigger: key.action)
        }
    }

    func touchCancelled(id: AnyHashable) {
        guard let track = tracks.removeValue(forKey: id) else { return }
        finish(track)
    }

    func cancelAllTouches() {
        for track in tracks.values { finish(track) }
        tracks.removeAll()
    }

    private func finish(_ track: Track) {
        invalidateTimers(track)
        track.key?.isPressed = false
        track.preview?.removeFromSuperview()
        track.preview = nil
        track.picker?.removeFromSuperview()
        track.picker = nil
        if track.isGlide { trailLayer.path = nil }
        if track.trackpadOriginX != nil { track.trackpadOriginX = nil; isTrackpadActive = tracks.values.contains { $0.trackpadOriginX != nil } }
    }

    private func invalidateTimers(_ track: Track) {
        track.longPressTimer?.invalidate(); track.longPressTimer = nil
        track.repeatTimer?.invalidate(); track.repeatTimer = nil
    }

    // MARK: - Press effects

    private func startRepeat(_ track: Track) {
        track.repeatTimer?.invalidate()
        track.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self, weak track] _ in
            guard let self, let track else { return }
            track.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.delegate?.keyboardView(self, didTrigger: .delete)
            }
        }
    }

    private func showPreview(for track: Track, key: KeyView, text: String) {
        guard settings.keyPopups else { return }
        let preview = KeyPreviewView()
        let keyRect = key.convert(key.bodyFrame, to: self)
        preview.show(text: text, keyRect: keyRect, container: bounds, minY: -topOverflowAllowance + 2,
                     theme: theme, fontSize: 30 * CGFloat(settings.fontScale))
        addSubview(preview)
        track.preview = preview
    }

    // MARK: - Long press accents

    private func scheduleLongPress(_ track: Track, id: AnyHashable) {
        track.longPressTimer?.invalidate()
        track.longPressTimer = nil
        guard settings.longPressAccents, case .character(let c)? = track.key?.action,
              !KeyboardLayout.alternates(for: c, uppercase: false).isEmpty else { return }
        track.longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.fireLongPress(id: id)
        }
    }

    /// Shows the accent strip for a held key. Called by the timer; tests call it directly.
    func fireLongPress(id: AnyHashable) {
        guard let track = tracks[id], !track.isGlide, track.picker == nil, let key = track.key,
              case .character(let c) = key.action else { return }
        let options = KeyboardLayout.alternates(for: c, uppercase: mode == .letters && shiftState != .off)
        guard !options.isEmpty else { return }
        track.preview?.removeFromSuperview()
        track.preview = nil
        let picker = AccentPickerView(options: options, theme: theme)
        let keyRect = key.convert(key.bodyFrame, to: self)
        let x = min(max(keyRect.midX - picker.bounds.width / 2, 2), bounds.width - picker.bounds.width - 2)
        let y = max(keyRect.minY - picker.bounds.height - 6, -topOverflowAllowance + 2)
        picker.frame.origin = CGPoint(x: x, y: y)
        addSubview(picker)
        track.picker = picker
        feedback.play(.longPress)
    }

    // MARK: - Space-bar trackpad

    private func scheduleTrackpad(_ track: Track, id: AnyHashable) {
        track.longPressTimer?.invalidate()
        track.longPressTimer = nil
        guard settings.spaceTrackpad else { return }
        track.longPressTimer = Timer.scheduledTimer(withTimeInterval: Self.trackpadHoldDelay, repeats: false) { [weak self] _ in
            self?.fireTrackpadHold(id: id)
        }
    }

    /// Turns the held space bar into a trackpad. Called by the timer; tests call it directly.
    func fireTrackpadHold(id: AnyHashable) {
        guard settings.spaceTrackpad, let track = tracks[id], !track.isGlide, track.trackpadOriginX == nil,
              let key = track.key, case .space = key.action, let last = track.path.last else { return }
        // Drag distance is measured from where the finger is NOW, so a tiny drift while holding does not move the cursor.
        track.trackpadOriginX = last.x
        track.trackpadApplied = 0
        track.trackpadMoved = false
        isTrackpadActive = true
        feedback.play(.longPress)
    }

    // MARK: - Glide

    static func pathLength(_ path: [CGPoint]) -> CGFloat {
        guard path.count > 1 else { return 0 }
        var total: CGFloat = 0
        for i in 1..<path.count { total += hypot(path[i].x - path[i - 1].x, path[i].y - path[i - 1].y) }
        return total
    }

    private func beginGlide(_ track: Track) {
        track.isGlide = true
        invalidateTimers(track)
        track.key?.isPressed = false
        track.preview?.removeFromSuperview()
        track.preview = nil
        updateTrail(track.path)
    }

    private func updateTrail(_ points: [CGPoint]) {
        let path = UIBezierPath()
        if let first = points.first {
            path.move(to: first)
            for p in points.dropFirst() { path.addLine(to: p) }
        }
        trailLayer.path = path.cgPath
    }

    // MARK: - Side button

    @objc private func sideTapped() { delegate?.keyboardViewRequestsFullWidth(self) }
}
