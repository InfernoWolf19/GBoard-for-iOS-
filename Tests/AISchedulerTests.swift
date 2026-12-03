import XCTest

/// Deterministic clock: time only moves when the test calls `advance`.
final class ManualClock: AIClock, @unchecked Sendable {
    private struct Sleeper { let id: Int; let deadline: TimeInterval; let cont: CheckedContinuation<Void, Error> }
    private let lock = NSLock()
    private var t: TimeInterval = 0
    private var sleepers: [Sleeper] = []
    private var nextID = 0

    func now() -> TimeInterval { lock.lock(); defer { lock.unlock() }; return t }

    func advance(_ dt: TimeInterval) {
        lock.lock()
        t += dt
        let due = sleepers.filter { $0.deadline <= t }
        sleepers.removeAll { $0.deadline <= t }
        lock.unlock()
        due.forEach { $0.cont.resume() }
    }

    /// Advances in small steps, letting tasks run between steps (real time is only used to yield).
    func tick(_ total: TimeInterval, step: TimeInterval = 0.05) async {
        var left = total
        while left > 0.0001 {
            let d = min(step, left)
            advance(d)
            left -= d
            try? await Task.sleep(nanoseconds: 4_000_000)
        }
    }

    func sleep(_ seconds: TimeInterval) async throws {
        lock.lock(); nextID += 1; let id = nextID; lock.unlock()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled { lock.unlock(); cont.resume(throwing: CancellationError()); return }
                if seconds <= 0 { lock.unlock(); cont.resume(); return }
                sleepers.append(Sleeper(id: id, deadline: t + seconds, cont: cont))
                lock.unlock()
            }
        } onCancel: {
            lock.lock()
            let s = sleepers.first { $0.id == id }
            sleepers.removeAll { $0.id == id }
            lock.unlock()
            s?.cont.resume(throwing: CancellationError())
        }
    }
}

/// Fake model: records calls, takes `latency` (on the manual clock) and then answers via `script`.
final class FakeBackend: @unchecked Sendable {
    let clock: ManualClock
    var latency: TimeInterval = 0.2
    var partialFirst: [String]?
    var script: @Sendable (AIRequest, Int) throws -> [String] = { req, _ in ["\(req.prefix)!"] }
    private let lock = NSLock()
    private var _calls: [AIRequest] = []
    init(clock: ManualClock) { self.clock = clock }

    var calls: [AIRequest] { lock.lock(); defer { lock.unlock() }; return _calls }

    var backend: AIBackend {
        { [self] req, partial in
            lock.lock(); _calls.append(req); let n = _calls.count; lock.unlock()
            if let p = partialFirst { partial(p) }
            try await clock.sleep(latency)
            return try script(req, n)
        }
    }
}

@MainActor
final class AISchedulerTests: XCTestCase {
    var clock: ManualClock!
    var fake: FakeBackend!
    var gateOpen = true
    var scheduler: AIScheduler!
    var delivered: [AIResult] = []
    var failures: [Error] = []

    override func setUp() {
        clock = ManualClock()
        fake = FakeBackend(clock: clock)
        gateOpen = true
        delivered = []
        failures = []
        scheduler = AIScheduler(clock: clock, gate: { [unowned self] in self.gateOpen },
                                onFailure: { [unowned self] e in self.failures.append(e) },
                                backend: fake.backend)
    }

    private func req(_ prefix: String, context: String = "see you", hint: AIFieldHint = .general) -> AIRequest {
        AIRequest(kind: .nextWord, context: context, prefix: prefix, hint: hint)
    }

    @discardableResult
    private func ask(_ r: AIRequest, trigger: AITrigger = .idle, valid: @escaping @MainActor () -> Bool = { true }) -> AIScheduler.Disposition {
        scheduler.request(r, trigger: trigger, stillValid: valid) { [unowned self] res in self.delivered.append(res) }
    }

