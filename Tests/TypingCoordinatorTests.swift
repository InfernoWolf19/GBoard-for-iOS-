import XCTest
import UIKit

/// A tiny model of a text field: the text before the cursor, plus an optional selection.
final class FakeProxy: TextProxy {
    var text = ""
    var selection: String?
    var documentContextBeforeInput: String? { text.isEmpty ? nil : text }
    var selectedText: String? { selection }
    func insertText(_ t: String) {
        if let s = selection, text.hasSuffix(s) { text.removeLast(s.count); selection = nil }
        text += t
    }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
}

@MainActor
final class TypingCoordinatorTests: XCTestCase {
    private var proxy: FakeProxy!
    private var coordinator: TypingCoordinator!
    private var user: UserLanguageModel!

    private let dictionary = ["the", "cat", "like", "it", "hello", "help", "there", "their", "is", "a", "on", "my", "way", "and", "i"]
    private let guesses: [String: [String]] = ["teh": ["the", "ten"], "helo": ["hello", "help"], "cta": ["cat"]]

    override func setUp() {
        super.setUp()
        proxy = FakeProxy()
        user = UserLanguageModel(fileURL: nil)
        let engine = LocalEngine(spell: FakeSpell(dictionary: dictionary, guesses: guesses), user: user)
        coordinator = TypingCoordinator(proxy: proxy, router: IntelligenceRouter(local: engine))
        coordinator.aiAvailable = { false }
    }

    private func type(_ s: String, at time: Date = Date()) {
        for ch in s {
            if ch == " " { coordinator.handle(.space, now: time) } else { coordinator.handle(.character(String(ch))) }
        }
    }

    func testPlainTyping() {
        type("hello")
        XCTAssertEqual(proxy.text, "hello")
    }

    func testShiftTypesOneCapitalThenReleases() {
        coordinator.handle(.shift)
        XCTAssertEqual(coordinator.shiftState, .on)
        type("hi")
        XCTAssertEqual(proxy.text, "Hi")
        XCTAssertEqual(coordinator.shiftState, .off)
    }

    func testAutoCapitalisesAtStartAndAfterSentenceEnd() {
        coordinator.refreshAutoShift(type: .sentences)
        XCTAssertEqual(coordinator.shiftState, .on)
        type("a")
        XCTAssertEqual(proxy.text, "A")
        coordinator.refreshAutoShift(type: .sentences)
        XCTAssertEqual(coordinator.shiftState, .off)
        proxy.text = "Done. "
        coordinator.refreshAutoShift(type: .sentences)
        XCTAssertEqual(coordinator.shiftState, .on)
    }

    /// Regression: the first build reset a manual Shift tap to off on the next refresh.
    func testManualShiftSurvivesAutoShiftRefresh() {
        proxy.text = "hello "
        coordinator.refreshAutoShift(type: .sentences)
        XCTAssertEqual(coordinator.shiftState, .off)
        coordinator.handle(.shift)
        coordinator.refreshAutoShift(type: .sentences)
        XCTAssertEqual(coordinator.shiftState, .on, "manual shift must not be cancelled")
        type("w")
        XCTAssertEqual(proxy.text, "hello W")
    }

    func testAutoShiftIsReleasedWhenTheContextChanges() {
        coordinator.refreshAutoShift(type: .sentences)
        XCTAssertEqual(coordinator.shiftState, .on)
        proxy.text = "hello "
        coordinator.refreshAutoShift(type: .sentences)
        XCTAssertEqual(coordinator.shiftState, .off)
    }

    func testDoubleTapShiftIsCapsLock() {
        let t = Date()
        coordinator.handle(.shift, now: t)
        coordinator.handle(.shift, now: t.addingTimeInterval(0.15))
        XCTAssertEqual(coordinator.shiftState, .capsLock)
        type("ab")
        XCTAssertEqual(proxy.text, "AB")
        coordinator.handle(.shift)
        XCTAssertEqual(coordinator.shiftState, .off)
    }

    func testAutoCapitalizeSettingOffNeverAutoShifts() {
        coordinator.settings.autoCapitalize = false
        coordinator.refreshAutoShift(type: .sentences)
        XCTAssertEqual(coordinator.shiftState, .off)
    }

    func testAutocorrectOnSpace() {
        type("teh ")
        XCTAssertEqual(proxy.text, "the ")
    }

    func testAutocorrectBeforePunctuationAndReturn() {
        type("teh.")
        XCTAssertEqual(proxy.text, "the.")
        proxy.text = ""
        type("teh")
        coordinator.handle(.returnKey)
        XCTAssertEqual(proxy.text, "the\n")
    }

