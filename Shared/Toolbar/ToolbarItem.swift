import Foundation

/// Buttons that can appear in the toolbar row of the suggestion bar.
enum ToolbarItemID: String, CaseIterable, Codable, Identifiable {
    case clipboard, snippets, emoji, cursor, ai, paste, copy, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clipboard: return "Clipboard"
        case .snippets: return "Snippets"
        case .emoji: return "Emoji"
        case .cursor: return "Cursor pad"
        case .ai: return "AI actions"
        case .paste: return "Paste"
        case .copy: return "Copy selection"
        case .settings: return "Keyboard settings"
        }
    }

    /// SF Symbol name.
    var symbol: String {
        switch self {
        case .clipboard: return "doc.on.clipboard"
        case .snippets: return "text.quote"
        case .emoji: return "face.smiling"
        case .cursor: return "arrow.left.and.right.square"
        case .ai: return "sparkles"
        case .paste: return "arrow.down.doc"
        case .copy: return "doc.on.doc"
        case .settings: return "gearshape"
        }
    }

    var defaultVisible: Bool { self != .copy }
}

/// One row of the toolbar setting: which button, and whether it shows. Order in the array is the display order.
struct ToolbarEntry: Codable, Equatable, Identifiable {
    var id: String
    var visible = true

    init(_ item: ToolbarItemID, visible: Bool? = nil) {
        id = item.rawValue
        self.visible = visible ?? item.defaultVisible
    }

    enum CodingKeys: String, CodingKey { case id, visible }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        visible = (try? c.decodeIfPresent(Bool.self, forKey: .visible)) ?? true
    }

    var item: ToolbarItemID? { ToolbarItemID(rawValue: id) }
}

enum ToolbarLayout {
    static var defaultEntries: [ToolbarEntry] { ToolbarItemID.allCases.map { ToolbarEntry($0) } }

    /// Repairs a saved list: unknown ids and duplicates are dropped, and buttons added in newer versions are
    /// appended (at their default visibility) so an old setting never hides a new feature or breaks.
    static func normalized(_ entries: [ToolbarEntry]) -> [ToolbarEntry] {
        var seen = Set<String>()
        var out: [ToolbarEntry] = []
        for e in entries where e.item != nil && seen.insert(e.id).inserted { out.append(e) }
        for item in ToolbarItemID.allCases where !seen.contains(item.rawValue) { out.append(ToolbarEntry(item)) }
        return out
    }

    /// The buttons to show, in order.
    static func visibleItems(_ entries: [ToolbarEntry]) -> [ToolbarItemID] {
        normalized(entries).filter(\.visible).compactMap(\.item)
    }

    /// Moves the entries at `source` so they end up before `destination` (SwiftUI `onMove` semantics).
    static func moved(_ entries: [ToolbarEntry], from source: IndexSet, to destination: Int) -> [ToolbarEntry] {
        let moving = source.sorted().compactMap { $0 < entries.count ? entries[$0] : nil }
        var rest = entries.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let removedBefore = source.filter { $0 < destination }.count
        let index = max(0, min(rest.count, destination - removedBefore))
        rest.insert(contentsOf: moving, at: index)
        return rest
    }
}
