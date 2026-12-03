import CoreGraphics
import Foundation

/// A cursor move requested from the cursor pad.
enum CursorMove: Equatable {
    case left, right, up, down, wordLeft, wordRight, lineStart, lineEnd

    /// Only the horizontal single-step moves can be repeated without re-reading the text around the cursor.
    var needsContext: Bool {
        switch self {
        case .left, .right: return false
        default: return true
        }
    }
}

/// Pure functions that turn gestures and the text around the cursor into `adjustTextPosition(byCharacterOffset:)`
/// offsets. All counts are in Swift `Character`s. Apple documents the offset as characters; one community report
/// says it is UTF-16 units for emoji (unverified), so offsets across emoji may differ on a device.
enum CursorMath {
    /// Finger travel (points) that moves the cursor by one character in the space-bar trackpad.
    static let pointsPerCharacter: CGFloat = 10

    /// How many more characters to move now, given the horizontal travel since the drag began and what has
    /// already been applied. Truncates toward zero so a small wobble never moves the cursor.
    static func incrementalOffset(travel dx: CGFloat, applied: Int, pointsPerStep: CGFloat = pointsPerCharacter) -> Int {
        guard pointsPerStep > 0 else { return 0 }
        let target = Int((dx / pointsPerStep).rounded(.towardZero))
        return target - applied
    }

    /// Offset for `move`, or 0 when it cannot be computed (no context) or there is nowhere to go.
    static func offset(for move: CursorMove, before: String?, after: String?) -> Int {
        switch move {
        case .left: return (before ?? "").isEmpty ? 0 : -1
        case .right: return (after ?? "").isEmpty ? 0 : 1
        case .wordLeft: return wordOffset(before: before, after: after, forward: false)
        case .wordRight: return wordOffset(before: before, after: after, forward: true)
        case .lineStart: return -column(before: before)
        case .lineEnd: return restOfLine(after: after)
        case .up: return verticalOffset(before: before, after: after, down: false)
        case .down: return verticalOffset(before: before, after: after, down: true)
        }
    }

    private static func isWordCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "'" || c == "_" }

    /// Distance to the previous/next word boundary (skips separators, then the word), like Option-arrow.
    static func wordOffset(before: String?, after: String?, forward: Bool) -> Int {
        if forward {
            var count = 0
            var inWord = false
            for c in after ?? "" {
                if isWordCharacter(c) { inWord = true } else if inWord { break }
                count += 1
            }
            return count
        }
        var count = 0
        var inWord = false
        for c in (before ?? "").reversed() {
            if isWordCharacter(c) { inWord = true } else if inWord { break }
            count += 1
        }
        return -count
    }

    /// Characters between the start of the current line (after the last newline) and the cursor.
    static func column(before: String?) -> Int {
        var n = 0
        for c in (before ?? "").reversed() { if c.isNewline { break }; n += 1 }
        return n
    }

    /// Characters between the cursor and the end of the current line.
    static func restOfLine(after: String?) -> Int {
        var n = 0
        for c in after ?? "" { if c.isNewline { break }; n += 1 }
        return n
    }

    /// Up/down by one line (a line = text between newlines; soft-wrapped visual lines are not visible to a
    /// keyboard). Keeps the column when the target line is long enough, else lands at its end. With no line
    /// above/below the cursor goes to the start/end of the text that is visible to the keyboard.
    static func verticalOffset(before: String?, after: String?, down: Bool) -> Int {
        let col = column(before: before)
        if down {
            let a = Array(after ?? "")
            guard let nl = a.firstIndex(where: { $0.isNewline }) else { return a.count }
            var len = 0
            for c in a[(nl + 1)...] { if c.isNewline { break }; len += 1 }
            return nl + 1 + min(col, len)
        }
        let b = Array(before ?? "")
        guard b.count > col else { return -b.count } // already on the first line: go to its start
        // b[b.count - col - 1] is the newline that begins the current line.
        let newlineIndex = b.count - col - 1
        var prevLen = 0
        var i = newlineIndex - 1
        while i >= 0, !b[i].isNewline { prevLen += 1; i -= 1 }
        // Move back over the current line's prefix, the newline, and the tail of the previous line.
        return -(col + 1 + (prevLen - min(col, prevLen)))
    }
}