    func testBackspaceUndoesAutocorrectAndTeachesTheWord() {
        type("teh ")
        XCTAssertEqual(proxy.text, "the ")
        coordinator.handle(.delete)
        XCTAssertEqual(proxy.text, "teh", "first backspace restores what was typed")
        coordinator.handle(.delete)
        XCTAssertEqual(proxy.text, "te", "second backspace is a normal delete")
        proxy.text = ""
        type("teh ")
        XCTAssertEqual(proxy.text, "teh ", "the rejected correction is not made again")
    }

    func testTypingAfterCorrectionMakesBackspaceNormal() {
        type("teh c")
        XCTAssertEqual(proxy.text, "the c")
        coordinator.handle(.delete)
        XCTAssertEqual(proxy.text, "the ")
    }

    func testAutocorrectOffLeavesTextAlone() {
        coordinator.settings.autocorrect = .off
        type("teh ")
        XCTAssertEqual(proxy.text, "teh ")
    }

    func testPersonalWordIsNotCorrected() {
        coordinator.settings.personalWords = ["teh"]
        type("teh ")
        XCTAssertEqual(proxy.text, "teh ")
    }

    func testShortcutExpandsOnSpace() {
        coordinator.settings.shortcuts = [TextShortcut(trigger: "omw", expansion: "On my way!")]
        type("omw ")
        XCTAssertEqual(proxy.text, "On my way! ")
    }

    func testDoubleSpaceMakesAPeriod() {
        let t = Date()
        type("hello")
        coordinator.handle(.space, now: t)
        coordinator.handle(.space, now: t.addingTimeInterval(0.3))
        XCTAssertEqual(proxy.text, "hello. ")
    }

    func testDoubleSpaceNotWhenSlowOrDisabled() {
        let t = Date()
        type("hello")
        coordinator.handle(.space, now: t)
        coordinator.handle(.space, now: t.addingTimeInterval(2))
        XCTAssertEqual(proxy.text, "hello  ")
        proxy.text = ""
        coordinator.settings.doubleSpacePeriod = false
        type("hello")
        coordinator.handle(.space, now: t)
        coordinator.handle(.space, now: t.addingTimeInterval(0.2))
        XCTAssertEqual(proxy.text, "hello  ")
    }

    func testNormalDelete() {
        type("cat")
        coordinator.handle(.delete)
        XCTAssertEqual(proxy.text, "ca")
    }

    func testLearningFromTyping() {
        type("quokka quokka ")
        XCTAssertGreaterThanOrEqual(user.count(of: "quokka"), 2)
        coordinator.settings.learnFromTyping = false
        type("zebra ")
        XCTAssertEqual(user.count(of: "zebra"), 0)
    }

    func testAcceptSuggestionReplacesCurrentWord() {
        type("hel")
        coordinator.acceptSuggestion("hello")
        XCTAssertEqual(proxy.text, "hello ")
    }

    func testLocalSuggestionsFollowTheText() {
        type("hel")
        XCTAssertTrue(coordinator.suggestions().contains("hello"))
    }

    // MARK: - AI real-word correction

    func testAICorrectionAppliesWhenTextUnchanged() async {
        coordinator.aiAvailable = { true }
        coordinator.aiVerifier = { word, _ in word == "their" ? "there" : nil }
        var edited = false
        coordinator.onAsyncEdit = { edited = true }
        type("it is their ")
        await coordinator.waitForPendingAI()
        XCTAssertEqual(proxy.text, "it is there ")
        XCTAssertTrue(edited)
        // …and backspace undoes it.
        coordinator.handle(.delete)
        XCTAssertEqual(proxy.text, "it is their")
    }

    func testAICorrectionIsDroppedIfTheUserMovedOn() async {
        coordinator.aiAvailable = { true }
        coordinator.aiVerifier = { _, _ in
            try? await Task.sleep(nanoseconds: 50_000_000)
            return "there"
        }
        type("it is their ")
        type("a")                       // user keeps typing before the model answers
        await coordinator.waitForPendingAI()
        XCTAssertEqual(proxy.text, "it is their a")
    }

    func testNoAICallWhenUnavailable() async {
        var called = false
        coordinator.aiAvailable = { false }
        coordinator.aiVerifier = { _, _ in called = true; return nil }
        type("hello ")
        await coordinator.waitForPendingAI()
        XCTAssertFalse(called)
    }

    // MARK: - Glide

