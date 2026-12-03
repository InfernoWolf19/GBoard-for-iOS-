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

    init(local: LocalEngine) { self.local = local }

    var aiEnabledBySettings: Bool { settings.aiMode == .auto }

    var aiUsable: Bool {
        aiEnabledBySettings && Date() >= disabledUntil && AppleIntelligence.availability == .available
    }

    // MARK: - Failure tracking

    func recordSuccess() { consecutiveFailures = 0; lastError = nil }

    func recordFailure(_ error: Error, now: Date = Date()) {
        lastError = "\(error)"
        consecutiveFailures += 1
        if consecutiveFailures >= Self.failureLimit {
            disabledUntil = now.addingTimeInterval(Self.cooldown)
            consecutiveFailures = 0
        }
    }

    // MARK: - Tier 1 calls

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

    static func isPlainWord(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 24 && s.allSatisfy { $0.isLetter || $0 == "'" }
    }

    static func merge(ai: [String], local: [String], prefix: String, limit: Int) -> [String] {
        let pre = prefix.lowercased()
        let cleanedAI = ai.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { isPlainWord($0) && (pre.isEmpty || $0.lowercased().hasPrefix(pre)) }
            .map { prefix.isEmpty ? $0 : TypingLogic.matchCase(of: prefix, for: $0) }
        var seen = Set<String>()
        return Array((cleanedAI + local).filter { seen.insert($0.lowercased()).inserted }.prefix(limit))
    }
}
