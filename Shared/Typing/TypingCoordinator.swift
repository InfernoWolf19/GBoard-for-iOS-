import UIKit

/// The slice of UITextDocumentProxy the typing logic needs (so it can be tested with a fake text field).
protocol TextProxy: AnyObject {
    var documentContextBeforeInput: String? { get }
    var selectedText: String? { get }
    func insertText(_ text: String)
    func deleteBackward()
}

/// Wraps the real proxy of a keyboard view controller.
final class SystemTextProxy: TextProxy {
    private unowned let controller: UIInputViewController
    init(controller: UIInputViewController) { self.controller = controller }
    var documentContextBeforeInput: String? { controller.textDocumentProxy.documentContextBeforeInput }
    var selectedText: String? { controller.textDocumentProxy.selectedText }
    func insertText(_ text: String) { controller.textDocumentProxy.insertText(text) }
    func deleteBackward() { controller.textDocumentProxy.deleteBackward() }
}

enum RewriteResult: Equatable {
    case applied(usedAI: Bool)
    case nothingToRewrite
    case unavailable
    case failed
    case textChanged
}

/// All typing behaviour: shift state, autocorrect, shortcuts, learning, undo, glide insertion, AI real-word
/// correction and rewrites. UI-free so it can be driven by tests with a fake text field.
@MainActor
final class TypingCoordinator {
    let proxy: TextProxy
    let router: IntelligenceRouter
    var settings: KeyboardSettings { didSet { router.settings = settings } }

    private(set) var shiftState: ShiftState = .off
    private var shiftIsAuto = false
    var mode: KeyboardMode = .letters
    private(set) var lastCorrection: (original: String, corrected: String)?
    private(set) var lastGlide: (word: String, alternates: [String])?
    /// Diagnostics for the last glide (debug builds expose it to UI tests).
    private(set) var lastGlideDebug = ""

    /// Called after an asynchronous edit (AI correction) changed the text.
    var onAsyncEdit: (() -> Void)?

    // Dependencies that tests replace.
    lazy var aiAvailable: () -> Bool = { [unowned self] in self.router.aiUsable }
    lazy var aiVerifier: (String, String) async -> String? = { [unowned self] word, context in
        await self.router.aiVerify(word: word, contextText: context)
    }
    lazy var aiRewriter: (String, RewriteStyle) async -> IntelligenceRouter.RewriteOutcome = { [unowned self] text, style in
        await self.router.rewrite(text, style: style)
    }

    /// Sentence-level AI fix: (sentence, preceding text, hint, stillValid, deliver). Default uses the router's scheduler.
    lazy var aiSmartFix: (String, String, AIFieldHint, @escaping @MainActor () -> Bool, @escaping @MainActor (SmartFixPlan) -> Void) -> Void = {
        [unowned self] sentence, context, hint, stillValid, deliver in
        _ = self.router.requestSmartFix(sentence: sentence, contextText: context, hint: hint, stillValid: stillValid, deliver: deliver)
    }
    /// Set by the controller from the text field's keyboard/content type.
    var fieldHint: AIFieldHint = .general

    private var lastShiftTap = Date.distantPast
    private var lastSpaceTap = Date.distantPast
    /// Own record of the keystrokes, because the proxy's `documentContextBeforeInput` can lag behind our own
    /// insertions inside a keyboard extension (fast double-space would then be missed).
    private var lastTypedWordChar = false
    private var spaceAfterWord = false
    private var pendingVerify: (word: String, preceding: String)?
    private var verifyTask: Task<Void, Never>?

    var user: UserLanguageModel { router.local.user }

    init(proxy: TextProxy, router: IntelligenceRouter, settings: KeyboardSettings = KeyboardSettings()) {
        self.proxy = proxy
        self.router = router
        self.settings = settings
        router.settings = settings
    }

    // MARK: - Key handling

    func handle(_ action: KeyAction, now: Date = Date()) {
        if case .shift = action {} else { lastGlide = nil }
        let pendingSpaceAfterWord = spaceAfterWord
        spaceAfterWord = false
        defer { if case .character = action {} else { lastTypedWordChar = false } }
        switch action {
        case .character(let c): typeCharacter(c)
        case .shift: tapShift(now: now)
        case .delete: backspace()
        case .space: space(now: now, afterWord: pendingSpaceAfterWord)
        case .returnKey:
            finishWord(trailing: "\n")
            proxy.insertText("\n")
        case .switchMode, .globe, .emoji: break
        }
    }