    func testDebounceWaitsForIdleDelayBeforeCallingModel() async {
        ask(req("he"))
        await clock.tick(0.2)
        XCTAssertEqual(fake.calls.count, 0, "idle trigger must not hit the model before 0.3 s")
        await clock.tick(0.2)
        XCTAssertEqual(fake.calls.count, 1)
        await clock.tick(0.5)
        XCTAssertEqual(delivered.map(\.candidates), [["he!"]])
        XCTAssertTrue(delivered.last?.isFinal ?? false)
    }

    func testWordBoundaryFiresMuchFasterThanIdle() async {
        ask(req(""), trigger: .wordBoundary)
        await clock.tick(0.1)
        XCTAssertEqual(fake.calls.count, 1)
    }

    func testRapidKeystrokesCoalesceIntoOneModelCall() async {
        for p in ["h", "he", "hel", "hell"] {
            ask(req(p))
            await clock.tick(0.1)
        }
        await clock.tick(1.0)
        XCTAssertEqual(fake.calls.map(\.prefix), ["hell"])
        XCTAssertEqual(delivered.map(\.candidates), [["hell!"]])
    }

    func testNewerRequestCancelsInFlightRequestAndOnlyNewestIsDelivered() async {
        ask(req("aa"), trigger: .wordBoundary)
        await clock.tick(0.1)            // A is now in the model (latency 0.2)
        XCTAssertEqual(fake.calls.count, 1)
        ask(req("bb"), trigger: .wordBoundary)
        await clock.tick(1.0)
        XCTAssertEqual(fake.calls.map(\.prefix), ["aa", "bb"])
        XCTAssertEqual(delivered.map(\.request.prefix), ["bb"], "stale result for A must never be delivered")
    }

    func testCacheHitIsSynchronousAndSkipsModel() async {
        ask(req("he"))
        await clock.tick(1.0)
        XCTAssertEqual(fake.calls.count, 1)
        delivered = []
        let d = ask(req("he"))
        XCTAssertEqual(d, .cacheHit)
        XCTAssertEqual(delivered.count, 1, "cache hit is delivered before request() returns")
        XCTAssertTrue(delivered[0].fromCache)
        XCTAssertEqual(delivered[0].candidates, ["he!"])
        await clock.tick(1.0)
        XCTAssertEqual(fake.calls.count, 1)
        XCTAssertEqual(scheduler.cacheHitCount, 1)
        // A different prefix is a miss.
        XCTAssertEqual(ask(req("hi")), .scheduled)
    }

    func testCacheKeyUsesOnlyTheContextTail() async {
        let common = String(repeating: "word ", count: 100)
        ask(req("x", context: "AAAA " + common))
        await clock.tick(1.0)
        delivered = []
        XCTAssertEqual(ask(req("x", context: "BBBB " + common)), .cacheHit)
    }

    func testNoRequestWhenGateClosed() async {
        gateOpen = false
        XCTAssertEqual(ask(req("he")), .disabled)
        await clock.tick(2.0)
        XCTAssertEqual(fake.calls.count, 0)
        XCTAssertTrue(delivered.isEmpty)
    }

    func testGateClosingDuringDebounceStopsTheCall() async {
        ask(req("he"))
        await clock.tick(0.1)
        gateOpen = false
        await clock.tick(1.0)
        XCTAssertEqual(fake.calls.count, 0)
    }

    func testNoRequestForEmailOrURLFields() async {
        XCTAssertEqual(ask(req("he", hint: .email)), .disabled)
        XCTAssertEqual(ask(req("he", hint: .url)), .disabled)
        await clock.tick(1.0)
        XCTAssertEqual(fake.calls.count, 0)
    }

