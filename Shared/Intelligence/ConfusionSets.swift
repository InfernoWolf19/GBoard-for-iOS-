import Foundation

/// Words that are commonly typed in place of one another (real-word errors) and apostrophe-less contractions.
/// Mirrors `tools/lm/confusions.py` (which was used to tune the thresholds against held-out text).
enum ConfusionSets {
    static let groups: [[String]] = [
        ["their", "there", "they're"], ["your", "you're"], ["its", "it's"], ["to", "too", "two"],
        ["then", "than"], ["from", "form"], ["of", "off"], ["were", "where", "we're"], ["loose", "lose"],
        ["affect", "effect"], ["whose", "who's"], ["accept", "except"], ["quiet", "quite"],
        ["weather", "whether"], ["breath", "breathe"], ["advice", "advise"], ["principal", "principle"],
        ["hear", "here"], ["new", "knew"], ["lets", "let's"], ["ill", "i'll"], ["wont", "won't"],
        ["by", "buy"], ["no", "know"], ["pass", "past"], ["whole", "hole"],
    ]

    static let groupOf: [String: [String]] = {
        var map: [String: [String]] = [:]
        for g in groups { for w in g { map[w] = g } }
        return map
    }()

    /// Evidence thresholds (log10 units) a confusable alternative must beat the typed word by.
    /// With only left context the evidence is weaker, so the bar is higher.
    static func margins(for level: AutocorrectLevel) -> (leftOnly: Double, withRight: Double) {
        level == .aggressive ? (2.0, 1.2) : (3.0, 2.0)
    }

    /// Unambiguous missing-apostrophe contractions. Values are the exact replacement (capitalisation of "I" is part of it).
    static let contractions: [String: String] = [
        "dont": "don't", "doesnt": "doesn't", "didnt": "didn't", "cant": "can't", "isnt": "isn't", "wasnt": "wasn't",
        "arent": "aren't", "couldnt": "couldn't", "shouldnt": "shouldn't", "wouldnt": "wouldn't", "havent": "haven't",
        "hasnt": "hasn't", "hadnt": "hadn't", "werent": "weren't", "im": "I'm", "ive": "I've", "youre": "you're",
        "theyre": "they're", "thats": "that's", "whats": "what's", "theres": "there's", "hes": "he's", "shes": "she's",
        "youve": "you've", "youll": "you'll", "theyll": "they'll",
    ]
}
