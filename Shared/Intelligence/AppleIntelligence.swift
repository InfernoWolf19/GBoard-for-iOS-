import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum AIAvailability: Equatable {
    case available
    case unavailable(String)
    case unsupportedOS
}

enum AIError: Error, Equatable {
    case unavailable
    case timedOut
    case failed(String)
    /// The system asked us to slow down (GenerationError.rateLimited).
    case rateLimited
    /// Not a health problem: the model declined this particular input (guardrail, unsupported language,
    /// context overflow, concurrent request). No result, but it must not trip the circuit breaker.
    case benign(String)
}

enum RewriteStyle: String, CaseIterable, Identifiable {
    case fix, casual, formal, friendly, shorter
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fix: return "Fix spelling & grammar"
        case .casual: return "Make casual"
        case .formal: return "Make formal"
        case .friendly: return "Make friendlier"
        case .shorter: return "Make shorter"
        }
    }
    var instruction: String {
        switch self {
        case .fix: return "Correct spelling, grammar and punctuation. Keep the wording, tone and meaning. Do not add or remove ideas."
        case .casual: return "Rewrite in a relaxed, casual, conversational tone. Keep the meaning."
        case .formal: return "Rewrite in a polished, formal, professional tone. Keep the meaning."
        case .friendly: return "Rewrite in a warm, friendly, positive tone. Keep the meaning."
        case .shorter: return "Rewrite to be as short and clear as possible. Keep the meaning."
        }
    }
}

#if canImport(FoundationModels)
/// Keeps ONE spare, already-prewarmed session per task kind. Each request consumes the spare (so the transcript never
/// grows and no request ever sees a previous prompt) and a new spare is prepared afterwards.
/// Why not one long-lived session: every turn is appended to the transcript, so prompts get slower and eventually hit
/// the 4096-token window, and old text would bias unrelated predictions. Why prewarm per instance: Apple engineers
/// say prewarm benefits only the session instance it is called on (developer forums thread 844222), so the spare
/// is the instance we prewarm, with `promptPrefix` = the fixed start of the prompt.
@available(iOS 26.0, *)
final class WarmSessionPool: @unchecked Sendable {
    enum Kind: Hashable { case nextWord, verify, smartFix }
    static let shared = WarmSessionPool()
    private let lock = NSLock()
    private var spare: [Kind: LanguageModelSession] = [:]

    private func make(_ kind: Kind) -> LanguageModelSession {
        switch kind {
        case .nextWord: return LanguageModelSession(instructions: Instructions(AIPrompt.nextWordInstructions))
        case .verify: return LanguageModelSession(instructions: Instructions(AIPrompt.verifyInstructions))
        case .smartFix:
            let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
            return LanguageModelSession(model: model, instructions: Instructions(AIPrompt.smartFixInstructions))
        }
    }

    func take(_ kind: Kind) -> LanguageModelSession {
        lock.lock(); let s = spare.removeValue(forKey: kind); lock.unlock()
        return s ?? make(kind)
    }

    /// Prepares (and prewarms) a spare if there is none. Cheap when one already exists.
    func refill(_ kind: Kind) {
        guard SystemLanguageModel.default.isAvailable else { return }
        lock.lock()
        if spare[kind] != nil { lock.unlock(); return }
        let s = make(kind)
        spare[kind] = s
        lock.unlock()
        switch kind {
        case .nextWord: s.prewarm(promptPrefix: Prompt(AIPrompt.nextWordPromptPrefix))
        case .verify: s.prewarm(promptPrefix: Prompt("Text before: "))
        case .smartFix: s.prewarm(promptPrefix: Prompt("Sentence to fix: "))
        }
    }
}

@available(iOS 26.0, *)
extension AppleIntelligence {
    /// Maps FoundationModels errors onto our own, separating "model unhealthy" from "model declined this input".
    static func mapError(_ error: Error) -> Error {
        guard let e = error as? LanguageModelSession.GenerationError else { return error }
        switch e {
        case .rateLimited: return AIError.rateLimited
        case .guardrailViolation, .refusal, .unsupportedLanguageOrLocale, .unsupportedGuide,
             .decodingFailure, .exceededContextWindowSize, .concurrentRequests:
            return AIError.benign("\(e)")
        default: return AIError.failed("\(e)")
        }
    }
}
#endif