    func testExponentialBackoffAfterFailures() async {
        fake.script = { _, _ in throw AIError.failed("boom") }
        ask(req("a"), trigger: .wordBoundary)
        await clock.tick(0.6)
        XCTAssertEqual(scheduler.consecutiveFailures, 1)
        XCTAssertEqual(failures.count, 1)
        // 1 s backoff: immediately after, requests are refused without touching the model.
        guard case .backingOff = ask(req("b"), trigger: .wordBoundary) else { return XCTFail("expected backoff") }
        XCTAssertEqual(fake.calls.count, 1)
        await clock.tick(1.0)
        XCTAssertEqual(ask(req("c"), trigger: .wordBoundary), .scheduled)
        await clock.tick(0.6)
        XCTAssertEqual(scheduler.consecutiveFailures, 2)
        // second backoff is 2 s
        await clock.tick(1.5)
        guard case .backingOff = ask(req("d"), trigger: .wordBoundary) else { return XCTFail("expected 2 s backoff") }
        await clock.tick(0.6)
        XCTAssertEqual(ask(req("e"), trigger: .wordBoundary), .scheduled)
        let snap = scheduler.status.snapshot
        XCTAssertEqual(snap.failures, 2)
        XCTAssertNotNil(snap.lastError)
    }

    func testSuccessResetsBackoff() async {
        fake.script = { _, n in if n == 1 { throw AIError.failed("x") }; return ["ok"] }
        ask(req("a"), trigger: .wordBoundary)
        await clock.tick(0.6)
        await clock.tick(1.1)
        ask(req("b"), trigger: .wordBoundary)
        await clock.tick(0.6)
        XCTAssertEqual(scheduler.consecutiveFailures, 0)
        XCTAssertEqual(delivered.last?.candidates, ["ok"])
    }

    func testRateLimitBacksOffLongerAndBenignErrorsDoNot() async {
        fake.script = { _, _ in throw AIError.rateLimited }
        ask(req("a"), trigger: .wordBoundary)
        await clock.tick(0.6)
        XCTAssertGreaterThanOrEqual(scheduler.backoffUntil - clock.now(), 8.0)

        // fresh scheduler: benign errors (guardrail etc.) are not failures
        fake.script = { _, _ in throw AIError.benign("guardrail") }
        let s2 = AIScheduler(clock: clock, backend: fake.backend)
        s2.request(req("zz"), trigger: .wordBoundary) { _ in }
        await clock.tick(0.6)
        XCTAssertEqual(s2.consecutiveFailures, 0)
        XCTAssertEqual(s2.status.snapshot.failures, 0)
    }

    func testStaleResultIsDroppedWhenTextChanged() async {
        var textUnchanged = true
        ask(req("he"), trigger: .wordBoundary, valid: { textUnchanged })
        await clock.tick(0.1)            // in flight
        textUnchanged = false            // user typed something else
        await clock.tick(1.0)
        XCTAssertTrue(delivered.isEmpty)
        XCTAssertEqual(scheduler.staleDropCount, 1)
        XCTAssertEqual(scheduler.status.snapshot.staleDrops, 1)
        // The answer is still cached for its key.
        XCTAssertEqual(ask(req("he")), .cacheHit)
    }

    func testInvalidateDropsPendingAndInFlightWork() async {
        ask(req("he"), trigger: .idle)
        scheduler.invalidate()
        await clock.tick(1.0)
        XCTAssertEqual(fake.calls.count, 0)
        ask(req("hi"), trigger: .wordBoundary)
        await clock.tick(0.1)
        scheduler.invalidate()
        await clock.tick(1.0)
        XCTAssertTrue(delivered.isEmpty)
    }

    func testTimeoutCountsAsFailure() async {
        fake.latency = 100
        ask(req("he"), trigger: .wordBoundary)
        await clock.tick(7.0)            // cold timeout is 6 s
        XCTAssertEqual(scheduler.consecutiveFailures, 1)
        XCTAssertEqual(failures.first as? AIError, .timedOut)
        XCTAssertTrue(delivered.isEmpty)
    }

    func testStreamedPartialIsDeliveredBeforeFinal() async {
        fake.partialFirst = ["hello"]
        fake.latency = 0.5
        ask(req(""), trigger: .wordBoundary)
        await clock.tick(0.3)
        XCTAssertEqual(delivered.map(\.isFinal), [false])
        XCTAssertEqual(delivered.first?.candidates, ["hello"])
        fake.script = { _, _ in ["hello", "help"] }
        await clock.tick(0.6)
        XCTAssertEqual(delivered.map(\.isFinal), [false, true])
        XCTAssertEqual(delivered.last?.candidates, ["hello", "help"])
    }

