import UIKit

struct GlideCandidate: Equatable {
    var word: String
    /// Mean distance between the user's path and the word's ideal path, in key widths (lower is better).
    var shape: Double
    /// Final ranking score (lower is better): shape minus a language-model bonus.
    var score: Double
}

/// Source of real words for a gesture. The decoder asks for words that could match a set of letter sequences.
protocol GlideLexicon {
    /// - Parameters:
    ///   - sequence: letters the finger swept over, in order (noisy: includes keys it merely crossed).
    ///   - variants: the sequence with 0-2 intermediate letters removed.
    func candidateWords(first: Character, last: Character, sequence: [Character], variants: [String]) -> [String]
}

/// Finds words for a gesture by enumerating the lexicon by prefix (a swipe starts with the first letter and then
/// moves through the keys of the next letters), plus typo-style guesses and the user's own words. The decoder then
/// ranks everything by how well its ideal path matches the finger's path.
struct SpellGlideLexicon: GlideLexicon {
    let spell: SpellSource
    let user: UserLanguageModel
    /// The bundled vocabulary: every word with matching first/last letters is a candidate (the decoder ranks by shape).
    var model: NgramModel?
    var maxPrefixDepth = 3

    func candidateWords(first: Character, last: Character, sequence: [Character], variants: [String]) -> [String] {
        var out = Set<String>()
        // 0. The whole bundled vocabulary for this first/last letter pair. A finger crosses many keys between the
        //    true letters, so the intermediate letters of the swept sequence cannot be trusted to enumerate words.
        if let model { for w in model.words(first: first, last: last) { out.insert(w) } }
        // 1. Prefix enumeration: first letter + each plausible second letter (and 3-letter prefixes).
        var prefixes = Set<String>()
        let early = Array(sequence.dropFirst().prefix(4))
        for second in early {
            prefixes.insert(String([first, second]))
            if maxPrefixDepth >= 3 {
                for third in early where third != second { prefixes.insert(String([first, second, third])) }
            }
        }
        prefixes.insert(String(first))
        for p in prefixes {
            for w in spell.completions(for: p) where w.lowercased().last == last { out.insert(w) }
        }
        // 2. Typo-style guesses for the cleaned-up sequences.
        for v in variants {
            if v.count > 1, !spell.isMisspelled(v) { out.insert(v) }
            for g in spell.guesses(for: v).prefix(8) { out.insert(g) }
        }
        // 3. The user's own vocabulary and the built-in common words.
        for w in user.words(withPrefix: String(first), limit: 80) { out.insert(w) }
        for w in SeedLanguageData.commonWords where w.first == first && w.last == last { out.insert(w) }
        return Array(out)
    }
}

/// Shape-writing decoder (after SHARK2 / word-gesture keyboards): the touch path is resampled by arc length
/// and compared, point by point, with each candidate word's ideal path through its key centres.
enum GlideDecoder {
    static let sampleCount = 32

    static func resample(_ points: [CGPoint], count: Int = sampleCount) -> [CGPoint] {
        guard let first = points.first else { return [] }
        guard points.count > 1 else { return Array(repeating: first, count: count) }
        var lengths: [CGFloat] = [0]
        for i in 1..<points.count {
            lengths.append(lengths[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y))
        }
        let total = lengths[lengths.count - 1]
        guard total > 0 else { return Array(repeating: first, count: count) }
        var out: [CGPoint] = []
        var seg = 1
        for k in 0..<count {
            let target = total * CGFloat(k) / CGFloat(count - 1)
            while seg < points.count - 1 && lengths[seg] < target { seg += 1 }
            let l0 = lengths[seg - 1], l1 = lengths[seg]
            let t = l1 > l0 ? (target - l0) / (l1 - l0) : 0
            let p0 = points[seg - 1], p1 = points[seg]
            out.append(CGPoint(x: p0.x + (p1.x - p0.x) * t, y: p0.y + (p1.y - p0.y) * t))
        }
        return out
    }