    private func typeCharacter(_ c: String) {
        let isWordChar = c.allSatisfy { $0.isLetter || $0 == "'" }
        if isWordChar { lastCorrection = nil } else { finishWord(trailing: c) }
        let upper = mode == .letters && shiftState != .off
        proxy.insertText(upper ? c.uppercased() : c)
        lastTypedWordChar = c.last.map { $0.isLetter || $0.isNumber } ?? false
        if shiftState == .on { shiftState = .off; shiftIsAuto = false }
        if c.count == 1, ".!?".contains(c) { scheduleSmartFix() }
    }

    private func tapShift(now: Date) {
        defer { lastShiftTap = now }
        shiftIsAuto = false
        switch shiftState {
        case .off: shiftState = .on
        case .on: shiftState = now.timeIntervalSince(lastShiftTap) < 0.3 ? .capsLock : .off
        case .capsLock: shiftState = .off
        }
    }

    private func space(now: Date, afterWord: Bool) {
        let before = proxy.documentContextBeforeInput
        let quick = now.timeIntervalSince(lastSpaceTap) < 1.0
        if settings.doubleSpacePeriod, quick, afterWord || TypingLogic.allowsDoubleSpacePeriod(before: before) {
            proxy.deleteBackward()
            proxy.insertText(". ")
            lastCorrection = nil
            pendingVerify = nil
        } else {
            let wordBefore = lastTypedWordChar
            finishWord(trailing: " ")
            proxy.insertText(" ")
            scheduleVerifyIfNeeded()
            spaceAfterWord = wordBefore
        }
        lastSpaceTap = now
    }

    /// Backspace right after an autocorrect restores what the user actually typed (and remembers it).
    private func backspace() {
        verifyTask?.cancel()
        if let lc = lastCorrection {
            let before = proxy.documentContextBeforeInput ?? ""
            let withSpace = before.hasSuffix(lc.corrected + " ")
            if withSpace || before.hasSuffix(lc.corrected) {
                for _ in 0..<(lc.corrected.count + (withSpace ? 1 : 0)) { proxy.deleteBackward() }
                proxy.insertText(lc.original)
                if settings.learnFromTyping { user.observe(word: lc.original, previous: nil, weight: 2) }
                lastCorrection = nil
                return
            }
        }
        lastCorrection = nil
        proxy.deleteBackward()
    }

    // MARK: - Shift / auto-capitalisation

    /// Applies the field's capitalisation rules. Only ever changes shift that *it* set; a manual tap is respected.
    func refreshAutoShift(type: UITextAutocapitalizationType) {
        guard shiftState != .capsLock else { return }
        guard settings.autoCapitalize, mode == .letters else {
            if shiftIsAuto { shiftState = .off; shiftIsAuto = false }
            return
        }
        let want = TypingLogic.shouldCapitalize(before: proxy.documentContextBeforeInput, type: type)
        if want, shiftState == .off {
            shiftState = .on; shiftIsAuto = true
        } else if !want, shiftState == .on, shiftIsAuto {
            shiftState = .off; shiftIsAuto = false
        }
    }

    // MARK: - Word completion: shortcuts, autocorrect, learning

