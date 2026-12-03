import UIKit

final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate, SuggestionBarDelegate, EmojiPanelDelegate,
    ClipboardPanelDelegate, SnippetsPanelDelegate, CursorPadDelegate {
    private let keyboardView = KeyboardView()
    private let suggestionBar = SuggestionBarView()
    private let emojiPanel = EmojiPanelView()
    private let clipboardPanel = ClipboardPanelView()
    private let snippetsPanel = SnippetsPanelView()
    private let cursorPad = CursorPadView()
    private let settingsPanel = QuickSettingsPanelView()
    #if DEBUG
    /// Debug builds only: carries glide-decoder diagnostics for the simulator UI tests.
    private let debugGlideLabel: UILabel = {
        let l = UILabel(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        l.alpha = 0.02
        l.isAccessibilityElement = true
        l.accessibilityIdentifier = "ob-debug-glide"
        l.accessibilityLabel = "none"
        return l
    }()
    #endif
    private enum Panel { case keys, emoji, clipboard, snippets, cursor, settings }
    /// The emoji panel replaces the suggestion bar too (like the stock emoji keyboard) and grows by the bar's height
    /// so the keyboard never changes size when switching.
    private lazy var emojiHeight = emojiPanel.heightAnchor.constraint(equalTo: keyboardView.heightAnchor)
    private var barWanted = true
    private var currentPanel = Panel.keys
    private lazy var clipboardStore = ClipboardStore(fileURL: ClipboardStore.defaultFileURL())
    private static let lastClipboardChangeKey = "openboard.clipboard.lastSeenChangeCount"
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
        for panel in [clipboardPanel, snippetsPanel, cursorPad, settingsPanel] as [UIView] { panel.isHidden = true }
        clipboardPanel.delegate = self
        snippetsPanel.delegate = self
        cursorPad.delegate = self
        settingsPanel.delegate = self
        #if DEBUG
        view.addSubview(debugGlideLabel)
        #endif
        typing.onAsyncEdit = { [weak self] in self?.refreshState() }

        let stack = UIStackView(arrangedSubviews: [suggestionBar, keyboardView, emojiPanel, clipboardPanel, snippetsPanel, cursorPad, settingsPanel])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            suggestionBar.heightAnchor.constraint(equalToConstant: SuggestionBarView.height),
            emojiHeight,
            clipboardPanel.heightAnchor.constraint(equalTo: keyboardView.heightAnchor),
            snippetsPanel.heightAnchor.constraint(equalTo: keyboardView.heightAnchor),
            cursorPad.heightAnchor.constraint(equalTo: keyboardView.heightAnchor),
            settingsPanel.heightAnchor.constraint(equalTo: keyboardView.heightAnchor),
        ])
        reloadSettings()
        refreshState()
        router.prewarmAI()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        keyboardView.forceFullWidth = false
        showPanel(.keys)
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
        settings = SettingsStore.loadForKeyboard()
        typing.settings = settings
        handleLearningReset()
        let theme = Theme.resolve(settings: settings, style: traitCollection.userInterfaceStyle)
        view.backgroundColor = theme.background.uiColor
        keyboardView.apply(settings: settings, theme: theme)
        keyboardView.feedbackAllowed = hasFullAccess
        emojiPanel.apply(theme: theme)
        clipboardPanel.apply(theme: theme)
        snippetsPanel.apply(theme: theme)
        cursorPad.apply(theme: theme)
        settingsPanel.configure(settings: settings, theme: theme, hasFullAccess: hasFullAccess)
        suggestionBar.apply(theme: theme)
        var toolbarItems = ToolbarLayout.visibleItems(settings.toolbarItems)
        if !settings.aiRewriteActions { toolbarItems.removeAll { $0 == .ai } }
        suggestionBar.toolbar.setItems(toolbarItems)
        suggestionBar.toolbarAvailable = !toolbarItems.isEmpty
        suggestionBar.slotsHidden = !settings.showSuggestions
        // The bar stays when suggestions are off but a toolbar exists, so the toolbar is still reachable.
        let barVisible = settings.showSuggestions || !toolbarItems.isEmpty
        barWanted = barVisible
        applyBarVisibility()
        keyboardView.topOverflowAllowance = barVisible ? SuggestionBarView.height : 0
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
            showPanel(.emoji)
        default:
            suggestionBar.setToolbarOpen(false) // typing brings the suggestions back
            typing.handle(action)
        }
        refreshState()
    }

    func keyboardView(_ view: KeyboardView, didFinishGlide path: [CGPoint]) {
        let ok = typing.glide(path: path, centers: keyboardView.letterKeyCenters, keyWidth: keyboardView.keyWidthEstimate)
        #if DEBUG
        debugGlideLabel.accessibilityLabel = typing.lastGlideDebug
        #endif
        if !ok { suggestionBar.showMessage("Couldn't read that swipe") }
        refreshState()
    }

    func keyboardView(_ view: KeyboardView, didMoveCursorBy offset: Int) {
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }

    func keyboardView(_ view: KeyboardView, trackpadActiveDidChange active: Bool) {
        if !active { refreshState() } // suggestions follow the new cursor position once the drag is over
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

    // MARK: - Panels

    private func applyBarVisibility() {
        let hideForEmoji = currentPanel == .emoji
        suggestionBar.isHidden = !barWanted || hideForEmoji
        emojiHeight.constant = (barWanted && hideForEmoji) ? SuggestionBarView.height : 0
    }

    private func showPanel(_ panel: Panel) {
        keyboardView.cancelAllTouches()
        currentPanel = panel
        applyBarVisibility()
        keyboardView.isHidden = panel != .keys
        emojiPanel.isHidden = panel != .emoji
        clipboardPanel.isHidden = panel != .clipboard
        snippetsPanel.isHidden = panel != .snippets
        cursorPad.isHidden = panel != .cursor
        settingsPanel.isHidden = panel != .settings
        switch panel {
        case .emoji:
            emojiPanel.prepareForDisplay(recents: EmojiRecents.load())
        case .clipboard:
            prepareClipboardStore()
            clipboardPanel.store = clipboardStore
            clipboardPanel.prepareForDisplay(hasFullAccess: hasFullAccess, hasNewClipboardText: clipboardHasNewText())
        case .snippets:
            snippetsPanel.setContent(shortcuts: settings.shortcuts, pinnedPhrases: settings.pinnedPhrases)
        case .settings:
            settingsPanel.configure(settings: settings, theme: Theme.resolve(settings: settings, style: traitCollection.userInterfaceStyle), hasFullAccess: hasFullAccess)
        case .keys, .cursor:
            break
        }
    }

    func emojiPanel(_ panel: EmojiPanelView, didSelect emoji: String) {
        textDocumentProxy.insertText(emoji)
        EmojiRecents.save(EmojiRecents.adding(emoji, to: EmojiRecents.load()))
    }

    func emojiPanelDidTapDelete(_ panel: EmojiPanelView) { textDocumentProxy.deleteBackward() }

    func emojiPanelDidTapBack(_ panel: EmojiPanelView) { showPanel(.keys); refreshState() }

    // MARK: - Toolbar

    func suggestionBar(_ bar: SuggestionBarView, didTap toolbarItem: ToolbarItemID) {
        switch toolbarItem {
        case .clipboard: showPanel(.clipboard)
        case .snippets: showPanel(.snippets)
        case .emoji: showPanel(.emoji)
        case .cursor: showPanel(.cursor)
        case .paste: pasteFromClipboard()
        case .copy: copySelection()
        case .settings: showPanel(.settings)
        case .ai: break // opens its menu
        }
    }

    private func toast(_ text: String) {
        suggestionBar.setToolbarOpen(false)
        suggestionBar.showMessage(text)
    }

    /// Toolbar "paste". Reading the clipboard from code can show iOS's "Allow Paste" prompt (the system Paste
    /// button in the clipboard panel never does); this needs Full Access.
    private func pasteFromClipboard() {
        guard hasFullAccess else { toast("Paste needs Full Access"); return }
        let pasteboard = UIPasteboard.general
        guard pasteboard.hasStrings else { toast("The clipboard has no text"); return }
        guard let text = pasteboard.string, !text.isEmpty else { toast("Couldn't read the clipboard"); return }
        textDocumentProxy.insertText(text)
        prepareClipboardStore()
        let concealed = ClipboardCapture.isConcealed(typeIdentifiers: pasteboard.types)
        clipboardStore.add(text, concealed: concealed)
        noteClipboardSeen()
        refreshState()
    }

    /// Toolbar "copy": copies the SELECTED text (a keyboard cannot create a selection, only see one).
    private func copySelection() {
        guard hasFullAccess else { toast("Copy needs Full Access"); return }
        guard let text = textDocumentProxy.selectedText, !text.isEmpty else { toast("Select some text first"); return }
        UIPasteboard.general.string = text
        prepareClipboardStore()
        clipboardStore.add(text)
        noteClipboardSeen()
        toast("Copied")
    }

    // MARK: - Clipboard

    private func prepareClipboardStore() {
        let key = "openboard.lastClipboardClearToken"
        if UserDefaults.standard.integer(forKey: key) != settings.clipboardClearToken {
            clipboardStore.removeAll()
            UserDefaults.standard.set(settings.clipboardClearToken, forKey: key)
        }
        clipboardStore.configure(maxItems: settings.clipboardMaxItems, expiry: settings.clipboardExpiry)
    }

    private func clipboardHasNewText() -> Bool {
        guard hasFullAccess else { return false }
        let seen = UserDefaults.standard.object(forKey: Self.lastClipboardChangeKey) as? Int ?? -1
        return ClipboardCapture.hasNewText(in: .general, lastSeenChangeCount: seen)
    }

    private func noteClipboardSeen() {
        guard hasFullAccess else { return }
        UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: Self.lastClipboardChangeKey)
    }

    func clipboardPanel(_ panel: ClipboardPanelView, didSelect text: String) {
        textDocumentProxy.insertText(text)
        refreshState()
    }

    func clipboardPanel(_ panel: ClipboardPanelView, didPaste text: String, concealed: Bool) {
        textDocumentProxy.insertText(text)
        let result = clipboardStore.add(text, concealed: concealed)
        noteClipboardSeen()
        panel.reload()
        if result == .sensitive { panel.showStatus("Pasted (not saved: looks like a password or code)") }
        refreshState()
    }

    func clipboardPanelDidRequestSave(_ panel: ClipboardPanelView) {
        guard hasFullAccess else { return }
        let outcome = ClipboardCapture.save(from: .general, into: clipboardStore)
        noteClipboardSeen()
        panel.reload()
        panel.showStatus(ClipboardCapture.message(for: outcome))
    }

    func clipboardPanelDidTapBack(_ panel: ClipboardPanelView) { showPanel(.keys); refreshState() }

    // MARK: - Snippets

    func snippetsPanel(_ panel: SnippetsPanelView, didSelect text: String) {
        textDocumentProxy.insertText(text)
        refreshState()
    }

    func snippetsPanelDidTapBack(_ panel: SnippetsPanelView) { showPanel(.keys); refreshState() }

    // MARK: - Cursor pad

    func cursorPad(_ pad: CursorPadView, didRequest move: CursorMove) {
        let proxy = textDocumentProxy
        let offset = CursorMath.offset(for: move, before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput)
        if offset != 0 { proxy.adjustTextPosition(byCharacterOffset: offset) }
    }

    func cursorPadDidTapDelete(_ pad: CursorPadView) { textDocumentProxy.deleteBackward() }

    func cursorPadDidTapBack(_ pad: CursorPadView) { showPanel(.keys); refreshState() }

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

// MARK: - In-keyboard settings

extension KeyboardViewController: QuickSettingsPanelDelegate {
    func quickSettings(_ panel: QuickSettingsPanelView, didChange newSettings: KeyboardSettings) {
        // Saved in the keyboard's own container (always works); mirrored to the app's copy when the App Group exists
        // and Full Access allows the keyboard to write it.
        let shared = (hasFullAccess && SettingsStore.isSharedContainerAvailable) ? SettingsStore.sharedDefaults : nil
        SettingsStore.saveFromKeyboard(newSettings, shared: shared)
        reloadSettings()
        keyboardView.feedback.prepare()
    }

    func quickSettingsDidTapBack(_ panel: QuickSettingsPanelView) {
        showPanel(.keys)
        refreshState()
    }
}

