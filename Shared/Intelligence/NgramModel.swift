import Foundation

/// Read-only, memory-mapped n-gram language model (format written by `tools/lm/build_model.py`, see `tools/lm/lmformat.py`).
///
/// * Word ids are the lexicographic (UTF-8 byte order) index of the word, so "all words starting with x" is a contiguous id range.
///   Id 0 is the sentence-start marker `<s>`.
/// * Probabilities are quantised log10 values (one byte). Scoring uses stupid backoff (0.4 per backoff step) down to a
///   Kneser-Ney style continuation unigram.
/// * Nothing is parsed or copied at load time: the file is mapped and every query does binary searches over the mapped bytes.
final class NgramModel {
    static let resourceName = "openboard-en"
    static let resourceExtension = "oblm"
    static let sentenceStart = "<s>"
    static let supportedVersion: UInt32 = 1
    static let headerSize = 128
    /// log10 of the stupid-backoff multiplier (0.4).
    static let backoffLog10 = log10(0.4)
    /// log10 probability assigned to words the model has never seen.
    static let unknownLogProb = -7.5

    /// The bundled model of the current bundle (keyboard extension, app, or test bundle), or nil when the file is absent.
    static let shared: NgramModel? = {
        let candidates = [Bundle(for: NgramModel.self), Bundle.main]
        for bundle in candidates {
            if let url = bundle.url(forResource: resourceName, withExtension: resourceExtension),
               let model = NgramModel(contentsOf: url) {
                return model
            }
        }
        return nil
    }()

    // MARK: - Layout

    private struct Layout {
        var vocab = 0, bigramEntries = 0, triContexts = 0, triEntries = 0
        var quant = 30.0
        var totalTokens = 0
        var wordOffsets = 0, wordBytes = 0, uni = 0, cont = 0, bigIdx = 0, bigEnt = 0
        var triKeys = 0, triIdx = 0, triEnt = 0
        var fileLength = 0
        var crc: UInt32 = 0
    }

    private let data: Data
    private let layout: Layout
    private let topContinuations: [Int]

    var vocabularySize: Int { layout.vocab }
    var bigramCount: Int { layout.bigramEntries }
    var trigramCount: Int { layout.triEntries }
    var fileSize: Int { layout.fileLength }
    var trainingTokens: Int { layout.totalTokens }

    // MARK: - Loading

    /// Maps the file; returns nil if it is missing or structurally invalid. Checksum is not verified here (it would touch every page);
    /// call `verifyChecksum()` when you want that.
    convenience init?(contentsOf url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        self.init(data: data)
    }

    init?(data: Data) {
        guard let layout = NgramModel.parseHeader(data) else { return nil }
        self.data = data
        self.layout = layout
        let top: [Int] = data.withUnsafeBytes { p in
            NgramModel.computeTopContinuations(p, layout)
        }
        self.topContinuations = top
    }

