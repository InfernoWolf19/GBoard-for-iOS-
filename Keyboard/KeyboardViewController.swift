import UIKit

final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate, SuggestionBarDelegate, EmojiPanelDelegate {
    private let keyboardView = KeyboardView()
    private let suggestionBar = SuggestionBarView()
    private let emojiPanel = EmojiPanelView()
    private var lastGlide: (word: String, alternates: [String])?
    private var settings = KeyboardSettings()

    private lazy var userModel = UserLanguageModel(fileURL: UserLanguageModel.defaultFileURL())
    private lazy var router = IntelligenceRouter(local: LocalEngine(spell: SystemSpellSource(), user: userModel))

    private var suggestionTask: Task<Void, Never>?
    private var verifyTask: Task<Void, Never>?
    private var lastCorrection: (original: String, corrected: String)?
    private var lastShiftTap = Date.distantPast
    private var lastSpaceTap = Date.distantPast

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardView.delegate = self
        suggestionBar.delegate = self
        suggestionBar.onMessageExpired = { [weak self] in self?.refreshState() }
        emojiPanel.delegate = self
        emojiPanel.isHidden = true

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
        if router.aiUsable { AppleIntelligence.prewarm() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        keyboardView.forceFullWidth = false
        showEmoji(false)
        reloadSettings()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        suggestionTask?.cancel()
        verifyTask?.cancel()
        userModel.save()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        suggestionTask?.cancel()
        verifyTask?.cancel()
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
        router.settings = settings
        handleLearningReset()
        let theme = Theme.resolve(settings: settings, style: traitCollection.userInterfaceStyle)
        view.backgroundColor = theme.background.uiColor
        keyboardView.apply(settings: settings, theme: theme)
        emojiPanel.apply(theme: theme)
        keyboardView.feedbackAllowed = hasFullAccess
        suggestionBar.apply(theme: theme)
        suggestionBar.isHidden = !settings.showSuggestions
        keyboardView.topOverflowAllowance = settings.showSuggestions ? SuggestionBarView.height : 0
        suggestionBar.actionsVisible = settings.aiRewriteActions
        rebuildActionsMenu()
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
        lastGlide = nil
        switch action {
        case .character(let c):
            handleCharacter(c)
        case .shift:
            handleShift()
        case .delete:
            handleDelete()
        case .space:
            handleSpace()
        case .returnKey:
            finishWord(trailing: "\n")
            textDocumentProxy.insertText("\n")
        case .switchMode(let mode):
            keyboardView.setMode(mode)
        case .emoji:
            showEmoji(true)
        case .globe:
            break
        }
        refreshState()
    }

    // MARK: - SuggestionBarDelegate

    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: String) {
        let before = textDocumentProxy.documentContextBeforeInput
        if let glide = lastGlide, (before ?? "").hasSuffix(glide.word + " ") {
            for _ in 0..<(glide.word.count + 1) { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(suggestion + " ")
            lastGlide = (suggestion, glide.alternates)
            learn(suggestion, previous: TypingLogic.context(before: before.map { String($0.dropLast(glide.word.count + 1)) }).words.last)
            refreshState()
            return
        }
        let word = TypingLogic.currentWord(before: before)
        let ctx = TypingLogic.context(before: before)
        for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(suggestion + " ")
        lastCorrection = nil
        learn(suggestion, previous: ctx.words.last)
        refreshState()
    }

    // MARK: - Typing behavior

    private func handleCharacter(_ c: String) {
        let isWordChar = c.allSatisfy { $0.isLetter || $0 == "'" }
        if !isWordChar { finishWord(trailing: c) } else { lastCorrection = nil }
        let upper = keyboardView.mode == .letters && keyboardView.shiftState != .off
        textDocumentProxy.insertText(upper ? c.uppercased() : c)
        if keyboardView.shiftState == .on { keyboardView.shiftState = .off }
    }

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
            lastCorrection = nil
        } else {
            finishWord(trailing: " ")
            textDocumentProxy.insertText(" ")
        }
        lastSpaceTap = now
        scheduleVerifyIfNeeded()
    }

    /// Backspace right after an autocorrect restores what the user actually typed (and remembers it).
    private func handleDelete() {
        verifyTask?.cancel()
        if let lc = lastCorrection {
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            if before.hasSuffix(lc.corrected + " ") || before.hasSuffix(lc.corrected) {
                let trailing = before.hasSuffix(lc.corrected + " ") ? 1 : 0
                for _ in 0..<(lc.corrected.count + trailing) { textDocumentProxy.deleteBackward() }
                textDocumentProxy.insertText(lc.original)
                if settings.learnFromTyping { userModel.observe(word: lc.original, previous: nil, weight: 2) }
                lastCorrection = nil
                return
            }
        }
        lastCorrection = nil
        textDocumentProxy.deleteBackward()
    }

    // MARK: - Glide typing

    func keyboardView(_ view: KeyboardView, didFinishGlide path: [CGPoint]) {
        lastGlide = nil
        guard settings.glideTyping, keyboardView.mode == .letters else { return }
        // A glide starts a new word: finish the one in progress and separate with a space.
        if let last = textDocumentProxy.documentContextBeforeInput?.last, !last.isWhitespace, !"([{\"“‘".contains(last) {
            finishWord(trailing: " ")
            textDocumentProxy.insertText(" ")
        }
        let ctx = TypingLogic.context(before: textDocumentProxy.documentContextBeforeInput)
        let previous = ctx.words.last
        let user = userModel
        let lexicon = SpellGlideLexicon(spell: router.local.spell, user: user)
        let results = GlideDecoder.decode(
            path: path, centers: keyboardView.letterKeyCenters, keyWidth: keyboardView.keyWidthEstimate, lexicon: lexicon,
            prior: { w in user.unigramScore(w) + 1.5 * (previous.map { user.bigramScore(previous: $0, next: w) } ?? 0) })
        let state = keyboardView.shiftState
        func cased(_ w: String) -> String {
            state == .capsLock ? w.uppercased() : (state == .on ? w.prefix(1).uppercased() + w.dropFirst() : w)
        }
        guard let best = results.first else {
            suggestionBar.showMessage("Couldn't read that swipe")
            return
        }
        textDocumentProxy.insertText(cased(best.word) + " ")
        if state == .on { keyboardView.shiftState = .off }
        learn(best.word, previous: previous)
        lastGlide = (cased(best.word), results.map { cased($0.word) })
        refreshState()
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
        lastCorrection = nil
    }

    func emojiPanelDidTapDelete(_ panel: EmojiPanelView) { textDocumentProxy.deleteBackward() }

    func emojiPanelDidTapBack(_ panel: EmojiPanelView) { showEmoji(false); refreshState() }

    // MARK: - Word completion: shortcuts, autocorrect, learning

    private var pendingVerify: (word: String, preceding: String)?

    /// Called just before a space / punctuation / return is inserted.
    private func finishWord(trailing: String) {
        pendingVerify = nil
        let before = textDocumentProxy.documentContextBeforeInput
        let word = TypingLogic.currentWord(before: before)
        guard !word.isEmpty else { lastCorrection = nil; return }
        let ctx = TypingLogic.context(before: before)

        if let expansion = settings.expansion(for: word) {
            replaceCurrentWord(word, with: expansion)
            lastCorrection = (word, expansion)
            return
        }
        if let fix = router.local.correction(for: word, context: ctx, level: settings.autocorrect,
                                             personalWords: settings.personalWords) {
            replaceCurrentWord(word, with: fix)
            lastCorrection = (word, fix)
            learn(fix, previous: ctx.words.last)
            return
        }
        lastCorrection = nil
        learn(word, previous: ctx.words.last)
        if settings.autocorrect != .off, word.count >= 2 {
            pendingVerify = (word, String(before?.dropLast(word.count) ?? ""))
        }
    }

    private func replaceCurrentWord(_ word: String, with replacement: String) {
        for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(replacement)
    }

    private func learn(_ word: String, previous: String?) {
        guard settings.learnFromTyping else { return }
        userModel.observe(word: word, previous: previous)
    }

    /// Context-aware real-word correction using Apple's on-device model (their/there, your/you're...).
    /// Runs after the space has been inserted and only applies if the text hasn't changed since.
    private func scheduleVerifyIfNeeded() {
        verifyTask?.cancel()
        guard let pending = pendingVerify, router.aiUsable else { return }
        pendingVerify = nil
        let expectedSuffix = pending.word + " "
        verifyTask = Task { [weak self] in
            guard let self else { return }
            guard let fixed = await self.router.aiVerify(word: pending.word, contextText: String(pending.preceding.suffix(300))),
                  !Task.isCancelled else { return }
            let now = self.textDocumentProxy.documentContextBeforeInput ?? ""
            guard now.hasSuffix(expectedSuffix) else { return }
            for _ in 0..<expectedSuffix.count { self.textDocumentProxy.deleteBackward() }
            self.textDocumentProxy.insertText(fixed + " ")
            self.lastCorrection = (pending.word, fixed)
            self.refreshState()
        }
    }

    // MARK: - Suggestions

    private func refreshState() {
        let before = textDocumentProxy.documentContextBeforeInput
        if keyboardView.shiftState != .capsLock, settings.autoCapitalize, keyboardView.mode == .letters {
            let type = textDocumentProxy.autocapitalizationType ?? .none
            keyboardView.shiftState = TypingLogic.shouldCapitalize(before: before, type: type) ? .on : .off
        }
        let returnType = textDocumentProxy.returnKeyType ?? .default
        keyboardView.returnTitle = Self.returnTitle(for: returnType)
        keyboardView.returnProminent = Self.isProminent(returnType)
        updateSuggestions(before: before)
    }

    private func updateSuggestions(before: String?) {
        guard settings.showSuggestions else { return }
        if let glide = lastGlide {
            suggestionTask?.cancel()
            suggestionBar.update(glide.alternates)
            return
        }
        let word = TypingLogic.currentWord(before: before)
        let ctx = TypingLogic.context(before: before)
        let localList = router.local.suggestions(prefix: word, context: ctx, personalWords: settings.personalWords)
        suggestionBar.update(localList)

        suggestionTask?.cancel()
        guard router.aiUsable else { return }
        let snapshot = before ?? ""
        let contextText = String(snapshot.dropLast(word.count).suffix(400))
        suggestionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000) // debounce while the user is typing
            guard !Task.isCancelled, let self else { return }
            guard let merged = await self.router.aiSuggestions(contextText: contextText, prefix: word, local: localList),
                  !Task.isCancelled,
                  (self.textDocumentProxy.documentContextBeforeInput ?? "") == snapshot else { return }
            self.suggestionBar.update(merged)
        }
    }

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

    /// The selected text, or else the current paragraph before the cursor.
    private func rewriteTarget() -> (text: String, isSelection: Bool) {
        if let selected = textDocumentProxy.selectedText, !selected.isEmpty { return (selected, true) }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        var paragraph = before.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        if paragraph.count > 500 {
            paragraph = String(paragraph.suffix(500))
            if let space = paragraph.firstIndex(of: " ") { paragraph = String(paragraph[paragraph.index(after: space)...]) }
        }
        return (paragraph, false)
    }

    private func runRewrite(_ style: RewriteStyle) {
        let (target, isSelection) = rewriteTarget()
        guard !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            suggestionBar.showMessage("Nothing to rewrite yet")
            return
        }
        suggestionBar.showMessage("✨ Working…", duration: nil)
        Task { [weak self] in
            guard let self else { return }
            let outcome = await self.router.rewrite(target, style: style)
            switch outcome {
            case .text(let newText, _):
                self.applyRewrite(newText, replacing: target, isSelection: isSelection)
            case .unavailable:
                self.suggestionBar.showMessage("On-device AI isn't available here")
            case .failed:
                self.suggestionBar.showMessage("Couldn't rewrite that")
            }
        }
    }

    private func applyRewrite(_ newText: String, replacing target: String, isSelection: Bool) {
        if isSelection {
            guard textDocumentProxy.selectedText == target else {
                suggestionBar.showMessage("Text changed, try again"); return
            }
            textDocumentProxy.insertText(newText)
        } else {
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            guard before.hasSuffix(target) else { suggestionBar.showMessage("Text changed, try again"); return }
            for _ in 0..<target.count { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(newText)
        }
        lastCorrection = nil
        refreshState()
    }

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
