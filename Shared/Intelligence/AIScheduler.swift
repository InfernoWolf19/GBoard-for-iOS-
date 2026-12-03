import Foundation

// MARK: - Clock

/// Time source injected into the scheduler so tests can drive debounce, timeouts and backoff deterministically.
protocol AIClock: Sendable {
    func now() -> TimeInterval
    func sleep(_ seconds: TimeInterval) async throws
}

struct SystemAIClock: AIClock {
    func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }
    func sleep(_ seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }
}

// MARK: - Request / result

enum AIRequestKind: String, Sendable { case nextWord, verifyWord, smartFix }

/// A cache-keyable request. `context` is already reduced to the prompt tail, so two requests that would produce
/// the same prompt are equal. For `.verifyWord` `prefix` is the word; for `.smartFix` it is the sentence.
struct AIRequest: Hashable, Sendable {
    let kind: AIRequestKind
    let context: String
    let prefix: String
    let hint: AIFieldHint

    init(kind: AIRequestKind, context: String, prefix: String = "", hint: AIFieldHint = .general) {
        self.kind = kind
        self.context = AIPrompt.tail(context)
        self.prefix = prefix
        self.hint = hint
    }
}

struct AIResult: Equatable, Sendable {
    let request: AIRequest
    /// next word: up to 3 candidates; verify: [corrected word]; smartFix: [corrected sentence]. Raw model output, unfiltered.
    let candidates: [String]
    /// false for streamed partial snapshots.
    let isFinal: Bool
    let fromCache: Bool
    let latencyMs: Double
}

/// The model call. `partial` may be called with the candidates parsed so far (streaming); it must be safe to ignore.
typealias AIBackend = @Sendable (AIRequest, @escaping @Sendable ([String]) -> Void) async throws -> [String]

// MARK: - LRU cache

struct LRUCache<Key: Hashable, Value> {
    let capacity: Int
    private var storage: [Key: Value] = [:]
    private var order: [Key] = []   // least recently used first; capacities are tiny so O(n) is fine

    init(capacity: Int) { self.capacity = max(1, capacity) }

    var count: Int { storage.count }

    mutating func get(_ key: Key) -> Value? {
        guard let v = storage[key] else { return nil }
        touch(key)
        return v
    }

    mutating func put(_ key: Key, _ value: Value) {
        storage[key] = value
        touch(key)
        while order.count > capacity { storage[order.removeFirst()] = nil }
    }

    mutating func removeAll() { storage.removeAll(); order.removeAll() }

    private mutating func touch(_ key: Key) {
        if let i = order.firstIndex(of: key) { order.remove(at: i) }
        order.append(key)
    }
}

// MARK: - Scheduler

/// Keeps the Apple model from ever getting in the way of typing.
///  - single in-flight request; a newer request cancels the older one (and a result for text that has since
///    changed is dropped, see `stillValid` and `invalidate()`);
///  - smart triggers: word boundary = short delay, mid-word = idle delay, so keystrokes inside a word just
///    reschedule the timer instead of hitting the model;
///  - LRU cache keyed by (kind, context tail, prefix, hint): repeated contexts answer synchronously;
///  - minimum spacing between model calls, exponential backoff after failures (longer for rate limiting);
///  - honours an external gate (settings + router circuit breaker + availability) before every call.
/// All logic is main-actor and clock-injected; the model itself is an injected `backend` closure.
@MainActor
final class AIScheduler {
    struct Config {
        var wordBoundaryDelay: TimeInterval = 0.04
        var idleDelay: TimeInterval = 0.30
        var sentenceEndDelay: TimeInterval = 0.20
        var pauseDelay: TimeInterval = 0.90
        /// Minimum gap between the starts of two model calls.
        var minInterval: TimeInterval = 0.12
        /// Per-call timeout; the first call after launch gets the longer `coldTimeout` (model load).
        var timeout: TimeInterval = 2.5
        var coldTimeout: TimeInterval = 6
        var cacheCapacity = 64
        var backoffBase: TimeInterval = 1
        var backoffMax: TimeInterval = 60
        var rateLimitBackoff: TimeInterval = 10

        func delay(for trigger: AITrigger) -> TimeInterval {
            switch trigger {
            case .wordBoundary: return wordBoundaryDelay
            case .idle: return idleDelay
            case .sentenceEnd: return sentenceEndDelay
            case .pause: return pauseDelay
            }
        }
    }

    enum Disposition: Equatable {
        case scheduled
        case cacheHit
        case disabled
        case backingOff(until: TimeInterval)
    }

    let config: Config
    let status: AIStatus
    private let clock: AIClock
    private let backend: AIBackend
    private let gate: @MainActor () -> Bool
    private let onSuccess: @MainActor (Double) -> Void
    private let onFailure: @MainActor (Error) -> Void

    private var cache: LRUCache<AIRequest, [String]>
    private var task: Task<Void, Never>?
    private(set) var generation = 0
    private(set) var consecutiveFailures = 0
    private(set) var backoffUntil: TimeInterval = 0
    private var lastStart: TimeInterval = -.infinity
    private var hasSucceeded = false