    /// Called just before a space / punctuation / return is inserted.
    private func finishWord(trailing: String) {
        pendingVerify = nil
        let before = proxy.documentContextBeforeInput
        let word = TypingLogic.currentWord(before: before)
        guard !word.isEmpty else { lastCorrection = nil; return }
        let ctx = TypingLogic.context(before: before)

        if let expansion = settings.expansion(for: word) {
            replace(word, with: expansion)
            lastCorrection = (word, expansion)
            return
        }
        if let fix = router.local.correction(for: word, context: ctx, level: settings.autocorrect,
                                             personalWords: settings.personalWords) {
            replace(word, with: fix)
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

    private func replace(_ word: String, with replacement: String) {
        for _ in 0..<word.count { proxy.deleteBackward() }
        proxy.insertText(replacement)
    }

    private func learn(_ word: String, previous: String?) {
        guard settings.learnFromTyping else { return }
        user.observe(word: word, previous: previous)
    }

    /// Context-aware real-word correction with the Apple model (their/there, your/you're ...). Runs after the
    /// space is inserted and only applies if the text is unchanged since.
    private func scheduleVerifyIfNeeded() {
        verifyTask?.cancel()
        guard let pending = pendingVerify, aiAvailable() else { return }
        pendingVerify = nil
        let expectedSuffix = pending.word + " "
        verifyTask = Task { [weak self] in
            guard let self else { return }
            guard let fixed = await self.aiVerifier(pending.word, String(pending.preceding.suffix(300))),
                  !Task.isCancelled else { return }
            guard (self.proxy.documentContextBeforeInput ?? "").hasSuffix(expectedSuffix) else { return }
            for _ in 0..<expectedSuffix.count { self.proxy.deleteBackward() }
            self.proxy.insertText(fixed + " ")
            self.lastCorrection = (pending.word, fixed)
            self.onAsyncEdit?()
        }
    }

    // MARK: - Sentence-level smart fix

    /// The sentence that ends the text before the cursor (with its final punctuation), and the text before it.
    static func lastSentence(in text: String) -> (sentence: String, preceding: String)? {
        var body = Substring(text)
        while let l = body.last, l == " " { body = body.dropLast() }
        guard let end = body.last, ".!?".contains(end) else { return nil }
        let inner = body.dropLast()
        var start = inner.startIndex
        if let boundary = inner.lastIndex(where: { ".!?\n".contains($0) }) { start = inner.index(after: boundary) }
        var sentence = String(body[start...])
        let leading = sentence.prefix { $0 == " " }.count
        sentence = String(sentence.dropFirst(leading))
        guard sentence.count >= 8, sentence.count <= 300 else { return nil }
        return (sentence, String(body[body.startIndex..<start]))
    }

    private func scheduleSmartFix() {
        guard settings.autocorrect != .off, aiAvailable(),
              let (sentence, preceding) = Self.lastSentence(in: proxy.documentContextBeforeInput ?? "") else { return }
        aiSmartFix(sentence, String(preceding.suffix(300)), fieldHint,
                   { [weak self] in self?.sentenceStillAtEnd(sentence) != nil },
                   { [weak self] plan in self?.applySmartFix(plan, to: sentence) })
    }

    /// Returns the whitespace after `sentence` if it is still the last thing in the field.
    private func sentenceStillAtEnd(_ sentence: String) -> String? {
        let now = proxy.documentContextBeforeInput ?? ""
        guard let r = now.range(of: sentence, options: .backwards) else { return nil }
        let tail = now[r.upperBound...]
        guard tail.count <= 2, tail.allSatisfy({ $0 == " " }) else { return nil }
        return String(tail)
    }

    private func applySmartFix(_ plan: SmartFixPlan, to sentence: String) {
        guard !plan.safeEdits.isEmpty, let tail = sentenceStillAtEnd(sentence) else { return }
        let (fixed, _) = SmartFix.apply(plan.safeEdits, to: sentence)
        guard fixed != sentence else { return }
        for _ in 0..<(sentence.count + tail.count) { proxy.deleteBackward() }
        proxy.insertText(fixed + tail)
        lastCorrection = (sentence, fixed)
        onAsyncEdit?()
    }

    /// Waits for an in-flight AI correction (used by tests).
    func waitForPendingAI() async { await verifyTask?.value }

    func cancelAsyncWork() { verifyTask?.cancel() }

    // MARK: - Suggestions

    /// Instant suggestions from the local engine (or the alternates of the last glide).
    func suggestions() -> [String] {
        if let g = lastGlide { return g.alternates }
        let before = proxy.documentContextBeforeInput
        return router.local.suggestions(prefix: TypingLogic.currentWord(before: before),
                                        context: TypingLogic.context(before: before),
                                        personalWords: settings.personalWords)
    }

    func acceptSuggestion(_ suggestion: String) {
        let before = proxy.documentContextBeforeInput ?? ""
        if let g = lastGlide, before.hasSuffix(g.word + " ") {
            for _ in 0..<(g.word.count + 1) { proxy.deleteBackward() }
            proxy.insertText(suggestion + " ")
            lastGlide = (suggestion, g.alternates)
            learn(suggestion, previous: TypingLogic.context(before: String(before.dropLast(g.word.count + 1))).words.last)
            return
        }
        let word = TypingLogic.currentWord(before: before)
        let ctx = TypingLogic.context(before: before)
        for _ in 0..<word.count { proxy.deleteBackward() }
        proxy.insertText(suggestion + " ")
        lastCorrection = nil
        learn(suggestion, previous: ctx.words.last)
    }

    // MARK: - Glide typing

    /// Decodes a finished glide and inserts the best word. Returns false when nothing matched.
    @discardableResult
    func glide(path: [CGPoint], centers: [String: CGPoint], keyWidth: CGFloat) -> Bool {
        lastGlide = nil
        guard settings.glideTyping, mode == .letters else { return false }
        let before = proxy.documentContextBeforeInput ?? ""
        let startsNewWord = before.last.map { !$0.isWhitespace && !"([{\"“‘".contains($0) } ?? false
        let previous = TypingLogic.context(before: startsNewWord ? before + " " : before).words.last
        let user = self.user
        let model = router.local.model
        let leftContext = TypingLogic.context(before: startsNewWord ? before + " " : before).words
        var lexicon = SpellGlideLexicon(spell: router.local.spell, user: user)
        lexicon.model = model
        // With the bundled model the prior is a real log10 probability given the previous words (scale ~ -2…-8),
        // so it gets a lighter weight than the small seed/user score.
        let results = GlideDecoder.decode(
            path: path, centers: centers, keyWidth: keyWidth, lexicon: lexicon,
            prior: { w in
                if let model { return model.logProb(of: w, given: leftContext) + user.unigramScore(w) * 0.2 }
                return user.unigramScore(w) + 1.5 * (previous.map { user.bigramScore(previous: $0, next: w) } ?? 0)
            },
            priorWeight: model == nil ? 0.25 : 0.12)
        #if DEBUG
        let seq = String(GlideDecoder.keySequence(path: path, centers: centers))
        let pool = (seq.first).flatMap { f in seq.last.map { l in model?.words(first: f, last: l).count ?? -1 } } ?? -2
        lastGlideDebug = "model=\(model != nil) points=\(path.count) keyW=\(Int(keyWidth)) seq=\(seq) pool=\(pool) top="
            + results.prefix(5).map { "\($0.word):\(String(format: "%.2f", $0.shape))/\(String(format: "%.2f", $0.score))" }.joined(separator: ",")
        #endif
        guard let best = results.first else { return false }

        if startsNewWord {
            finishWord(trailing: " ")
            proxy.insertText(" ")
        }
        let state = shiftState
        func cased(_ w: String) -> String {
            state == .capsLock ? w.uppercased() : (state == .on ? w.prefix(1).uppercased() + w.dropFirst() : w)
        }
        proxy.insertText(cased(best.word) + " ")
        if state == .on { shiftState = .off; shiftIsAuto = false }
        learn(best.word, previous: previous)
        lastGlide = (cased(best.word), results.map { cased($0.word) })
        return true
    }

    // MARK: - Rewrites (✨ menu)

    /// The selected text, or else the current paragraph before the cursor.
    func rewriteTarget() -> (text: String, isSelection: Bool) {
        if let selected = proxy.selectedText, !selected.isEmpty { return (selected, true) }
        let before = proxy.documentContextBeforeInput ?? ""
        var paragraph = before.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        if paragraph.count > 500 {
            paragraph = String(paragraph.suffix(500))
            if let space = paragraph.firstIndex(of: " ") { paragraph = String(paragraph[paragraph.index(after: space)...]) }
        }
        return (paragraph, false)
    }

    func rewrite(style: RewriteStyle) async -> RewriteResult {
        let (target, isSelection) = rewriteTarget()
        guard !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .nothingToRewrite }
        let outcome = await aiRewriter(target, style)
        switch outcome {
        case .unavailable: return .unavailable
        case .failed: return .failed
        case .text(let newText, let usedAI):
            if isSelection {
                guard proxy.selectedText == target else { return .textChanged }
                proxy.insertText(newText)
            } else {
                guard (proxy.documentContextBeforeInput ?? "").hasSuffix(target) else { return .textChanged }
                for _ in 0..<target.count { proxy.deleteBackward() }
                proxy.insertText(newText)
            }
            lastCorrection = nil
            return .applied(usedAI: usedAI)
        }
    }
}
