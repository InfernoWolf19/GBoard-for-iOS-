import UIKit

final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate, SuggestionBarDelegate {
    private let keyboardView = KeyboardView()
    private let suggestionBar = SuggestionBarView()
    private let engine = SuggestionEngine()

    private var lastShiftTap = Date.distantPast
    private var lastSpaceTap = Date.distantPast

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardView.delegate = self
        suggestionBar.delegate = self
        suggestionBar.onDiagnostics = { [weak self] in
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
            keyboardView.heightAnchor.constraint(equalToConstant: 216),
        ])
        refreshState()
    }

    override func viewWillLayoutSubviews() {
        keyboardView.showsGlobeKey = needsInputModeSwitchKey
        super.viewWillLayoutSubviews()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        refreshState()
    }

    // MARK: - KeyboardViewDelegate

    func keyboardView(_ view: KeyboardView, requestsNextKeyboardFrom button: UIView, event: UIEvent) {
        handleInputModeList(from: button, with: event)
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
            break // handled by the touch-event path above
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
        if now.timeIntervalSince(lastSpaceTap) < 1.0, TypingLogic.allowsDoubleSpacePeriod(before: before) {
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
        guard let fix = engine.correction(for: word) else { return }
        for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(fix)
    }

    private func refreshState() {
        let before = textDocumentProxy.documentContextBeforeInput
        if keyboardView.shiftState != .capsLock {
            let type = textDocumentProxy.autocapitalizationType ?? .none
            let shouldCap = TypingLogic.shouldCapitalize(before: before, type: type)
            if keyboardView.mode == .letters {
                keyboardView.shiftState = shouldCap ? .on : .off
            }
        }
        keyboardView.returnTitle = Self.returnTitle(for: textDocumentProxy.returnKeyType ?? .default)
        suggestionBar.update(engine.suggestions(for: TypingLogic.currentWord(before: before)))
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
