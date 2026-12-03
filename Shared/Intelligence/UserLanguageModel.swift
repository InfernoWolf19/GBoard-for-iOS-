import Foundation

/// On-device personal language model: word and word-pair counts learned from what the user types.
/// Stored only in the keyboard's own sandbox container; never transmitted.
final class UserLanguageModel {
    private struct Storage: Codable {
        var unigrams: [String: Int] = [:]
        var bigrams: [String: [String: Int]] = [:]
    }

    private var storage = Storage()
    private let fileURL: URL?
    private var dirty = 0
    static let maxUnigrams = 6000
    static let maxBigramPairs = 20000

    init(fileURL: URL?) {
        self.fileURL = fileURL
        load()
    }

    static func defaultFileURL() -> URL? {
        guard let dir = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true) else { return nil }
        return dir.appendingPathComponent("openboard-learned.json")
    }

    // MARK: - Learning

    static func isLearnable(_ word: String) -> Bool {
        word.count >= 1 && word.count <= 24 && word.allSatisfy { $0.isLetter || $0 == "'" }
    }

    func observe(word: String, previous: String?, weight: Int = 1) {
        let w = word.lowercased()
        guard Self.isLearnable(w) else { return }
        storage.unigrams[w, default: 0] += weight
        if let p = previous?.lowercased(), Self.isLearnable(p) {
            storage.bigrams[p, default: [:]][w, default: 0] += weight
        }
        dirty += 1
        if dirty >= 25 { prune(); save() }
    }

    func observe(text: String) {
        let words = text.split(whereSeparator: { !($0.isLetter || $0 == "'") }).map { String($0) }
        var prev: String?
        for w in words { observe(word: w, previous: prev); prev = w.lowercased() }
    }

    // MARK: - Queries

    func count(of word: String) -> Int { storage.unigrams[word.lowercased()] ?? 0 }

    func knows(_ word: String, minCount: Int = 2) -> Bool { count(of: word) >= minCount }

    /// Raw number of times the user typed `next` right after `previous` (0 if never).
    func bigramCount(previous: String, next: String) -> Int {
        storage.bigrams[previous.lowercased()]?[next.lowercased()] ?? 0
    }

    /// Words the USER has typed after `previous` (no seed data), most used first, optionally starting with `prefix`.
    func learnedNextWords(after previous: String?, prefix: String = "", limit: Int = 5) -> [String] {
        guard let p = previous?.lowercased(), let nexts = storage.bigrams[p] else { return [] }
        let pre = prefix.lowercased()
        return nexts.filter { pre.isEmpty || $0.key.hasPrefix(pre) }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit).map { $0.key }
    }

    func unigramScore(_ word: String) -> Double {
        log(1 + 3 * Double(count(of: word))) * 0.8 + SeedLanguageData.unigramPrior(word)
    }

    func bigramScore(previous: String, next: String) -> Double {
        let c = storage.bigrams[previous.lowercased()]?[next.lowercased()] ?? 0
        return log(1 + 4 * Double(c)) + SeedLanguageData.bigramPrior(previous: previous, next: next)
    }

    /// Words the user (or the seed data) has used after `previous`, optionally starting with `prefix`.
    func nextWords(after previous: String?, prefix: String = "", limit: Int = 3) -> [String] {
        var scored: [String: Double] = [:]
        if let p = previous?.lowercased() {
            for (w, c) in storage.bigrams[p] ?? [:] { scored[w, default: 0] += 1 + log(Double(c)) * 2 }
            for (i, w) in (SeedLanguageData.bigrams[p] ?? []).enumerated() { scored[w, default: 0] += 2 - Double(i) * 0.15 }
        }
        let pre = prefix.lowercased()
        let ranked = scored.filter { pre.isEmpty || $0.key.hasPrefix(pre) }.sorted { $0.value > $1.value }.map { $0.key }
        return Array(ranked.prefix(limit))
    }

    /// Learned words beginning with `prefix`, most used first.
    func words(withPrefix prefix: String, limit: Int = 5) -> [String] {
        let pre = prefix.lowercased()
        guard !pre.isEmpty else { return [] }
        return storage.unigrams.filter { $0.key.hasPrefix(pre) && $0.key != pre && $0.value >= 2 }
            .sorted { $0.value > $1.value }.prefix(limit).map { $0.key }
    }

    // MARK: - Housekeeping

    func prune() {
        if storage.unigrams.count > Self.maxUnigrams {
            storage.unigrams = storage.unigrams.filter { $0.value > 1 }.mapValues { max(1, $0 / 2) }
        }
        var pairs = storage.bigrams.values.reduce(0) { $0 + $1.count }
        if pairs > Self.maxBigramPairs {
            for (p, nexts) in storage.bigrams {
                let kept = nexts.filter { $0.value > 1 }
                storage.bigrams[p] = kept.isEmpty ? nil : kept
            }
            pairs = storage.bigrams.values.reduce(0) { $0 + $1.count }
        }
    }

    var totalWords: Int { storage.unigrams.count }

    func save() {
        guard let url = fileURL else { return }
        prune()
        if let data = try? JSONEncoder().encode(storage) {
            try? data.write(to: url, options: .atomic)
        }
        dirty = 0
    }

    private func load() {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let s = try? JSONDecoder().decode(Storage.self, from: data) else { return }
        storage = s
    }

    func reset() {
        storage = Storage()
        dirty = 0
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
    }
}