    /// Letters the path passes over (nearest key), with repeats collapsed. Intermediate letters need
    /// at least two samples so brief grazing of a key doesn't count; first and last always count.
    static func keySequence(path: [CGPoint], centers: [String: CGPoint]) -> [Character] {
        guard !path.isEmpty, !centers.isEmpty else { return [] }
        let samples = resample(path, count: 64)
        func nearest(_ p: CGPoint) -> Character? {
            centers.min { hypot($0.value.x - p.x, $0.value.y - p.y) < hypot($1.value.x - p.x, $1.value.y - p.y) }?.key.first
        }
        var runs: [(Character, Int)] = []
        for p in samples {
            guard let c = nearest(p) else { continue }
            if let last = runs.last, last.0 == c { runs[runs.count - 1].1 += 1 } else { runs.append((c, 1)) }
        }
        var letters: [Character] = []
        for (i, run) in runs.enumerated() {
            if i == 0 || i == runs.count - 1 || run.1 >= 2 { letters.append(run.0) }
        }
        // Collapse repeats created by dropping noisy runs.
        var collapsed: [Character] = []
        for c in letters where collapsed.last != c { collapsed.append(c) }
        return collapsed
    }

    /// Letter sequences to look words up with: the sequence itself, then versions with 1-2 intermediate letters removed.
    static func variants(from sequence: [Character], limit: Int = 40) -> [String] {
        guard sequence.count > 1 else { return [String(sequence)] }
        var out = [String(sequence)]
        var seen = Set(out)
        func add(_ chars: [Character]) {
            let s = String(chars)
            if out.count < limit, seen.insert(s).inserted { out.append(s) }
        }
        let inner = Array(1..<max(1, sequence.count - 1))
        for i in inner {
            var c = sequence; c.remove(at: i); add(c)
        }
        for (a, i) in inner.enumerated() {
            for j in inner[(a + 1)...] {
                var c = sequence; c.remove(at: j); c.remove(at: i); add(c)
            }
        }
        return out
    }

    static func idealPath(for word: String, centers: [String: CGPoint]) -> [CGPoint]? {
        var points: [CGPoint] = []
        var last: Character?
        for ch in word.lowercased() where ch.isLetter {
            guard let c = centers[String(ch)] else { return nil }
            if ch != last { points.append(c) }
            last = ch
        }
        guard !points.isEmpty else { return nil }
        if points.count == 1 { points.append(points[0]) }
        return points
    }

    static func shapeDistance(user: [CGPoint], ideal: [CGPoint], keyWidth: CGFloat) -> Double {
        guard user.count == ideal.count, !user.isEmpty, keyWidth > 0 else { return .infinity }
        var sum: CGFloat = 0
        for (u, i) in zip(user, ideal) { sum += hypot(u.x - i.x, u.y - i.y) }
        return Double(sum / CGFloat(user.count) / keyWidth)
    }

    /// Best matching words for a gesture, best first.
    /// - Parameter prior: language-model bonus for a word (higher = likelier); weighted lightly against shape.
    static func decode(path: [CGPoint], centers: [String: CGPoint], keyWidth: CGFloat,
                       lexicon: GlideLexicon, prior: (String) -> Double = { _ in 0 },
                       priorWeight: Double = 0.25,
                       limit: Int = 3, maxShape: Double = 2.2) -> [GlideCandidate] {
        let sequence = keySequence(path: path, centers: centers)
        guard let first = sequence.first, let last = sequence.last, keyWidth > 0 else { return [] }
        let userPts = resample(path)
        let words = lexicon.candidateWords(first: first, last: last, sequence: sequence, variants: variants(from: sequence))
        var seen = Set<String>()
        var out: [GlideCandidate] = []
        for w in words {
            let lower = w.lowercased()
            guard seen.insert(lower).inserted,
                  lower.allSatisfy({ $0.isLetter || $0 == "'" }),
                  lower.first == first, lower.filter({ $0 != "'" }).last == last,
                  let ideal = idealPath(for: lower, centers: centers) else { continue }
            let shape = shapeDistance(user: userPts, ideal: resample(ideal), keyWidth: keyWidth)
            guard shape <= maxShape else { continue }
            out.append(GlideCandidate(word: lower, shape: shape, score: shape - priorWeight * prior(lower)))
        }
        return Array(out.sorted { $0.score < $1.score }.prefix(limit))
    }
}
