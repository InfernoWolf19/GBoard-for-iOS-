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
}