    func testSuccessIsRecordedInStatusWithLatency() async {
        ask(req("he"), trigger: .wordBoundary)
        await clock.tick(1.0)
        let snap = scheduler.status.snapshot
        XCTAssertEqual(snap.successes, 1)
        XCTAssertEqual(snap.recentLatenciesMs.count, 1)
        XCTAssertGreaterThan(snap.medianLatencyMs ?? 0, 100)
    }

    func testMinimumSpacingBetweenModelCalls() async {
        ask(req("aa"), trigger: .wordBoundary)
        await clock.tick(0.1)
        XCTAssertEqual(fake.calls.count, 1)
        // Newer request right after the first started: must wait until lastStart + minInterval (0.12).
        ask(req("bb"), trigger: .wordBoundary)
        XCTAssertEqual(fake.calls.count, 1)
        await clock.tick(1.0)
        XCTAssertEqual(fake.calls.count, 2)
    }
}

final class LRUCacheTests: XCTestCase {
    func testEvictsLeastRecentlyUsed() {
        var c = LRUCache<String, Int>(capacity: 2)
        c.put("a", 1); c.put("b", 2)
        XCTAssertEqual(c.get("a"), 1)    // a is now most recent
        c.put("c", 3)                    // evicts b
        XCTAssertNil(c.get("b"))
        XCTAssertEqual(c.get("a"), 1)
        XCTAssertEqual(c.get("c"), 3)
        XCTAssertEqual(c.count, 2)
    }

    func testOverwriteDoesNotGrow() {
        var c = LRUCache<String, Int>(capacity: 2)
        c.put("a", 1); c.put("a", 5)
        XCTAssertEqual(c.count, 1)
        XCTAssertEqual(c.get("a"), 5)
    }
}

final class AIStatusTests: XCTestCase {
    func testMedianOddAndEven() {
        let s = AIStatus()
        [300.0, 100, 200].forEach { s.recordSuccess(latencyMs: $0) }
        XCTAssertEqual(s.snapshot.medianLatencyMs, 200)
        s.recordSuccess(latencyMs: 400)
        XCTAssertEqual(s.snapshot.medianLatencyMs, 250)
    }

    func testWindowKeepsOnlyRecentSamples() {
        let s = AIStatus()
        for i in 0..<(AIStatus.windowSize + 5) { s.recordSuccess(latencyMs: Double(i)) }
        XCTAssertEqual(s.snapshot.recentLatenciesMs.count, AIStatus.windowSize)
        XCTAssertEqual(s.snapshot.recentLatenciesMs.first, 5)
        XCTAssertEqual(s.snapshot.successes, AIStatus.windowSize + 5)
    }

    func testP95() {
        let s = AIStatus()
        for i in 1...20 { s.recordSuccess(latencyMs: Double(i * 10)) }
        XCTAssertEqual(s.snapshot.p95LatencyMs, 190)
    }

    func testSummaryText() {
        let s = AIStatus()
        XCTAssertEqual(s.summary(availability: .available), "Apple model: available, no calls yet, last error none")
        s.recordSuccess(latencyMs: 420)
        s.recordFailure(AIError.timedOut)
        XCTAssertEqual(s.summary(availability: .available), "Apple model: available, median 420 ms, last error timedOut")
        XCTAssertTrue(s.summary(availability: .unsupportedOS).contains("needs iOS 26"))
        XCTAssertTrue(s.summary(availability: .unavailable("modelNotReady")).contains("unavailable (modelNotReady)"))
    }