    private func centers() -> [String: CGPoint] {
        var out: [String: CGPoint] = [:]
        for (ch, pos) in KeyboardGeometry.positions { out[String(ch)] = CGPoint(x: 20 + pos.x * 36, y: 25 + pos.y * 50) }
        return out
    }

    private func pathFor(_ word: String) -> [CGPoint] {
        let c = centers()
        var pts: [CGPoint] = []
        var last: Character?
        for ch in word where ch != last { if let p = c[String(ch)] { pts.append(p) }; last = ch }
        var out: [CGPoint] = []
        for i in 0..<(pts.count - 1) {
            for s in 0..<12 {
                let t = CGFloat(s) / 12
                out.append(CGPoint(x: pts[i].x + (pts[i + 1].x - pts[i].x) * t, y: pts[i].y + (pts[i + 1].y - pts[i].y) * t))
            }
        }
        out.append(pts[pts.count - 1])
        return out
    }

    func testGlideInsertsTheWordAndOffersAlternates() {
        XCTAssertTrue(coordinator.glide(path: pathFor("hello"), centers: centers(), keyWidth: 34))
        XCTAssertEqual(proxy.text, "hello ")
        XCTAssertEqual(coordinator.lastGlide?.word, "hello")
        XCTAssertTrue(coordinator.suggestions().contains("hello"))
    }

    func testGlideAfterAWordAddsASpaceAndUsesCapsWhenShifted() {
        type("it ")
        coordinator.handle(.shift)
        XCTAssertTrue(coordinator.glide(path: pathFor("hello"), centers: centers(), keyWidth: 34))
        XCTAssertEqual(proxy.text, "it Hello ")
        XCTAssertEqual(coordinator.shiftState, .off)
    }

    func testGlideWithoutAWordInTheCheckerFailsCleanly() {
        proxy.text = "x"
        XCTAssertFalse(coordinator.glide(path: pathFor("qzq"), centers: centers(), keyWidth: 34))
        XCTAssertEqual(proxy.text, "x", "a failed glide must not insert a stray space")
    }

    func testPickingAnAlternateReplacesTheGlideWord() {
        coordinator.glide(path: pathFor("hello"), centers: centers(), keyWidth: 34)
        coordinator.acceptSuggestion("help")
        XCTAssertEqual(proxy.text, "help ")
    }

    func testGlideDisabledDoesNothing() {
        coordinator.settings.glideTyping = false
        XCTAssertFalse(coordinator.glide(path: pathFor("hello"), centers: centers(), keyWidth: 34))
        XCTAssertEqual(proxy.text, "")
    }

    // MARK: - Rewrite

    func testLocalFixRewritesTheParagraph() async {
        proxy.text = "first line\nteh cat is on my way"
        coordinator.settings.aiMode = .off
        let r = await coordinator.rewrite(style: .fix)
        XCTAssertEqual(r, .applied(usedAI: false))
        XCTAssertEqual(proxy.text, "first line\nThe cat is on my way")
    }

    func testToneRewriteWithoutAIIsUnavailableAndLeavesTextAlone() async {
        proxy.text = "hello"
        coordinator.settings.aiMode = .off
        let r = await coordinator.rewrite(style: .formal)
        XCTAssertEqual(r, .unavailable)
        XCTAssertEqual(proxy.text, "hello")
    }

    func testRewriteUsesSelectionWhenPresent() async {
        proxy.text = "keep this. fix teh"
        proxy.selection = "fix teh"
        coordinator.aiRewriter = { text, _ in .text("Fix the", usedAI: true) }
        let r = await coordinator.rewrite(style: .fix)
        XCTAssertEqual(r, .applied(usedAI: true))
        XCTAssertEqual(proxy.text, "keep this. Fix the")
    }

    func testRewriteAbortsIfTextChangedMeanwhile() async {
        proxy.text = "hello there"
        coordinator.aiRewriter = { [proxy] text, _ in
            proxy!.text += " friend"      // user typed while the model was working
            return .text("Hi", usedAI: true)
        }
        let r = await coordinator.rewrite(style: .casual)
        XCTAssertEqual(r, .textChanged)
        XCTAssertEqual(proxy.text, "hello there friend")
    }

    func testNothingToRewrite() async {
        let r = await coordinator.rewrite(style: .fix)
        XCTAssertEqual(r, .nothingToRewrite)
    }

    // MARK: - Sentence smart fix

    func testLastSentenceExtraction() {
        let r = TypingCoordinator.lastSentence(in: "Hello there. i went to teh store.")
        XCTAssertEqual(r?.sentence, "i went to teh store.")
        XCTAssertEqual(r?.preceding, "Hello there.")
        XCTAssertNil(TypingCoordinator.lastSentence(in: "no punctuation here"))
        XCTAssertNil(TypingCoordinator.lastSentence(in: "Hi."), "too short to be worth a model call")
    }

