import UIKit

final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate, SuggestionBarDelegate {
    private let keyboardView = KeyboardView()
    private let suggestionBar = SuggestionBarView()
    private let engine = SuggestionEngine()
    private var settings = KeyboardSettings()

    private var lastShiftTap = Date.distantPast
    private var lastSpaceTap = Date.distantPast

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardView.delegate = self
        suggestionBar.delegate = self
        suggestionBar.onActionsTapped = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let result = await AppleModelProbe.run(process: "keyboard")
                self.textDocumentProxy.insertText(result)
            }
        }

        let stack = UIStackView(arrangedSubviews: [suggestionBar, keyboardView])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            suggestionBar.heightAnchor.constraint(equalToConstant: 40),
        ])
        reloadSettings()
        refreshState()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        keyboardView.forceFullWidth = false
        reloadSettings()
    }

    override func viewWillLayoutSubviews() {
        keyboardView.showsGlobeKey = needsInputModeSwitchKey
        super.viewWillLayoutSubviews()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        reloadSettings()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        refreshState()
    }

    private func reloadSettings() {
        settings = SettingsStore.load()
        let theme = Theme.resolve(settings: settings, style: traitCollection.userInterfaceStyle)
        view.backgroundColor = theme.background.uiColor
        keyboardView.apply(settings: settings, theme: theme)
        keyboardView.feedbackAllowed = hasFullAccess
        suggestionBar.apply(theme: theme)
        suggestionBar.isHidden = !settings.showSuggestions
        suggestionBar.actionsVisible = settings.aiRewriteActions
    }

    // MARK: - KeyboardViewDelegate

    func keyboardView(_ view: KeyboardView, requestsNextKeyboardFrom button: UIView, event: UIEvent) {
        handleInputModeList(from: button, with: event)
    }

    func keyboardViewRequestsFullWidth(_ view: KeyboardView) {
        keyboardView.forceFullWidth = true
    }

    func keyboardView(_ view: KeyboardView, didTrigger action: KeyAction) {
        switch action {
        case .character(let c):
            let text = (keyboardView.mode == .letters && keyboardView.shiftState != .off) ? c.uppercased() : c
            textDocumentProxy.insertText(text)
            if keyboardView.shiftState == .on { keyboardView.shiftState = .off }
        case .shift:
            handleShift()
        case .delete:
            textDocumentProxy.deleteBackward()
        case .space:
            handleSpace()
        case .returnKey:
            autocorrectCurrentWord()
            textDocumentProxy.insertText("\n")
        case .switchMode(let mode):
            keyboardView.setMode(mode)
        case .globe:
            break
        }
        refreshState()
    }

    // MARK: - SuggestionBarDelegate

    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: String) {
        let word = TypingLogic.currentWord(before: textDocumentProxy.documentContextBeforeInput)
        for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(suggestion + " ")
        refreshState()
    }

    // MARK: - Behavior

    private func handleShift() {
        let now = Date()
        defer { lastShiftTap = now }
        switch keyboardView.shiftState {
        case .off:
            keyboardView.shiftState = .on
        case .on:
            keyboardView.shiftState = now.timeIntervalSince(lastShiftTap) < 0.3 ? .capsLock : .off
        case .capsLock:
            keyboardView.shiftState = .off
        }
    }

    private func handleSpace() {
        let now = Date()
        let before = textDocumentProxy.documentContextBeforeInput
        if settings.doubleSpacePeriod, now.timeIntervalSince(lastSpaceTap) < 1.0,
           TypingLogic.allowsDoubleSpacePeriod(before: before) {
            textDocumentProxy.deleteBackward()
            textDocumentProxy.insertText(". ")
        } else {
            autocorrectCurrentWord()
            textDocumentProxy.insertText(" ")
        }
        lastSpaceTap = now
    }

    private func autocorrectCurrentWord() {
        let word = TypingLogic.currentWord(before: textDocumentProxy.documentContextBeforeInput)
        guard !word.isEmpty else { return }
        let replacement: String?
        if let expansion = settings.expansion(for: word) {
            replacement = expansion
        } else if settings.autocorrect != .off, !settings.personalWords.contains(where: { $0.lowercased() == word.lowercased() }) {
            replacement = engine.correction(for: word)
        } else {
            replacement = nil
        }
        guard let fix = replacement else { return }
        for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(fix)
    }

    private func refreshState() {
        let before = textDocumentProxy.documentContextBeforeInput
        if keyboardView.shiftState != .capsLock, settings.autoCapitalize, keyboardView.mode == .letters {
            let type = textDocumentProxy.autocapitalizationType ?? .none
            keyboardView.shiftState = TypingLogic.shouldCapitalize(before: before, type: type) ? .on : .off
        }
        keyboardView.returnTitle = Self.returnTitle(for: textDocumentProxy.returnKeyType ?? .default)
        if settings.showSuggestions {
            suggestionBar.update(engine.suggestions(for: TypingLogic.currentWord(before: before)))
        }
    }

    private static func returnTitle(for type: UIReturnKeyType) -> String {
        switch type {
        case .go: return "go"
        case .search, .google, .yahoo: return "search"
        case .send: return "send"
        case .done: return "done"
        case .next: return "next"
        case .join: return "join"
        case .route: return "route"
        case .continue: return "continue"
        default: return "return"
        }
    }
}
