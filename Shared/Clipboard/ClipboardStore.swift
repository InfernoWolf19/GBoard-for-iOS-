import Foundation

enum ClipExpiry: String, Codable, CaseIterable, Identifiable {
    case hour, day, week, never
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hour: return "After 1 hour"
        case .day: return "After 1 day"
        case .week: return "After 1 week"
        case .never: return "Never"
        }
    }
    /// Lifetime of an unpinned clip, nil = forever.
    var seconds: TimeInterval? {
        switch self {
        case .hour: return 3600
        case .day: return 86_400
        case .week: return 604_800
        case .never: return nil
        }
    }
}

struct ClipItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var text: String
    var pinned = false
    var createdAt: Date
}

enum ClipAddResult: Equatable {
    case added
    /// The text was already saved: it moved to the top (pin state kept).
    case bumped
    case empty
    case sensitive
    case tooLong
}

/// Clipboard history. Text only, newest first, stored as JSON in the keyboard's PRIVATE container (the caller
/// passes the file URL: never the App Group, never uploaded). Unpinned clips expire and are capped; pinned
/// clips stay until deleted. Secrets (`ClipboardFilter`) are refused.
final class ClipboardStore {
    static let maxPinned = 50
    static let defaultMaxItemLength = 10_000

    private struct Envelope: Codable {
        var version = 1
        var items: [ClipItem]

        enum CodingKeys: String, CodingKey { case version, items }
        init(items: [ClipItem]) { self.items = items }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = (try? c.decode(Int.self, forKey: .version)) ?? 1
            // One damaged item must not lose the rest.
            items = (try c.decode([Lenient<ClipItem>].self, forKey: .items)).compactMap(\.value)
        }
    }
    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    let fileURL: URL?
    private let now: () -> Date
    private(set) var items: [ClipItem] = []
    var maxItems: Int
    var expiry: ClipExpiry
    let maxItemLength: Int

    init(fileURL: URL?, maxItems: Int = 30, expiry: ClipExpiry = .day,
         maxItemLength: Int = ClipboardStore.defaultMaxItemLength, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.maxItems = max(1, maxItems)
        self.expiry = expiry
        self.maxItemLength = maxItemLength
        self.now = now
        load()
        purgeExpired()
    }

    static func defaultFileURL() -> URL? {
        guard let dir = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true) else { return nil }
        return dir.appendingPathComponent("openboard-clipboard.json")
    }

    // MARK: - Queries

    /// Pinned clips first, then the rest, each group newest first.
    func displayItems(pinnedOnly: Bool = false) -> [ClipItem] {
        let pinned = items.filter(\.pinned)
        return pinnedOnly ? pinned : pinned + items.filter { !$0.pinned }
    }

    var isEmpty: Bool { items.isEmpty }

    // MARK: - Mutations

    @discardableResult
    func add(_ raw: String, concealed: Bool = false) -> ClipAddResult {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .empty }
        if concealed || ClipboardFilter.isSensitive(text) { return .sensitive }
        guard text.count <= maxItemLength else { return .tooLong }
        purgeExpired(save: false)
        if let i = items.firstIndex(where: { $0.text == text }) {
            var item = items.remove(at: i)
            item.createdAt = now()
            items.insert(item, at: 0)
            enforceCap()
            save()
            return .bumped
        }
        items.insert(ClipItem(text: text, createdAt: now()), at: 0)
        enforceCap()
        save()
        return .added
    }

    /// Returns the new pinned state, or nil if nothing changed (unknown id, or the pin limit is reached).
    @discardableResult
    func togglePin(id: UUID) -> Bool? {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return nil }
        if !items[i].pinned, items.filter(\.pinned).count >= Self.maxPinned { return nil }
        items[i].pinned.toggle()
        enforceCap()
        save()
        return items.first { $0.id == id }?.pinned
    }

    func delete(id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    /// "Clear all" in the UI: removes everything that is not pinned.
    func clearUnpinned() {
        items.removeAll { !$0.pinned }
        save()
    }

    func removeAll() {
        items.removeAll()
        save()
    }

    func configure(maxItems: Int, expiry: ClipExpiry) {
        self.maxItems = max(1, maxItems)
        self.expiry = expiry
        enforceCap()
        purgeExpired()
    }

    /// Drops unpinned clips older than the expiry.
    func purgeExpired() { purgeExpired(save: true) }

    private func purgeExpired(save doSave: Bool) {
        guard let lifetime = expiry.seconds else { return }
        let cutoff = now().addingTimeInterval(-lifetime)
        let before = items.count
        items.removeAll { !$0.pinned && $0.createdAt < cutoff }
        if doSave, items.count != before { save() }
    }

    /// Keeps at most `maxItems` unpinned clips (the newest).
    private func enforceCap() {
        var kept = 0
        items = items.filter { item in
            if item.pinned { return true }
            kept += 1
            return kept <= maxItems
        }
    }

    // MARK: - Persistence

    private func load() {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return }
        // A corrupt file is treated as empty (and replaced on the next save).
        items = (try? JSONDecoder().decode(Envelope.self, from: data))?.items ?? []
    }

    func save() {
        guard let url = fileURL, let data = try? JSONEncoder().encode(Envelope(items: items)) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
