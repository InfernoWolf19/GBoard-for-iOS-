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
@available(iOS 26.0, *)
@Generable
struct NextWordsOutput {
    @Guide(description: "Up to three likely next words, most likely first. Single words only, no punctuation.")
    var words: [String]
}

@available(iOS 26.0, *)
@Generable
struct WordCheckOutput {
    @Guide(description: "The corrected word, or the original word exactly as given if it is already correct.")
    var word: String
}
#endif

/// Thin wrapper over Apple's on-device model (FoundationModels, iOS 26+). Every call is stateless
/// (fresh session) so the 4096-token context window can never fill up, and every call has a timeout.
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

    /// Loads the model ahead of the first request (Apple recommends this to cut first-response latency).
    static func prewarm() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            LanguageModelSession(instructions: Instructions("Predict text.")).prewarm()
        }
        #endif
    }

    /// Context-aware next-word / completion suggestions.
    static func nextWords(context: String, prefix: String) async throws -> [String] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else { throw AIError.unavailable }
            let instructions = """
            You are the prediction engine of a phone keyboard. Given the text typed so far, output the \
            three most likely next words. If a partial word is given, every suggestion must complete that partial word.
            """
            let prompt = prefix.isEmpty
                ? "Text so far: \(context)\nNext word:"
                : "Text so far: \(context)\nPartial word being typed: \(prefix)"
            return try await withTimeout(1.5) {
                let session = LanguageModelSession(instructions: Instructions(instructions))
                let response = try await session.respond(
                    to: Prompt(prompt), generating: NextWordsOutput.self,
                    options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 40))
                return response.content.words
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
            let instructions = """
            You fix typos on a phone keyboard. You are given the text before a word and the word itself. \
            Return a different word ONLY if the word is clearly a typo or the wrong word for this context \
            (for example their/there/they're, your/you're, its/it's, form/from). Never change names, slang, \
            abbreviations or intentional wording. Otherwise return the word exactly as given.
            """
            let prompt = "Text before: \(context)\nWord to check: \(word)"
            return try await withTimeout(1.5) {
                let session = LanguageModelSession(instructions: Instructions(instructions))
                let response = try await session.respond(
                    to: Prompt(prompt), generating: WordCheckOutput.self,
                    options: GenerationOptions(temperature: 0, maximumResponseTokens: 20))
                return response.content.word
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
                let response = try await session.respond(
                    to: Prompt(text), options: GenerationOptions(temperature: 0.3))
                return response.content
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
