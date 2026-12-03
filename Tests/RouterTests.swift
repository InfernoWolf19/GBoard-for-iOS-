import XCTest

@MainActor
final class RouterTests: XCTestCase {
    private func makeRouter() -> IntelligenceRouter {
        IntelligenceRouter(local: LocalEngine(spell: FakeSpell(dictionary: ["the"], guesses: ["teh": ["the"]]),
                                              user: UserLanguageModel(fileURL: nil)))
    }

    func testMergePutsAIFirstDedupesAndFiltersByPrefix() {
        let merged = IntelligenceRouter.merge(ai: ["Hello", "help", "world", "hello!"], local: ["help", "helmet"], prefix: "hel", limit: 3)
        XCTAssertEqual(merged, ["Hello", "help", "helmet"])
    }

    func testMergeWithNoPrefixKeepsPlainAIWordsOnly() {
        let merged = IntelligenceRouter.merge(ai: ["you", "a b", ""], local: ["me"], prefix: "", limit: 3)
        XCTAssertEqual(merged, ["you", "me"])
    }

    func testCircuitBreakerDisablesAIAfterRepeatedFailures() {
        let r = makeRouter()
        let now = Date()
        for _ in 0..<(IntelligenceRouter.failureLimit - 1) { r.recordFailure(AIError.timedOut, now: now) }
        XCTAssertLessThanOrEqual(r.disabledUntil, now)
        r.recordFailure(AIError.timedOut, now: now)
        XCTAssertGreaterThan(r.disabledUntil, now)
        XCTAssertFalse(r.aiUsable)
    }

    func testSuccessResetsFailureCount() {
        let r = makeRouter()
        r.recordFailure(AIError.timedOut)
        r.recordSuccess()
        XCTAssertEqual(r.consecutiveFailures, 0)
    }

    func testRewriteFallsBackToLocalFixWithoutAI() async {
        let r = makeRouter()
        r.settings.aiMode = .off
        let fix = await r.rewrite("teh", style: .fix)
        XCTAssertEqual(fix, .text("The", usedAI: false))
        let tone = await r.rewrite("teh", style: .formal)
        XCTAssertEqual(tone, .unavailable)
    }

    func testIsPlainWord() {
        XCTAssertTrue(IntelligenceRouter.isPlainWord("don't"))
        XCTAssertFalse(IntelligenceRouter.isPlainWord("two words"))
        XCTAssertFalse(IntelligenceRouter.isPlainWord(""))
    }

    func testWithTimeoutThrowsWhenTooSlow() async {
        do {
            _ = try await withTimeout(0.05) { try await Task.sleep(nanoseconds: 2_000_000_000); return 1 }
            XCTFail("expected timeout")
        } catch {
            XCTAssertEqual(error as? AIError, .timedOut)
        }
        let ok = try? await withTimeout(1) { 42 }
        XCTAssertEqual(ok, 42)
    }

    // MARK: - Scheduler integration (fake backend, real clock, tiny delays)

    private func makeFakeRouter(available: AIAvailability = .available,
                                backend: @escaping AIBackend) -> IntelligenceRouter {
        IntelligenceRouter(local: LocalEngine(spell: FakeSpell(dictionary: ["the"]), user: UserLanguageModel(fileURL: nil)),
                           availability: { available }, backend: backend)
    }

    private func waitUntil(_ timeout: TimeInterval = 2, _ cond: () -> Bool) async {
        let end = Date().addingTimeInterval(timeout)
        while !cond(), Date() < end { try? await Task.sleep(nanoseconds: 5_000_000) }
    }

    func testRequestSuggestionsMergesAIFirstThenLocal() async {
        let r = makeFakeRouter { _, _ in ["hello", "help"] }
        var got: [[String]] = []
        let d = r.requestSuggestions(contextText: "say", prefix: "hel", local: ["helmet"], trigger: .wordBoundary) { got.append($0) }
        XCTAssertEqual(d, .scheduled)
        await waitUntil { !got.isEmpty }
        XCTAssertEqual(got.last, ["hello", "help", "helmet"])
        XCTAssertEqual(r.status.snapshot.successes, 1)
        XCTAssertEqual(r.consecutiveFailures, 0)
    }

    func testRequestSuggestionsDisabledWhenAIOffOrUnavailable() {
        let off = makeFakeRouter { _, _ in ["x"] }
        off.settings.aiMode = .off
        XCTAssertEqual(off.requestSuggestions(contextText: "a", prefix: "b", local: [], trigger: .idle) { _ in }, .disabled)
        let unavailable = makeFakeRouter(available: .unsupportedOS) { _, _ in ["x"] }
        XCTAssertEqual(unavailable.requestSuggestions(contextText: "a", prefix: "b", local: [], trigger: .idle) { _ in }, .disabled)
        XCTAssertFalse(unavailable.aiUsable)
    }

    func testSchedulerFailuresFeedTheCircuitBreakerButBenignDoNot() async {
        let r = makeFakeRouter { _, _ in throw AIError.failed("x") }
        r.requestSuggestions(contextText: "a", prefix: "", local: [], trigger: .wordBoundary) { _ in }
        await waitUntil { r.consecutiveFailures > 0 }
        XCTAssertEqual(r.consecutiveFailures, 1)
        XCTAssertNotNil(r.lastError)

        let b = makeFakeRouter { _, _ in throw AIError.benign("guardrail") }
        b.requestSuggestions(contextText: "a", prefix: "", local: [], trigger: .wordBoundary) { _ in }
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(b.consecutiveFailures, 0)
        b.recordFailure(AIError.benign("x"))
        XCTAssertEqual(b.consecutiveFailures, 0)
    }

    func testRequestVerifyOnlyDeliversRealDifferentWordWithCase() async {
        let r = makeFakeRouter { req, _ in [req.prefix == "There" ? "Their" : req.prefix] }
        var fixed: [String] = []
        r.requestVerify(word: "There", contextText: "I lost") { fixed.append($0) }
        await waitUntil { !fixed.isEmpty }
        XCTAssertEqual(fixed, ["Their"])
        var none: [String] = []
        r.requestVerify(word: "fine", contextText: "all") { none.append($0) }
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(none.isEmpty)
    }

    func testRequestSmartFixDeliversOnlySafePlan() async {
        let r = makeFakeRouter { _, _ in ["I can't believe the weather"] }
        var plans: [SmartFixPlan] = []
        r.requestSmartFix(sentence: "I cant belive teh weather", trigger: .sentenceEnd) { plans.append($0) }
        await waitUntil { !plans.isEmpty }
        XCTAssertEqual(plans.first?.safeEdits.count, 3)
    }

    func testAIStatusSummaryReflectsAvailability() {
        let r = makeFakeRouter(available: .unavailable("modelNotReady")) { _, _ in [] }
        XCTAssertTrue(r.aiStatusSummary.contains("unavailable (modelNotReady)"))
    }
}