/// Thin wrapper over Apple's on-device model (FoundationModels, iOS 26+).
/// Speed design (sources: Apple prewarm docs/forums, interface of the iOS 26 SDK):
///  - plain-text output instead of guided generation (no schema to compile/encode per call, and tokens stream);
///  - greedy sampling and a tiny `maximumResponseTokens` (about 20 for next words);
///  - fixed, byte-identical instructions + `prewarm(promptPrefix:)` on a spare session (see `WarmSessionPool`);
///  - prompts capped at ~300 characters of context.
/// Every call is stateless; timeouts/cancellation/staleness are handled by `AIScheduler`.
enum AppleIntelligence {
    static var availability: AIAvailability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .available
            case .unavailable(let reason): return .unavailable("\(reason)")
            @unknown default: return .unavailable("unknown")
            }
        }
        #endif
        return .unsupportedOS
    }

    /// Call when the keyboard appears: loads the model and prepares prewarmed sessions with the fixed prompt prefixes.
    static func prewarm() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            WarmSessionPool.shared.refill(.nextWord)
            WarmSessionPool.shared.refill(.verify)
        }
        #endif
    }

    /// The model call used by `AIScheduler`.
    static let backend: AIBackend = { req, partial in
        switch req.kind {
        case .nextWord:
            return try await nextWordsStreaming(context: req.context, prefix: req.prefix, hint: req.hint, onPartial: partial)
        case .verifyWord:
            return [try await verify(word: req.prefix, context: req.context)]
        case .smartFix:
            return [try await smartFix(sentence: req.prefix, context: req.context)]
        }
    }

    /// Context-aware next-word / completion suggestions (non-streaming convenience; 2.5 s timeout).
    static func nextWords(context: String, prefix: String) async throws -> [String] {
        try await withTimeout(2.5) {
            try await nextWordsStreaming(context: context, prefix: prefix, hint: .general, onPartial: { _ in })
        }
    }

    /// Up to three candidates. `onPartial` receives the candidates confirmed so far while the model is still
    /// generating, so the first suggestion can appear before the last one is finished.
    static func nextWordsStreaming(context: String, prefix: String, hint: AIFieldHint,
                                   onPartial: @escaping @Sendable ([String]) -> Void) async throws -> [String] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else { throw AIError.unavailable }
            let pool = WarmSessionPool.shared
            let session = pool.take(.nextWord)
            defer { pool.refill(.nextWord) }
            let prompt = AIPrompt.nextWordPrompt(context: context, prefix: prefix, hint: hint)
            let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: 20)
            do {
                var raw = ""
                var last: [String] = []
                for try await snapshot in session.streamResponse(to: Prompt(prompt), options: options) {
                    raw = snapshot.content
                    let c = AIPrompt.candidates(from: raw, prefix: prefix, isFinal: false)
                    if !c.isEmpty, c != last { last = c; onPartial(c) }
                }
                return AIPrompt.candidates(from: raw, prefix: prefix, isFinal: true)
            } catch {
                throw mapError(error)
            }
        }
        #endif
        throw AIError.unavailable
    }

    /// Checks one just-typed word against its context (catches real-word errors like their/there).
    /// Returns the word unchanged when it looks right.
    static func verify(word: String, context: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else { throw AIError.unavailable }
            let pool = WarmSessionPool.shared
            let session = pool.take(.verify)
            defer { pool.refill(.verify) }
            let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: 12)
            do {
                let response = try await session.respond(to: Prompt(AIPrompt.verifyPrompt(word: word, context: context)), options: options)
                let first = AIPrompt.cleanSentence(response.content)
                let w = first.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”.,!?;: "))
                return IntelligenceRouter.isPlainWord(w) ? w : word
            } catch {
                throw mapError(error)
            }
        }
        #endif
        throw AIError.unavailable
    }

    /// Proofreads one sentence and returns the corrected sentence (feed it to `SmartFix.plan`).
    static func smartFix(sentence: String, context: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else { throw AIError.unavailable }
            let pool = WarmSessionPool.shared
            let session = pool.take(.smartFix)
            defer { pool.refill(.smartFix) }
            let earlier = context.isEmpty ? "" : "Earlier text: \(AIPrompt.tail(context, maxChars: 160))\n"
            let prompt = "\(earlier)Sentence to fix: \(sentence)"
            let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: AIPrompt.maxTokens(forSentence: sentence))
            do {
                let response = try await session.respond(to: Prompt(prompt), options: options)
                return AIPrompt.cleanSentence(response.content)
            } catch {
                throw mapError(error)
            }
        }
        #endif
        throw AIError.unavailable
    }

    /// Rewrites a piece of the user's own text in the requested style.
    static func rewrite(_ text: String, style: RewriteStyle) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else { throw AIError.unavailable }
            let instructions = """
            You edit text the user wrote. \(style.instruction) Reply with ONLY the edited text: \
            no quotes, no preface, no explanation. Keep the same language.
            """
            return try await withTimeout(8) {
                let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
                let session = LanguageModelSession(model: model, instructions: Instructions(instructions))
                do {
                    let response = try await session.respond(to: Prompt(text), options: GenerationOptions(temperature: 0.3))
                    return response.content
                } catch {
                    throw mapError(error)
                }
            }
        }
        #endif
        throw AIError.unavailable
    }
}

/// Runs `operation` but gives up after `seconds`.
func withTimeout<T: Sendable>(_ seconds: Double, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw AIError.timedOut
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw AIError.timedOut }
        return first
    }
}
