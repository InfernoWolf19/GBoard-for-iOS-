import Foundation

/// Picks the best available intelligence tier at runtime and degrades automatically.
/// Tier 1: Apple's on-device model (context-aware, async).  Tier 2: the local engine (instant, always works).
/// If the Apple model errors or times out repeatedly (for example if the system blocks it inside the keyboard
/// extension, or the device is rate-limited), it is switched off for a cool-down period and the local engine
/// carries on, so the keyboard never depends on it.
@MainActor
final class IntelligenceRouter {
    let local: LocalEngine
    var settings = KeyboardSettings()

    private(set) var consecutiveFailures = 0
    private(set) var disabledUntil = Date.distantPast
    private(set) var lastError: String?
    static let failureLimit = 3
    static let cooldown: TimeInterval = 300

    /// Live health of the Apple-model tier (latency, failures, last error): show `status.summary(...)` in settings.
    let status = AIStatus()
    private let availabilityProvider: () -> AIAvailability
    private var cachedAvailability: (value: AIAvailability, at: Date)?
    private let backend: AIBackend

    /// The scheduler every AI request should go through (single in-flight, debounced, cached, backoff).
    /// Gated by `aiUsable`, so settings and the circuit breaker are always honoured.
    private(set) lazy var scheduler: AIScheduler = AIScheduler(
        status: status,
        gate: { [weak self] in self?.aiUsable ?? false },
        onSuccess: { [weak self] _ in self?.recordSuccess() },
        onFailure: { [weak self] error in self?.recordFailure(error) },
        backend: backend)

    init(local: LocalEngine,
         availability: @escaping () -> AIAvailability = { AppleIntelligence.availability },
         backend: @escaping AIBackend = AppleIntelligence.backend) {
        self.local = local
        self.availabilityProvider = availability
        self.backend = backend
    }

    var aiEnabledBySettings: Bool { settings.aiMode == .auto }

    /// Availability, re-read at most every 2 s (it is queried on every keystroke).
    var currentAvailability: AIAvailability {
        let now = Date()
        if let c = cachedAvailability, now.timeIntervalSince(c.at) < 2 { return c.value }
        let v = availabilityProvider()
        cachedAvailability = (v, now)
        return v
    }

    var aiUsable: Bool {
        aiEnabledBySettings && Date() >= disabledUntil && currentAvailability == .available
    }

    /// One-line status for UI, e.g. "Apple model: available, median 420 ms, last error none".
    var aiStatusSummary: String { status.summary(availability: currentAvailability) }

    // MARK: - Failure tracking

    func recordSuccess() { consecutiveFailures = 0; lastError = nil }

    func recordFailure(_ error: Error, now: Date = Date()) {
        if case AIError.benign = error { return }   // the model declined one input; it is not unhealthy
        lastError = "\(error)"
        consecutiveFailures += 1
        if consecutiveFailures >= Self.failureLimit {
            disabledUntil = now.addingTimeInterval(Self.cooldown)
            consecutiveFailures = 0
        }
    }

    // MARK: - Scheduled (non-blocking) tier 1 calls

    /// Asks the model for next-word candidates without ever blocking typing. `deliver` gets the merged list
    /// (AI first, then `local`) possibly several times (streamed partials, then final); it is never called for text
    /// that has changed (`stillValid` is re-checked) or after `cancelAI()`. Show `local` yourself BEFORE calling this.
    /// Returns what the scheduler did with the request.
    @discardableResult
    func requestSuggestions(contextText: String, prefix: String, local localList: [String],
                            hint: AIFieldHint = .general, trigger: AITrigger,
                            stillValid: @escaping @MainActor () -> Bool = { true },
                            deliver: @escaping @MainActor ([String]) -> Void) -> AIScheduler.Disposition {
        let req = AIRequest(kind: .nextWord, context: contextText, prefix: prefix, hint: hint)
        return scheduler.request(req, trigger: trigger, stillValid: stillValid) { result in
            let merged = Self.merge(ai: result.candidates, local: localList, prefix: prefix, limit: 3)
            if !merged.isEmpty { deliver(merged) }
        }
    }

