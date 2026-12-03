import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// What kind of text field the user is typing in. Lets the model (and the scheduler) behave sensibly:
/// no predictions in email/URL/username fields, a more casual register in messaging, etc.
enum AIFieldHint: String, CaseIterable, Sendable {
    case general, messaging, email, url, search, name, code, numeric

    /// Fields where model predictions would only be noise.
    var wantsAI: Bool {
        switch self {
        case .general, .messaging, .search: return true
        case .email, .url, .name, .code, .numeric: return false
        }
    }

    /// Short description injected into the prompt (kept tiny on purpose).
    var promptNote: String {
        switch self {
        case .messaging: return "chat message"
        case .search: return "search query"
        default: return ""
        }
    }

    #if canImport(UIKit)
    init(keyboardType: UIKeyboardType?, contentType: UITextContentType?) {
        if let c = contentType {
            if c == .emailAddress { self = .email; return }
            if c == .URL { self = .url; return }
            if c == .username || c == .password || c == .newPassword || c == .oneTimeCode { self = .code; return }
            if c == .name || c == .givenName || c == .familyName || c == .nickname { self = .name; return }
        }
        switch keyboardType {
        case .emailAddress?: self = .email
        case .URL?: self = .url
        case .webSearch?: self = .search
        case .twitter?: self = .messaging
        case .numberPad?, .decimalPad?, .phonePad?, .numbersAndPunctuation?: self = .numeric
        default: self = .general
        }
    }
    #endif
}

/// Pure prompt construction and output parsing for the Apple-model tier. No FoundationModels dependency,
/// so everything here is unit-tested. Instruction strings are `static let` constants: they must stay
/// byte-identical across calls so the system can reuse its prompt-prefix cache (see prewarm in AppleIntelligence).
enum AIPrompt {
    /// Hard budget for context sent to the model (about 75-100 tokens). The window is 4096 tokens, but latency
    /// grows with prompt length, and the last sentence or two is what matters for prediction.
    static let maxContextChars = 300

    static let nextWordInstructions = """
    You are the prediction engine of a phone keyboard. Given the text typed so far, output the three most \
    likely next words, one per line, most likely first. If a partial word is given, every line must complete \
    that partial word. Output only the words: no numbering, punctuation or explanation.
    """

    static let verifyInstructions = """
    You fix typos on a phone keyboard. You are given the text before a word and the word itself. \
    Return a different word ONLY if the word is clearly a typo or the wrong word for this context \
    (for example their/there/they're, your/you're, its/it's, form/from). Never change names, slang, \
    abbreviations or intentional wording. Otherwise return the word exactly as given. Output only the word.
    """

    static let smartFixInstructions = """
    You proofread one sentence typed on a phone. Fix spelling, wrong-word errors, capitalisation and punctuation. \
    Keep the wording, tone, language, names and numbers. Do not add or remove ideas. \
    Output only the corrected sentence, nothing else.
    """

    /// Fixed beginning of the next-word prompt; used as `promptPrefix` when prewarming.
    static let nextWordPromptPrefix = "Text so far: "

    /// Last ~`maxChars` characters of `text`, never starting in the middle of a word.
    static func tail(_ text: String, maxChars: Int = maxContextChars) -> String {
        let trimmedLeading = text.drop(while: { $0 == "\n" })
        guard trimmedLeading.count > maxChars else { return String(trimmedLeading) }
        var s = String(trimmedLeading.suffix(maxChars))
        // If we cut inside a word, drop the partial word (the char before the cut is not whitespace).
        let cutIndex = trimmedLeading.index(trimmedLeading.endIndex, offsetBy: -maxChars)
        let before = trimmedLeading[trimmedLeading.index(before: cutIndex)]
        if !before.isWhitespace, let firstSpace = s.firstIndex(where: { $0.isWhitespace }) {
            s = String(s[s.index(after: firstSpace)...])
        }
        return s
    }

    static func nextWordPrompt(context: String, prefix: String, hint: AIFieldHint) -> String {
        let note = hint.promptNote.isEmpty ? "" : "(\(hint.promptNote)) "
        let ctx = tail(context)
        return prefix.isEmpty
            ? "\(nextWordPromptPrefix)\(note)\(ctx)\nNext word:"
            : "\(nextWordPromptPrefix)\(note)\(ctx)\nPartial word being typed: \(prefix)"
    }

    static func verifyPrompt(word: String, context: String) -> String {
        "Text before: \(tail(context, maxChars: 200))\nWord to check: \(word)"
    }

    /// Output-token cap for a sentence rewrite: roughly the sentence's own length plus slack.
    static func maxTokens(forSentence s: String) -> Int { min(200, s.count / 3 + 24) }

    // MARK: Output parsing

    /// Parses model output into up to `limit` single-word candidates. While streaming (`isFinal == false`) the
    /// last line may be unfinished, so it is dropped until a newline (or the end) confirms it.
    static func candidates(from raw: String, prefix: String, isFinal: Bool, limit: Int = 3) -> [String] {
        var lines = raw.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "," }).map(String.init)
        if !isFinal, !lines.isEmpty { lines.removeLast() }
        let pre = prefix.lowercased()
        var seen = Set<String>()
        var out: [String] = []
        for line in lines {
            var w = line.trimmingCharacters(in: .whitespacesAndNewlines)
            // strip list markers like "1." "1)" "-" "•"
            if let f = w.first, "-•*".contains(f) {
                w.removeFirst()
            } else if let f = w.first, f.isNumber, let n = w.dropFirst().first, n == "." || n == ")" {
                w.removeFirst(2)
            }
            w = w.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”.,!?;: "))
            guard IntelligenceRouter.isPlainWord(w) else { continue }
            if !pre.isEmpty, !w.lowercased().hasPrefix(pre) { continue }
            if seen.insert(w.lowercased()).inserted { out.append(w) }
            if out.count == limit { break }
        }
        return out
    }

    /// Cleans a one-sentence rewrite: strips quotes/preface and keeps the first paragraph.
    static func cleanSentence(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let nl = s.firstIndex(of: "\n") { s = String(s[..<nl]) }
        if s.count >= 2, let f = s.first, let l = s.last, (f == "\"" && l == "\"") || (f == "“" && l == "”") {
            s = String(s.dropFirst().dropLast())
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// When to ask the model, given what was just typed. Keystrokes in the middle of a word never fire immediately.
enum AITrigger: String, CaseIterable, Sendable {
    case wordBoundary   // user just typed a space: next-word prediction is most valuable and unambiguous
    case idle           // user paused mid-word
    case sentenceEnd    // user typed . ! ? : proofread the sentence just finished
    case pause          // long pause: proofread the current sentence

    /// Decides the trigger for the text before the cursor, or nil if only the local engine should answer.
    static func policy(before: String?, prefix: String) -> AITrigger? {
        guard let before, let last = before.last else { return nil }
        if ".!?".contains(last) { return .sentenceEnd }
        if last.isWhitespace || last.isNewline { return .wordBoundary }
        return prefix.count >= 2 ? .idle : nil
    }
}