    private static func parseHeader(_ data: Data) -> Layout? {
        guard data.count >= headerSize else { return nil }
        return data.withUnsafeBytes { p -> Layout? in
            guard p[0] == 0x4F, p[1] == 0x42, p[2] == 0x4C, p[3] == 0x4D else { return nil } // "OBLM"
            guard UInt32(u32(p, 4)) == supportedVersion else { return nil }
            var l = Layout()
            l.vocab = u32(p, 12)
            l.bigramEntries = u32(p, 16)
            l.triContexts = u32(p, 20)
            l.triEntries = u32(p, 24)
            let q = u32(p, 28)
            guard q > 0 else { return nil }
            l.quant = Double(q)
            l.totalTokens = u32(p, 32)
            l.wordOffsets = u32(p, 40); l.wordBytes = u32(p, 44); l.uni = u32(p, 48); l.cont = u32(p, 52)
            l.bigIdx = u32(p, 56); l.bigEnt = u32(p, 60); l.triKeys = u32(p, 64); l.triIdx = u32(p, 68); l.triEnt = u32(p, 72)
            l.fileLength = u32(p, 76)
            l.crc = UInt32(truncatingIfNeeded: u32(p, 80))
            let n = data.count
            guard l.fileLength == n, l.vocab > 1, l.vocab < 65535 else { return nil }
            func fits(_ off: Int, _ size: Int) -> Bool { off >= headerSize && size >= 0 && off + size <= n }
            guard fits(l.wordOffsets, 4 * (l.vocab + 1)), fits(l.uni, l.vocab), fits(l.cont, l.vocab),
                  fits(l.bigIdx, 4 * (l.vocab + 1)), fits(l.bigEnt, 3 * l.bigramEntries),
                  fits(l.triKeys, 4 * l.triContexts), fits(l.triIdx, 4 * (l.triContexts + 1)),
                  fits(l.triEnt, 3 * l.triEntries), l.wordBytes >= headerSize, l.wordBytes <= n else { return nil }
            guard u32(p, l.bigIdx + 4 * l.vocab) == l.bigramEntries,
                  u32(p, l.triIdx + 4 * l.triContexts) == l.triEntries,
                  l.wordBytes + u32(p, l.wordOffsets + 4 * l.vocab) <= n else { return nil }
            return l
        }
    }

    /// CRC-32 over everything after the header. Touches the whole file; use in tests / diagnostics, not on the hot path.
    func verifyChecksum() -> Bool {
        data.withUnsafeBytes { p -> Bool in
            var crc: UInt32 = 0xFFFF_FFFF
            var i = NgramModel.headerSize
            let end = p.count
            while i < end {
                crc = NgramModel.crcTable[Int((crc ^ UInt32(p[i])) & 0xFF)] ^ (crc >> 8)
                i += 1
            }
            return (crc ^ 0xFFFF_FFFF) == layout.crc
        }
    }

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    // MARK: - Raw access

    @inline(__always) private static func u32(_ p: UnsafeRawBufferPointer, _ o: Int) -> Int {
        Int(UInt32(littleEndian: p.loadUnaligned(fromByteOffset: o, as: UInt32.self)))
    }

    @inline(__always) private func u32(_ p: UnsafeRawBufferPointer, _ o: Int) -> Int { NgramModel.u32(p, o) }

    @inline(__always) private func u16(_ p: UnsafeRawBufferPointer, _ o: Int) -> Int { Int(p[o]) | (Int(p[o + 1]) << 8) }

    @inline(__always) private func span(_ p: UnsafeRawBufferPointer, _ id: Int) -> (start: Int, end: Int) {
        let base = layout.wordBytes
        return (base + u32(p, layout.wordOffsets + 4 * id), base + u32(p, layout.wordOffsets + 4 * (id + 1)))
    }

    private func word(_ p: UnsafeRawBufferPointer, _ id: Int) -> String {
        let s = span(p, id)
        return String(decoding: UnsafeRawBufferPointer(rebasing: p[s.start..<s.end]), as: UTF8.self)
    }

    /// -1 / 0 / 1: word `id` compared with `key` in UTF-8 byte order.
    private func compare(_ p: UnsafeRawBufferPointer, _ id: Int, _ key: [UInt8]) -> Int {
        let s = span(p, id)
        let len = s.end - s.start
        let n = min(len, key.count)
        var i = 0
        while i < n {
            let a = p[s.start + i], b = key[i]
            if a != b { return a < b ? -1 : 1 }
            i += 1
        }
        if len == key.count { return 0 }
        return len < key.count ? -1 : 1
    }

