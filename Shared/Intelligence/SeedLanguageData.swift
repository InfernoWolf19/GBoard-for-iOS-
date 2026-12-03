import Foundation

/// A small built-in prior so the engine is useful before it has learned anything from the user.
enum SeedLanguageData {
    /// Common English words, most frequent first.
    static let commonWords: [String] = [
        "the", "be", "to", "of", "and", "a", "in", "that", "have", "i", "it", "for", "not", "on", "with", "he", "as",
        "you", "do", "at", "this", "but", "his", "by", "from", "they", "we", "say", "her", "she", "or", "an", "will",
        "my", "one", "all", "would", "there", "their", "what", "so", "up", "out", "if", "about", "who", "get", "which",
        "go", "me", "when", "make", "can", "like", "time", "no", "just", "him", "know", "take", "people", "into",
        "year", "your", "good", "some", "could", "them", "see", "other", "than", "then", "now", "look", "only",
        "come", "its", "over", "think", "also", "back", "after", "use", "two", "how", "our", "work", "first", "well",
        "way", "even", "new", "want", "because", "any", "these", "give", "day", "most", "us", "is", "are", "was",
        "were", "been", "has", "had", "did", "does", "am", "thanks", "thank", "please", "yes", "hello", "hi", "okay",
        "ok", "sorry", "love", "great", "right", "going", "really", "here", "where", "why", "need", "much", "more",
        "very", "still", "should", "home", "today", "tomorrow", "tonight", "night", "morning", "later", "soon",
        "maybe", "sure", "again", "always", "never", "something", "nothing", "everything", "someone", "friend",
        "family", "money", "phone", "call", "text", "message", "meet", "dinner", "lunch", "tell", "ask", "feel",
        "help", "try", "let", "put", "keep", "leave", "show", "play", "run", "move", "live", "believe", "bring",
        "happen", "write", "sit", "stand", "lose", "pay", "hear", "talk", "turn", "start", "might", "many", "those",
        "too", "being", "before", "through", "down", "off", "same", "last", "long", "little", "own", "old", "big",
        "high", "different", "small", "large", "next", "early", "young", "important", "few", "public", "bad",
        "able", "free", "best", "better", "enough", "ready", "late", "busy", "happy", "tired", "hungry", "weekend",
        "tonight", "birthday", "congratulations", "welcome", "awesome", "perfect", "amazing", "beautiful",
    ]

    /// Likely next words after a given (lowercase) word, most likely first.
    static let bigrams: [String: [String]] = [
        "i": ["am", "have", "think", "will", "can", "was", "love", "need", "want", "don't"],
        "i'm": ["not", "going", "sorry", "so", "just", "here", "on"],
        "i'll": ["be", "see", "call", "let", "send"],
        "you": ["are", "can", "have", "know", "should", "want", "too"],
        "thank": ["you"],
        "thanks": ["for", "so", "a"],
        "see": ["you", "what", "if", "the"],
        "how": ["are", "do", "about", "is", "was"],
        "what": ["is", "are", "do", "time", "about", "the"],
        "let": ["me", "us", "know"],
        "let's": ["go", "do", "see", "meet", "talk"],
        "do": ["you", "not", "it", "something"],
        "in": ["the", "a", "my", "this", "order"],
        "on": ["the", "my", "a", "our"],
        "of": ["the", "a", "course", "my"],
        "to": ["the", "be", "do", "see", "get", "go", "a"],
        "it": ["is", "was", "will", "looks", "would"],
        "the": ["best", "same", "first", "most", "other"],
        "a": ["lot", "little", "few", "good", "bit"],
        "good": ["morning", "night", "luck", "evening", "afternoon", "idea"],
        "talk": ["to", "soon", "later"],
        "call": ["me", "you", "back"],
        "be": ["there", "able", "careful", "right", "back"],
        "going": ["to", "home", "out"],
        "want": ["to", "a", "some"],
        "have": ["a", "to", "been", "you", "any"],
        "will": ["be", "you", "do", "see"],
        "can": ["you", "i", "we", "be", "do"],
        "would": ["you", "like", "be", "have", "love"],
        "could": ["you", "be", "not", "have"],
        "don't": ["know", "think", "worry", "forget", "have"],
        "happy": ["birthday", "to", "new"],
        "looking": ["forward", "for", "at"],
        "forward": ["to"],
        "sounds": ["good", "great", "like"],
        "no": ["problem", "worries", "way", "idea"],
    ]

    static let sentenceStarters = ["I", "The", "It", "We", "Thanks"]

    private static let rankIndex: [String: Int] = {
        var map: [String: Int] = [:]
        for (i, w) in commonWords.enumerated() where map[w] == nil { map[w] = i }
        return map
    }()

    /// 0 for unknown words; up to ~4 for the most common.
    static func unigramPrior(_ word: String) -> Double {
        guard let rank = rankIndex[word.lowercased()] else { return 0 }
        return 4.0 - log(Double(rank) + 2) * 0.55
    }

    static func bigramPrior(previous: String, next: String) -> Double {
        guard let list = bigrams[previous.lowercased()], let i = list.firstIndex(of: next.lowercased()) else { return 0 }
        return 2.0 - Double(i) * 0.15
    }
}