    /// Context-aware real-word check (their/there) via the scheduler. `deliver` receives a single replacement word.
    @discardableResult
    func requestVerify(word: String, contextText: String, hint: AIFieldHint = .general,
                       stillValid: @escaping @MainActor () -> Bool = { true },
                       deliver: @escaping @MainActor (String) -> Void) -> AIScheduler.Disposition {
        let req = AIRequest(kind: .verifyWord, context: contextText, prefix: word, hint: hint)
        return scheduler.request(req, trigger: .wordBoundary, stillValid: stillValid) { result in
            guard result.isFinal, let fixed = result.candidates.first else { return }
            let trimmed = fixed.trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.isPlainWord(trimmed), trimmed.lowercased() != word.lowercased() else { return }
            deliver(TypingLogic.matchCase(of: word, for: trimmed))
        }
    }

    /// Sentence-level proofreading. `deliver` receives only the low-risk word-level edits (ranges against `sentence`);
    /// apply them with `SmartFix.apply` and keep the returned inverse for undo. Nothing is delivered if the filter
    /// rejects the rewrite or finds nothing to change.
    @discardableResult
    func requestSmartFix(sentence: String, contextText: String = "", hint: AIFieldHint = .general,
                         trigger: AITrigger = .sentenceEnd,
                         stillValid: @escaping @MainActor () -> Bool = { true },
                         deliver: @escaping @MainActor (SmartFixPlan) -> Void) -> AIScheduler.Disposition {
        let req = AIRequest(kind: .smartFix, context: contextText, prefix: sentence, hint: hint)
        return scheduler.request(req, trigger: trigger, stillValid: stillValid) { result in
            guard result.isFinal, let fixed = result.candidates.first else { return }
            let plan = SmartFix.plan(original: sentence, corrected: fixed)
            if !plan.isEmpty { deliver(plan) }
        }
    }

    /// Cancels pending/in-flight AI work and drops its result (call on cursor moves / field changes).
    func cancelAI() { scheduler.invalidate() }

    /// Warm the model when the keyboard appears.
    func prewarmAI() { if aiUsable { AppleIntelligence.prewarm() } }

    // MARK: - Tier 1 calls (legacy, awaitable)

    /// Merged suggestions: AI first (context-aware), then local, de-duplicated.
    func aiSuggestions(contextText: String, prefix: String, local localList: [String], limit: Int = 3) async -> [String]? {
        guard aiUsable else { return nil }
        do {
            let words = try await AppleIntelligence.nextWords(context: contextText, prefix: prefix)
            if Task.isCancelled { return nil }
            recordSuccess()
            return Self.merge(ai: words, local: localList, prefix: prefix, limit: limit)
        } catch {
            if !Task.isCancelled { recordFailure(error) }
            return nil
        }
    }

    func aiVerify(word: String, contextText: String) async -> String? {
        guard aiUsable else { return nil }
        do {
            let fixed = try await AppleIntelligence.verify(word: word, context: contextText)
            if Task.isCancelled { return nil }
            recordSuccess()
            let trimmed = fixed.trimmingCharacters(in: .whitespacesAndNewlines)
            // Only accept a single, plain word that actually differs.
            guard Self.isPlainWord(trimmed), trimmed.lowercased() != word.lowercased() else { return nil }
            return TypingLogic.matchCase(of: word, for: trimmed)
        } catch {
            if !Task.isCancelled { recordFailure(error) }
            return nil
        }
    }

    enum RewriteOutcome: Equatable {
        case text(String, usedAI: Bool)
        case unavailable
        case failed
    }

    /// AI rewrite when possible; spelling-only local fallback for `.fix`.
    func rewrite(_ text: String, style: RewriteStyle) async -> RewriteOutcome {
        if aiUsable {
            do {
                let out = try await AppleIntelligence.rewrite(text, style: style)
                recordSuccess()
                if let clean = TypingLogic.sanitizeRewrite(out, original: text) { return .text(clean, usedAI: true) }
                return .failed
            } catch {
                recordFailure(error)
            }
        }
        if style == .fix {
            return .text(local.fixSpelling(in: text, level: settings.autocorrect, personalWords: settings.personalWords), usedAI: false)
        }
        return .unavailable
    }

    // MARK: - Helpers

    nonisolated static func isPlainWord(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 24 && s.allSatisfy { $0.isLetter || $0 == "'" }
    }

    nonisolated static func merge(ai: [String], local: [String], prefix: String, limit: Int) -> [String] {
        let pre = prefix.lowercased()
        let cleanedAI = ai.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { isPlainWord($0) && (pre.isEmpty || $0.lowercased().hasPrefix(pre)) }
            .map { prefix.isEmpty ? $0 : TypingLogic.matchCase(of: prefix, for: $0) }
        var seen = Set<String>()
        return Array((cleanedAI + local).filter { seen.insert($0.lowercased()).inserted }.prefix(limit))
    }
}