    /// First id whose word is >= key.
    private func lowerBound(_ p: UnsafeRawBufferPointer, _ key: [UInt8]) -> Int {
        var lo = 0, hi = layout.vocab
        while lo < hi {
            let mid = (lo + hi) >> 1
            if compare(p, mid, key) < 0 { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private func lookup(_ p: UnsafeRawBufferPointer, _ w: String) -> Int? {
        let key = Array(w.lowercased().utf8)
        guard !key.isEmpty else { return nil }
        let i = lowerBound(p, key)
        return i < layout.vocab && compare(p, i, key) == 0 ? i : nil
    }

    private func prefixRange(_ p: UnsafeRawBufferPointer, _ prefix: [UInt8]) -> Range<Int> {
        let lo = lowerBound(p, prefix)
        var succ = prefix
        guard let last = succ.last, last < 255 else { return lo..<layout.vocab }
        succ[succ.count - 1] = last + 1
        let hi = max(lo, lowerBound(p, succ))
        return lo..<hi
    }

    private func unigramQ(_ p: UnsafeRawBufferPointer, _ id: Int) -> Int { Int(p[layout.uni + id]) }
    private func contQ(_ p: UnsafeRawBufferPointer, _ id: Int) -> Int {
        let c = Int(p[layout.cont + id])
        return c == 255 ? Int(p[layout.uni + id]) : c
    }

    private static func computeTopContinuations(_ p: UnsafeRawBufferPointer, _ l: Layout) -> [Int] {
        var best: [(q: Int, id: Int)] = []
        let keep = 64
        for id in 1..<l.vocab {
            let c = Int(p[l.cont + id])
            if c == 255 { continue }
            if best.count < keep || c < best[best.count - 1].q {
                var i = best.count
                best.append((c, id))
                while i > 0 && best[i - 1].q > c { best[i] = best[i - 1]; i -= 1 }
                best[i] = (c, id)
                if best.count > keep { best.removeLast() }
            }
        }
        return best.map { $0.id }
    }

    // MARK: - Entry search

    private func findQ(_ p: UnsafeRawBufferPointer, base: Int, from: Int, to: Int, id: Int) -> Int? {
        var lo = from, hi = to
        while lo < hi {
            let mid = (lo + hi) >> 1
            let w = u16(p, base + 3 * mid)
            if w == id { return Int(p[base + 3 * mid + 2]) }
            if w < id { lo = mid + 1 } else { hi = mid }
        }
        return nil
    }

    private func bigramRange(_ p: UnsafeRawBufferPointer, _ w1: Int) -> Range<Int> {
        u32(p, layout.bigIdx + 4 * w1)..<u32(p, layout.bigIdx + 4 * (w1 + 1))
    }

    private func trigramRange(_ p: UnsafeRawBufferPointer, _ w1: Int, _ w2: Int) -> Range<Int>? {
        let key = (w1 << 16) | w2
        var lo = 0, hi = layout.triContexts
        while lo < hi {
            let mid = (lo + hi) >> 1
            let k = u32(p, layout.triKeys + 4 * mid)
            if k == key { return u32(p, layout.triIdx + 4 * mid)..<u32(p, layout.triIdx + 4 * (mid + 1)) }
            if k < key { lo = mid + 1 } else { hi = mid }
        }
        return nil
    }

    /// Ids of the last (up to) two known context words; an unknown word discards everything before it.
    private func contextIDs(_ p: UnsafeRawBufferPointer, _ words: [String]) -> [Int] {
        var out: [Int] = []
        for w in words.suffix(2) {
            if let id = lookup(p, w) { out.append(id) } else { out.removeAll(keepingCapacity: true) }
        }
        return out
    }

    /// (log10 probability, n-gram order that matched: 3, 2, 1 via backoff, 0 unknown word)
    private func score(_ p: UnsafeRawBufferPointer, id: Int, ctx: [Int]) -> (logProb: Double, order: Int) {
        let q = layout.quant
        if ctx.count >= 2, let r = trigramRange(p, ctx[ctx.count - 2], ctx[ctx.count - 1]),
           let v = findQ(p, base: layout.triEnt, from: r.lowerBound, to: r.upperBound, id: id) {
            return (-Double(v) / q, 3)
        }
        if let w1 = ctx.last {
            let r = bigramRange(p, w1)
            if let v = findQ(p, base: layout.bigEnt, from: r.lowerBound, to: r.upperBound, id: id) {
                return ((ctx.count >= 2 ? NgramModel.backoffLog10 : 0) - Double(v) / q, 2)
            }
        }
        return (NgramModel.backoffLog10 * Double(min(ctx.count, 2)) - Double(contQ(p, id)) / q, 1)
    }

    // MARK: - Public queries

    func contains(_ word: String) -> Bool { data.withUnsafeBytes { lookup($0, word) != nil } }

    /// Every vocabulary word that starts with `first` and ends with `last` (apostrophes ignored at the end).
    /// Used by glide typing: the decoder ranks these by how well their key path matches the finger's path.
    func words(first: Character, last: Character) -> [String] {
        guard let f = first.lowercased().utf8.first, let l = last.lowercased().utf8.first else { return [] }
        return data.withUnsafeBytes { p in
            var out: [String] = []
            for id in prefixRange(p, [f]) {
                let w = word(p, id)
                if w.utf8.last == l { out.append(w) }
            }
            return out
        }
    }

    /// Raw unigram log10 probability, nil for unknown words.
    func unigramLogProb(_ word: String) -> Double? {
        data.withUnsafeBytes { p in
            guard let id = lookup(p, word) else { return nil }
            return -Double(unigramQ(p, id)) / layout.quant
        }
    }

    /// log10 P(word | context) with stupid backoff. `context` = previous words, oldest first (use "<s>" for a sentence start).
    func logProb(of word: String, given context: [String]) -> Double {
        data.withUnsafeBytes { p in
            guard let id = lookup(p, word), id != 0 else { return NgramModel.unknownLogProb }
            return score(p, id: id, ctx: contextIDs(p, context)).logProb
        }
    }

    /// Most likely next words given the context, optionally restricted to words starting with `prefix`.
    func nextWords(context: [String], prefix: String = "", limit: Int = 5) -> [(word: String, logProb: Double)] {
        guard limit > 0 else { return [] }
        return data.withUnsafeBytes { p in
            let ctx = contextIDs(p, context)
            let q = layout.quant
            var range = 1..<layout.vocab
            if !prefix.isEmpty {
                let r = prefixRange(p, Array(prefix.lowercased().utf8))
                let lo = max(r.lowerBound, 1)
                range = lo..<max(r.upperBound, lo)
            }
            if range.isEmpty { return [] }
            var cand: [Int: Double] = [:]
            if ctx.count >= 2, let r = trigramRange(p, ctx[0], ctx[1]) {
                for i in r {
                    let w = u16(p, layout.triEnt + 3 * i)
                    if range.contains(w) { cand[w] = -Double(p[layout.triEnt + 3 * i + 2]) / q }
                }
            }
            if let w1 = ctx.last {
                let pen = ctx.count >= 2 ? NgramModel.backoffLog10 : 0
                for i in bigramRange(p, w1) {
                    let w = u16(p, layout.bigEnt + 3 * i)
                    if range.contains(w), cand[w] == nil { cand[w] = pen - Double(p[layout.bigEnt + 3 * i + 2]) / q }
                }
            }
            let base = NgramModel.backoffLog10 * Double(min(ctx.count, 2))
            if prefix.isEmpty {
                if cand.count < limit {
                    for w in topContinuations where cand[w] == nil {
                        cand[w] = base - Double(contQ(p, w)) / q
                        if cand.count >= limit * 2 { break }
                    }
                }
            } else {
                var best: [(q: Int, id: Int)] = []
                let keep = limit * 2
                for id in range {
                    let c = contQ(p, id)
                    if best.count < keep || c < best[best.count - 1].q {
                        var i = best.count
                        best.append((c, id))
                        while i > 0 && best[i - 1].q > c { best[i] = best[i - 1]; i -= 1 }
                        best[i] = (c, id)
                        if best.count > keep { best.removeLast() }
                    }
                }
                for b in best where cand[b.id] == nil { cand[b.id] = base - Double(b.q) / q }
            }
            let ranked = cand.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit)
            return ranked.map { (word: word(p, $0.key), logProb: $0.value) }
        }
    }

    /// Most frequent words starting with `prefix` (context-free), by unigram probability.
    func completions(prefix: String, limit: Int = 8) -> [(word: String, logProb: Double)] {
        guard !prefix.isEmpty, limit > 0 else { return [] }
        return data.withUnsafeBytes { p in
            let r = prefixRange(p, Array(prefix.lowercased().utf8))
            var best: [(q: Int, id: Int)] = []
            for id in max(r.lowerBound, 1)..<max(r.upperBound, max(r.lowerBound, 1)) {
                let c = unigramQ(p, id)
                if best.count < limit || c < best[best.count - 1].q {
                    var i = best.count
                    best.append((c, id))
                    while i > 0 && best[i - 1].q > c { best[i] = best[i - 1]; i -= 1 }
                    best[i] = (c, id)
                    if best.count > limit { best.removeLast() }
                }
            }
            return best.map { (word: word(p, $0.id), logProb: -Double($0.q) / layout.quant) }
        }
    }

    /// Score of `candidate` in a sentence window: log P(candidate | left) + log P(right1 | left.last candidate) + log P(right2 | candidate right1).
    /// `supported` is true when at least one of those terms was found as a real bigram/trigram (not just backoff to unigrams).
    /// Returns nil if the candidate is not in the vocabulary. `usedRight` tells whether any right-hand evidence was scored.
    func windowScore(of candidate: String, left: [String], right: [String]) -> (score: Double, supported: Bool, usedRight: Bool)? {
        data.withUnsafeBytes { p in
            guard let c = lookup(p, candidate) else { return nil }
            let l = contextIDs(p, left)
            var r = score(p, id: c, ctx: l)
            var total = r.logProb
            var supported = r.order >= 2
            var usedRight = false
            if let r1w = right.first, let r1 = lookup(p, r1w) {
                r = score(p, id: r1, ctx: Array((l.suffix(1) + [c])))
                total += r.logProb
                supported = supported || r.order >= 2
                usedRight = true
                if right.count > 1, let r2 = lookup(p, right[1]) {
                    r = score(p, id: r2, ctx: [c, r1])
                    total += r.logProb
                    supported = supported || r.order >= 2
                }
            }
            return (score: total, supported: supported, usedRight: usedRight)
        }
    }

    // MARK: - Typo candidates

    /// Vocabulary words within weighted keyboard edit distance `maxCost` of `typed`. Candidates share the first letter
    /// (or a transposed first pair; with `includeAdjacentFirstLetter` also a neighbouring key) so the scan stays small.
    func similarWords(to typed: String, maxCost: Double, includeAdjacentFirstLetter: Bool = false,
                      limit: Int = 10) -> [(word: String, cost: Double, logProb: Double)] {
        let t = Array(typed.lowercased().utf8)
        guard t.count >= 2, t.count <= 24, t.allSatisfy({ ($0 >= 97 && $0 <= 122) || $0 == 39 }) else { return [] }
        let rows = UnsafeMutablePointer<Double>.allocate(capacity: 3 * 48)
        defer { rows.deallocate() }
        return t.withUnsafeBufferPointer { tb in
            NgramModel.subCosts.withUnsafeBufferPointer { sc in
                data.withUnsafeBytes { p -> [(word: String, cost: Double, logProb: Double)] in
                    var ranges: [Range<Int>] = [prefixRange(p, [t[0]])]
                    if includeAdjacentFirstLetter, let adj = NgramModel.adjacentLetters[t[0]] {
                        for a in adj { ranges.append(prefixRange(p, [a])) }
                    }
                    if t[0] != t[1] { ranges.append(prefixRange(p, [t[1], t[0]])) }
                    var found: [(id: Int, cost: Double, rank: Double)] = []
                    for range in ranges {
                        for id in range where id > 0 {
                            let s = span(p, id)
                            let m = s.end - s.start
                            if m < 1 || abs(m - tb.count) > 2 { continue }
                            guard let cost = NgramModel.weightedDistance(tb.baseAddress!, tb.count, p, s.start, m, maxCost, sc.baseAddress!, rows) else { continue }
                            let rank = -Double(unigramQ(p, id)) / layout.quant - 2.0 * cost
                            found.append((id, cost, rank))
                        }
                    }
                    found.sort { $0.rank != $1.rank ? $0.rank > $1.rank : $0.id < $1.id }
                    return found.prefix(limit).map { (word: word(p, $0.id), cost: $0.cost, logProb: -Double(unigramQ(p, $0.id)) / layout.quant) }
                }
            }
        }
    }

    private static let adjacentLetters: [UInt8: [UInt8]] = {
        var out: [UInt8: [UInt8]] = [:]
        for a in "abcdefghijklmnopqrstuvwxyz" {
            let list = "abcdefghijklmnopqrstuvwxyz".filter { KeyboardGeometry.isAdjacent(a, $0) }
            out[a.asciiValue!] = list.map { $0.asciiValue! }
        }
        return out
    }()

    /// 27x27 substitution costs (letters a-z plus apostrophe), identical to `EditDistance`'s keyboard-aware costs.
    private static let subCosts: [Double] = {
        let chars = Array("abcdefghijklmnopqrstuvwxyz'")
        var table = [Double](repeating: 1.0, count: 27 * 27)
        for (i, a) in chars.enumerated() {
            for (j, b) in chars.enumerated() {
                if a == "'" || b == "'" { table[i * 27 + j] = a == b ? 0 : 1.0 }
                else { table[i * 27 + j] = KeyboardGeometry.substitutionCost(typed: a, intended: b) }
            }
        }
        return table
    }()

    @inline(__always) private static func letterIndex(_ b: UInt8) -> Int { b == 39 ? 26 : Int(b) - 97 }

    /// Same recurrence as `EditDistance.cost` (typed vs intended) with early exit once the cost cannot get below `maxCost`.
    /// `rows` is scratch space for three rows of 48 doubles.
    private static func weightedDistance(_ a: UnsafePointer<UInt8>, _ n: Int, _ p: UnsafeRawBufferPointer, _ start: Int, _ m: Int,
                                         _ maxCost: Double, _ sub: UnsafePointer<Double>, _ rows: UnsafeMutablePointer<Double>) -> Double? {
        var r2 = rows, r1 = rows + 48, r0 = rows + 96
        for j in 0...m { r1[j] = Double(j) }
        var prevMin = 0.0
        for i in 1...n {
            r0[0] = Double(i)
            var rowMin = r0[0]
            let ai = a[i - 1]
            let aIdx = letterIndex(ai) * 27
            let extra = (i >= 2 && ai == a[i - 2]) ? 0.7 : 1.0
            for j in 1...m {
                let bj = p[start + j - 1]
                var best = r1[j - 1] + sub[aIdx + letterIndex(bj)]
                let del = r1[j] + extra
                if del < best { best = del }
                let ins = r0[j - 1] + 1.0
                if ins < best { best = ins }
                if i > 1, j > 1, ai == p[start + j - 2], a[i - 2] == bj {
                    let tr = r2[j - 2] + 0.6
                    if tr < best { best = tr }
                }
                r0[j] = best
                if best < rowMin { rowMin = best }
            }
            if i == n { return r0[m] <= maxCost ? r0[m] : nil }
            if rowMin > maxCost && prevMin > maxCost { return nil }
            prevMin = rowMin
            swap(&r2, &r1)
            swap(&r1, &r0)
        }
        return nil
    }
}