    // Counters (also exposed through `status`) for tests and diagnostics.
    private(set) var startedCount = 0
    private(set) var cacheHitCount = 0
    private(set) var staleDropCount = 0

    init(config: Config = Config(), clock: AIClock = SystemAIClock(), status: AIStatus = AIStatus(),
         gate: @escaping @MainActor () -> Bool = { true },
         onSuccess: @escaping @MainActor (Double) -> Void = { _ in },
         onFailure: @escaping @MainActor (Error) -> Void = { _ in },
         backend: @escaping AIBackend) {
        self.config = config
        self.clock = clock
        self.status = status
        self.gate = gate
        self.onSuccess = onSuccess
        self.onFailure = onFailure
        self.backend = backend
        self.cache = LRUCache(capacity: config.cacheCapacity)
    }

    var isBusy: Bool { task != nil }

    /// Cancels any pending/in-flight request and makes sure its result can no longer be delivered.
    /// Call when the text changed in a way that does not start a new request (cursor moved, field switched).
    func invalidate() {
        generation += 1
        task?.cancel()
        task = nil
    }

    func clearCache() { cache.removeAll() }

    /// Requests model output. `deliver` runs on the main actor, possibly several times (streaming partials with
    /// `isFinal == false`, then one final) and only while the request is still the newest and `stillValid()` holds.
    /// A cache hit is delivered synchronously, before this method returns.
    @discardableResult
    func request(_ req: AIRequest, trigger: AITrigger,
                 stillValid: @escaping @MainActor () -> Bool = { true },
                 deliver: @escaping @MainActor (AIResult) -> Void) -> Disposition {
        invalidate()
        guard req.hint.wantsAI, gate() else { return .disabled }
        if let hit = cache.get(req) {
            cacheHitCount += 1
            status.recordCacheHit()
            deliver(AIResult(request: req, candidates: hit, isFinal: true, fromCache: true, latencyMs: 0))
            return .cacheHit
        }
        if clock.now() < backoffUntil { return .backingOff(until: backoffUntil) }
        let gen = generation
        task = Task { [weak self] in
            await self?.run(req, trigger: trigger, generation: gen, stillValid: stillValid, deliver: deliver)
        }
        return .scheduled
    }

    // MARK: Internals

    private final class RunState { var done = false }

    private func run(_ req: AIRequest, trigger: AITrigger, generation gen: Int,
                     stillValid: @escaping @MainActor () -> Bool,
                     deliver: @escaping @MainActor (AIResult) -> Void) async {
        // 1. Debounce, honouring the minimum spacing between model calls.
        let wait = max(config.delay(for: trigger), lastStart + config.minInterval - clock.now())
        if wait > 0 {
            do { try await clock.sleep(wait) } catch { return }
        }
        guard gen == generation, !Task.isCancelled else { return }
        guard gate() else { return }
        guard stillValid() else { noteStale(); return }

        // 2. Call the model with a timeout.
        lastStart = clock.now()
        startedCount += 1
        let started = clock.now()
        let timeout = hasSucceeded ? config.timeout : config.coldTimeout
        let state = RunState()
        let onPartial: @Sendable ([String]) -> Void = { [weak self] partial in
            Task { @MainActor [weak self] in
                guard let self, !state.done, gen == self.generation, !partial.isEmpty, stillValid() else { return }
                deliver(AIResult(request: req, candidates: partial, isFinal: false, fromCache: false,
                                 latencyMs: (self.clock.now() - started) * 1000))
            }
        }
        let backend = self.backend, clock = self.clock
        do {
            let result: [String] = try await withThrowingTaskGroup(of: [String].self) { group in
                group.addTask { try await backend(req, onPartial) }
                group.addTask {
                    try await clock.sleep(timeout)
                    throw AIError.timedOut
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw AIError.timedOut }
                return first
            }
            state.done = true
            let latency = (clock.now() - started) * 1000
            hasSucceeded = true
            consecutiveFailures = 0
            status.recordSuccess(latencyMs: latency)
            onSuccess(latency)
            if !result.isEmpty { cache.put(req, result) }   // valid for its key even if the text has moved on
            guard gen == generation, stillValid() else { noteStale(); return }
            task = nil
            deliver(AIResult(request: req, candidates: result, isFinal: true, fromCache: false, latencyMs: latency))
        } catch {
            state.done = true
            if error is CancellationError || Task.isCancelled || gen != generation { return }
            if case AIError.benign = error { task = nil; return }
            task = nil
            noteFailure(error)
        }
    }

    private func noteStale() {
        staleDropCount += 1
        status.recordStaleDrop()
    }

    private func noteFailure(_ error: Error) {
        consecutiveFailures += 1
        var delay = min(config.backoffMax, config.backoffBase * pow(2, Double(consecutiveFailures - 1)))
        if case AIError.rateLimited = error { delay = max(delay, config.rateLimitBackoff) }
        backoffUntil = clock.now() + delay
        status.recordFailure(error)
        onFailure(error)
    }
}
