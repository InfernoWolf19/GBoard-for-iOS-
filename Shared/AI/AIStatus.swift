import Foundation

/// Immutable view of the model's health, safe to hand to UI.
struct AIStatusSnapshot: Equatable, Sendable {
    var successes = 0
    var failures = 0
    var lastError: String?
    var recentLatenciesMs: [Double] = []
    var cacheHits = 0
    var staleDrops = 0

    var medianLatencyMs: Double? {
        guard !recentLatenciesMs.isEmpty else { return nil }
        let s = recentLatenciesMs.sorted()
        let mid = s.count / 2
        return s.count % 2 == 1 ? s[mid] : (s[mid - 1] + s[mid]) / 2
    }

    /// 95th percentile (nearest rank) of the recent window.
    var p95LatencyMs: Double? {
        guard !recentLatenciesMs.isEmpty else { return nil }
        let s = recentLatenciesMs.sorted()
        let idx = min(s.count - 1, Int((Double(s.count) * 0.95).rounded(.up)) - 1)
        return s[max(0, idx)]
    }
}

/// Thread-safe per-call instrumentation for the Apple-model tier (written from backend tasks, read by UI).
final class AIStatus: @unchecked Sendable {
    static let windowSize = 20
    private let lock = NSLock()
    private var snap = AIStatusSnapshot()

    func recordSuccess(latencyMs: Double) {
        lock.lock(); defer { lock.unlock() }
        snap.successes += 1
        snap.recentLatenciesMs.append(latencyMs)
        if snap.recentLatenciesMs.count > Self.windowSize { snap.recentLatenciesMs.removeFirst(snap.recentLatenciesMs.count - Self.windowSize) }
    }

    func recordFailure(_ error: Error) {
        lock.lock(); defer { lock.unlock() }
        snap.failures += 1
        snap.lastError = "\(error)"
    }

    func recordCacheHit() { lock.lock(); snap.cacheHits += 1; lock.unlock() }
    func recordStaleDrop() { lock.lock(); snap.staleDrops += 1; lock.unlock() }

    func reset() { lock.lock(); snap = AIStatusSnapshot(); lock.unlock() }

    var snapshot: AIStatusSnapshot { lock.lock(); defer { lock.unlock() }; return snap }

    /// e.g. "Apple model: available, median 420 ms, last error none"
    func summary(availability: AIAvailability) -> String {
        let s = snapshot
        let avail: String
        switch availability {
        case .available: avail = "available"
        case .unavailable(let why): avail = "unavailable (\(why))"
        case .unsupportedOS: avail = "needs iOS 26"
        }
        let median = s.medianLatencyMs.map { "median \(Int($0.rounded())) ms" } ?? "no calls yet"
        return "Apple model: \(avail), \(median), last error \(s.lastError ?? "none")"
    }
}