    func testThreadSafety() {
        let s = AIStatus()
        DispatchQueue.concurrentPerform(iterations: 400) { i in
            if i % 2 == 0 { s.recordSuccess(latencyMs: Double(i)) } else { s.recordFailure(AIError.timedOut) }
            _ = s.snapshot
        }
        XCTAssertEqual(s.snapshot.successes, 200)
        XCTAssertEqual(s.snapshot.failures, 200)
    }
}

final class AIPromptTests: XCTestCase {
    func testTailIsUnchangedWhenShort() {
        XCTAssertEqual(AIPrompt.tail("see you"), "see you")
    }

    func testTailNeverStartsMidWordAndRespectsBudget() {
        let text = String(repeating: "abcd ", count: 100)
        let exact = AIPrompt.tail(text, maxChars: 300)
        XCTAssertEqual(exact.count, 300)
        let mid = AIPrompt.tail(text, maxChars: 302)
        XCTAssertLessThanOrEqual(mid.count, 302)
        XCTAssertTrue(mid.hasPrefix("abcd"))
    }

    func testPromptsStayWithinBudgetAndInstructionsAreStable() {
        let long = String(repeating: "lorem ipsum ", count: 200)
        let p = AIPrompt.nextWordPrompt(context: long, prefix: "he", hint: .messaging)
        XCTAssertLessThan(p.count, AIPrompt.maxContextChars + 120)
        XCTAssertTrue(p.hasPrefix(AIPrompt.nextWordPromptPrefix), "fixed prefix keeps prompt-cache hits")
        XCTAssertTrue(p.contains("Partial word being typed: he"))
        XCTAssertTrue(AIPrompt.nextWordPrompt(context: "hi", prefix: "", hint: .general).hasSuffix("Next word:"))
        XCTAssertFalse(AIPrompt.nextWordInstructions.contains("\(Date())"))
    }

    func testCandidateParsing() {
        XCTAssertEqual(AIPrompt.candidates(from: "1. hello\n- world\nhelp\nextra", prefix: "", isFinal: true), ["hello", "world", "help"])
        XCTAssertEqual(AIPrompt.candidates(from: "hello\nwor", prefix: "", isFinal: false), ["hello"], "unfinished last line is held back")
        XCTAssertEqual(AIPrompt.candidates(from: "hello\nworld\nhelp", prefix: "he", isFinal: true), ["hello", "help"])
        XCTAssertEqual(AIPrompt.candidates(from: "Hello, hello, \"you\"", prefix: "", isFinal: true), ["Hello", "you"])
        XCTAssertEqual(AIPrompt.candidates(from: "two words\n\n", prefix: "", isFinal: true), [])
    }

    func testCleanSentence() {
        XCTAssertEqual(AIPrompt.cleanSentence("\"I can't go.\"\nExplanation"), "I can't go.")
        XCTAssertEqual(AIPrompt.cleanSentence("  plain  "), "plain")
    }

    func testTriggerPolicy() {
        XCTAssertEqual(AITrigger.policy(before: "see you ", prefix: ""), .wordBoundary)
        XCTAssertEqual(AITrigger.policy(before: "see yo", prefix: "yo"), .idle)
        XCTAssertNil(AITrigger.policy(before: "see y", prefix: "y"), "single letter: local engine only")
        XCTAssertEqual(AITrigger.policy(before: "See you.", prefix: ""), .sentenceEnd)
        XCTAssertNil(AITrigger.policy(before: nil, prefix: ""))
        XCTAssertNil(AITrigger.policy(before: "", prefix: ""))
    }

    func testFieldHints() {
        XCTAssertTrue(AIFieldHint.general.wantsAI)
        XCTAssertFalse(AIFieldHint.email.wantsAI)
        XCTAssertEqual(AIFieldHint(keyboardType: .emailAddress, contentType: nil), .email)
        XCTAssertEqual(AIFieldHint(keyboardType: .default, contentType: .username), .code)
        XCTAssertEqual(AIFieldHint(keyboardType: .webSearch, contentType: nil), .search)
        XCTAssertEqual(AIFieldHint(keyboardType: nil, contentType: nil), .general)
    }
}
