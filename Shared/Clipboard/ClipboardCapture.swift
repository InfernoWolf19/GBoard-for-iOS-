import UIKit

/// Copies text from a pasteboard into the history WITHOUT any background polling.
///
/// Reading `UIPasteboard.general.string` from another app's copy raises the iOS "Allow Paste" prompt, so this is
/// only ever called from an explicit user action (tapping "Save"). The cheap checks used to decide whether to
/// hint that there is something new to save (`hasStrings`, `types`, `changeCount`) do not prompt, per Apple.
enum ClipboardCapture {
    enum Outcome: Equatable {
        case saved, alreadySaved, nothingToSave, sensitive, tooLong
    }

    /// True when the pasteboard holds text the user has not been offered yet. Never prompts.
    static func hasNewText(in pasteboard: UIPasteboard, lastSeenChangeCount: Int) -> Bool {
        pasteboard.changeCount != lastSeenChangeCount && pasteboard.hasStrings && !isConcealed(typeIdentifiers: pasteboard.types)
    }

    static func isConcealed(typeIdentifiers: [String]) -> Bool {
        !ClipboardFilter.secretTypes.isDisjoint(with: typeIdentifiers)
    }

    static func save(from pasteboard: UIPasteboard, into store: ClipboardStore) -> Outcome {
        guard pasteboard.hasStrings else { return .nothingToSave }
        if isConcealed(typeIdentifiers: pasteboard.types) { return .sensitive }
        guard let text = pasteboard.string else { return .nothingToSave }
        return outcome(store.add(text))
    }

    static func outcome(_ result: ClipAddResult) -> Outcome {
        switch result {
        case .added: return .saved
        case .bumped: return .alreadySaved
        case .empty: return .nothingToSave
        case .sensitive: return .sensitive
        case .tooLong: return .tooLong
        }
    }

    static func message(for outcome: Outcome) -> String {
        switch outcome {
        case .saved: return "Saved to clipboard history"
        case .alreadySaved: return "Already in your history"
        case .nothingToSave: return "Nothing to save: copy some text first"
        case .sensitive: return "Not saved: looks like a password or code"
        case .tooLong: return "Too long to save"
        }
    }
}
