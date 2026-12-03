import UIKit

final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate, SuggestionBarDelegate, EmojiPanelDelegate {
    private let keyboardView = KeyboardView()
    private let suggestionBar = SuggestionBarView()
    private let emojiPanel = EmojiPanelView()
    private var settings = KeyboardSettings()

    private lazy var userModel = UserLanguageModel(fileURL: UserLanguageModel.defaultFileURL())
    private lazy var router = IntelligenceRouter(local: LocalEngine(spell: SystemSpellSource(), user: userModel))
    private lazy var typing = TypingCoordinator(proxy: SystemTextProxy(controller: self), router: router)

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardView.delegate = self
        suggestionBar.delegate = self
        suggestionBar.onMessageExpired = { [weak self] in self?.refreshState() }
        emojiPanel.delegate = self
        emojiPanel.isHidden = true
        typing.onAsyncEdit = { [weak self] in self?.refreshState() }

        let stack = UIStackView(arrangedSubviews: [suggestionBar, keyboardView, emojiPanel])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            suggestionBar.heightAnchor.constraint(equalToConstant: SuggestionBarView.height),
            emojiPanel.heightAnchor.constraint(equalTo: keyboardView.heightAnchor),
        ])
        reloadSettings()
        refreshState()
        router.prewarmAI()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        keyboardView.forceFullWidth = false
        showEmoji(false)
        reloadSettings()
        keyboardView.feedback.prepare()
        showFullAccessHintIfNeeded()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        router.cancelAI()
        typing.cancelAsyncWork()
        userModel.save()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        router.cancelAI()
        typing.cancelAsyncWork()
        userModel.save()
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
        typing.settings = settings
        handleLearningReset()
        let theme = Theme.resolve(settings: settings, style: traitCollection.userInterfaceStyle)
        view.backgroundColor = theme.background.uiColor
        keyboardView.apply(settings: settings, theme: theme)
        keyboardView.feedbackAllowed = hasFullAccess
        emojiPanel.apply(theme: theme)
        suggestionBar.apply(theme: theme)
        suggestionBar.isHidden = !settings.showSuggestions
        keyboardView.topOverflowAllowance = settings.showSuggestions ? SuggestionBarView.height : 0
        suggestionBar.actionsVisible = settings.aiRewriteActions
        rebuildActionsMenu()
    }

    /// Haptics and key sounds silently do nothing without Full Access, so tell the user once.
    private func showFullAccessHintIfNeeded() {
        let key = "openboard.fullAccessHintShown"
        guard !hasFullAccess, settings.haptics || settings.soundClicks,
              !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        suggestionBar.showMessage("Turn on Full Access for haptics & sounds", duration: 4)
    }

    private func handleLearningReset() {
        let key = "openboard.lastLearningResetToken"
        if UserDefaults.standard.integer(forKey: key) != settings.learningResetToken {
            userModel.reset()
            UserDefaults.standard.set(settings.learningResetToken, forKey: key)
        }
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
        case .switchMode(let mode):
            keyboardView.setMode(mode)
            typing.mode = mode
        case .emoji:
            showEmoji(true)
        default:
            typing.handle(action)
        }
        refreshState()
    }

    func keyboardView(_ view: KeyboardView, didFinishGlide path: [CGPoint]) {
        let ok = typing.glide(path: path, centers: keyboardView.letterKeyCenters, keyWidth: keyboardView.keyWidthEstimate)
        if !ok { suggestionBar.showMessage("Couldn't read that swipe") }
        refreshState()
    }

    // MARK: - SuggestionBarDelegate

    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: String) {
        typing.acceptSuggestion(suggestion)
        refreshState()
    }

    // MARK: - State + suggestions

    private func refreshState() {
        typing.refreshAutoShift(type: textDocumentProxy.autocapitalizationType ?? .none)
        keyboardView.shiftState = typing.shiftState
        let returnType = textDocumentProxy.returnKeyType ?? .default
        keyboardView.returnTitle = Self.returnTitle(for: returnType)
        keyboardView.returnProminent = Self.isProminent(returnType)
        typing.fieldHint = AIFieldHint(keyboardType: textDocumentProxy.keyboardType, contentType: textDocumentProxy.textContentType)
        updateSuggestions()
    }

    private func updateSuggestions() {
        guard settings.showSuggestions else { return }
        let local = typing.suggestions()
        suggestionBar.update(local)

        // The Apple model only ever upgrades what is already on screen, at word boundaries / idle pauses.
        guard router.aiUsable, typing.lastGlide == nil else { router.cancelAI(); return }
        let before = textDocumentProxy.documentContextBeforeInput
        let word = TypingLogic.currentWord(before: before)
        guard let trigger = AITrigger.policy(before: before, prefix: word) else { router.cancelAI(); return }
        let snapshot = before ?? ""
        _ = router.requestSuggestions(
            contextText: String(snapshot.dropLast(word.count)), prefix: word, local: local,
            hint: typing.fieldHint, trigger: trigger,
            stillValid: { [weak self] in (self?.textDocumentProxy.documentContextBeforeInput ?? "") == snapshot },
            deliver: { [weak self] merged in self?.suggestionBar.update(merged) })
    }

    // MARK: - Emoji

    private func showEmoji(_ show: Bool) {
        keyboardView.isHidden = show
        emojiPanel.isHidden = !show
        if show { emojiPanel.prepareForDisplay(recents: EmojiRecents.load()) }
    }

    func emojiPanel(_ panel: EmojiPanelView, didSelect emoji: String) {
        textDocumentProxy.insertText(emoji)
        EmojiRecents.save(EmojiRecents.adding(emoji, to: EmojiRecents.load()))
    }

    func emojiPanelDidTapDelete(_ panel: EmojiPanelView) { textDocumentProxy.deleteBackward() }

    func emojiPanelDidTapBack(_ panel: EmojiPanelView) { showEmoji(false); refreshState() }

    // MARK: - ✨ Rewrite actions

    private func rebuildActionsMenu() {
        let aiReady = router.aiUsable
        var items: [(title: String, handler: () -> Void)] = []
        for style in RewriteStyle.allCases {
            if style != .fix && !aiReady { continue }
            let title = (style == .fix && !aiReady) ? "Fix spelling (offline)" : style.title
            items.append((title, { [weak self] in self?.runRewrite(style) }))
        }
        suggestionBar.setMenu(items)
    }

    private func runRewrite(_ style: RewriteStyle) {
        suggestionBar.showMessage("✨ Working…", duration: nil)
        Task { [weak self] in
            guard let self else { return }
            switch await self.typing.rewrite(style: style) {
            case .applied: self.refreshState()
            case .nothingToRewrite: self.suggestionBar.showMessage("Nothing to rewrite yet")
            case .unavailable: self.suggestionBar.showMessage("On-device AI isn't available here")
            case .failed: self.suggestionBar.showMessage("Couldn't rewrite that")
            case .textChanged: self.suggestionBar.showMessage("Text changed, try again")
            }
        }
    }

    // MARK: - Return key

    private static func isProminent(_ type: UIReturnKeyType) -> Bool {
        switch type {
        case .go, .search, .google, .yahoo, .send, .done, .join, .route: return true
        default: return false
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