    func testSmartFixAppliesSafeEditsAndBackspaceUndoesIt() {
        coordinator.aiAvailable = { true }
        coordinator.aiSmartFix = { sentence, _, _, stillValid, deliver in
            XCTAssertEqual(sentence, "i went to teh store.")
            XCTAssertTrue(stillValid())
            deliver(SmartFix.plan(original: sentence, corrected: "I went to the store."))
        }
        coordinator.settings.autocorrect = .gentle
        proxy.text = "i went to teh store"
        coordinator.handle(.character("."))
        XCTAssertEqual(proxy.text, "I went to the store.")
        coordinator.handle(.delete)
        XCTAssertEqual(proxy.text, "i went to teh store.", "backspace restores the original sentence")
    }

    func testSmartFixKeepsTrailingSpaceTypedMeanwhile() {
        coordinator.aiAvailable = { true }
        var pendingDeliver: (@MainActor (SmartFixPlan) -> Void)?
        coordinator.aiSmartFix = { sentence, _, _, _, deliver in pendingDeliver = deliver
            _ = sentence }
        proxy.text = "i went to teh store"
        coordinator.handle(.character("."))
        proxy.text += " "                 // user typed a space before the model answered
        pendingDeliver?(SmartFix.plan(original: "i went to teh store.", corrected: "I went to the store."))
        XCTAssertEqual(proxy.text, "I went to the store. ")
    }

    func testSmartFixIsDroppedIfTheUserKeptTyping() {
        coordinator.aiAvailable = { true }
        var pendingDeliver: (@MainActor (SmartFixPlan) -> Void)?
        coordinator.aiSmartFix = { _, _, _, _, deliver in pendingDeliver = deliver }
        proxy.text = "i went to teh store"
        coordinator.handle(.character("."))
        proxy.text += " and then"         // new words after the sentence
        pendingDeliver?(SmartFix.plan(original: "i went to teh store.", corrected: "I went to the store."))
        XCTAssertEqual(proxy.text, "i went to teh store. and then")
    }

    func testNoSmartFixWhenAIUnavailableOrAutocorrectOff() {
        var asked = false
        coordinator.aiSmartFix = { _, _, _, _, _ in asked = true }
        coordinator.aiAvailable = { false }
        proxy.text = "i went to teh store"
        coordinator.handle(.character("."))
        XCTAssertFalse(asked)
        coordinator.aiAvailable = { true }
        coordinator.settings.autocorrect = .off
        proxy.text = "i went to teh store"
        coordinator.handle(.character("."))
        XCTAssertFalse(asked)
    }

    // MARK: - Proxy lag

    /// Inside a keyboard extension the proxy can report the text from before our latest insertion.
    final class LaggingProxy: TextProxy {
        var text = ""
        private var reported = ""
        var documentContextBeforeInput: String? { reported.isEmpty ? nil : reported }
        var selectedText: String? { nil }
        func insertText(_ t: String) { reported = text; text += t }
        func deleteBackward() { if !text.isEmpty { text.removeLast() }; reported = text }
    }

    func testDoubleSpaceWorksEvenWhenTheProxyLags() {
        let lag = LaggingProxy()
        let engine = LocalEngine(spell: FakeSpell(dictionary: dictionary, guesses: guesses), user: UserLanguageModel(fileURL: nil))
        let c = TypingCoordinator(proxy: lag, router: IntelligenceRouter(local: engine))
        c.aiAvailable = { false }
        let t = Date()
        for ch in "hello" { c.handle(.character(String(ch)), now: t) }
        c.handle(.space, now: t)
        c.handle(.space, now: t.addingTimeInterval(0.2))
        XCTAssertEqual(lag.text, "hello. ")
    }

    func testDoubleSpaceNotAfterPunctuationOrSecondTimeRound() {
        let t = Date()
        type("hi.")
        coordinator.handle(.space, now: t)
        coordinator.handle(.space, now: t.addingTimeInterval(0.2))
        XCTAssertEqual(proxy.text, "hi.  ", "no period after punctuation")
        proxy.text = ""
        type("ok")
        coordinator.handle(.space, now: t)
        coordinator.handle(.space, now: t.addingTimeInterval(0.2))
        coordinator.handle(.space, now: t.addingTimeInterval(0.4))
        XCTAssertEqual(proxy.text, "ok.  ", "third space is just a space")
    }
}

