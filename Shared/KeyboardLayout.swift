import UIKit

enum KeyboardMode: Equatable {
    case letters, numbers, symbols
}

enum ShiftState: Equatable {
    case off, on, capsLock
}

enum KeyAction: Equatable {
    case character(String)
    case shift
    case delete
    case space
    case returnKey
    case switchMode(KeyboardMode)
    case globe
}

enum RowItem: Equatable {
    case key(KeyAction, weight: CGFloat)
    case spacer(weight: CGFloat)

    var weight: CGFloat {
        switch self {
        case .key(_, let w), .spacer(let w): return w
        }
    }
}

enum KeyboardLayout {
    private static func chars(_ s: String, weight: CGFloat = 1) -> [RowItem] {
        s.map { .key(.character(String($0)), weight: weight) }
    }

    /// Rows for a mode. Every row's weights sum to 10 so key widths line up.
    static func rows(for mode: KeyboardMode, showsGlobe: Bool) -> [[RowItem]] {
        var rows: [[RowItem]]
        switch mode {
        case .letters:
            rows = [
                chars("qwertyuiop"),
                [.spacer(weight: 0.5)] + chars("asdfghjkl") + [.spacer(weight: 0.5)],
                [.key(.shift, weight: 1.5)] + chars("zxcvbnm") + [.key(.delete, weight: 1.5)],
            ]
            rows.append(bottomRow(modeKey: .switchMode(.numbers), showsGlobe: showsGlobe))
        case .numbers:
            rows = [
                chars("1234567890"),
                chars("-/:;()$&@\""),
                [.key(.switchMode(.symbols), weight: 1.5)] + chars(".,?!'", weight: 1.4) + [.key(.delete, weight: 1.5)],
            ]
            rows.append(bottomRow(modeKey: .switchMode(.letters), showsGlobe: showsGlobe))
        case .symbols:
            rows = [
                chars("[]{}#%^*+="),
                chars("_\\|~<>€£¥•"),
                [.key(.switchMode(.numbers), weight: 1.5)] + chars(".,?!'", weight: 1.4) + [.key(.delete, weight: 1.5)],
            ]
            rows.append(bottomRow(modeKey: .switchMode(.letters), showsGlobe: showsGlobe))
        }
        return rows
    }

    private static func bottomRow(modeKey: KeyAction, showsGlobe: Bool) -> [RowItem] {
        var row: [RowItem] = [.key(modeKey, weight: 1.25)]
        if showsGlobe { row.append(.key(.globe, weight: 1.25)) }
        let spaceWeight: CGFloat = showsGlobe ? 5 : 6.25
        row.append(.key(.space, weight: spaceWeight))
        row.append(.key(.returnKey, weight: 2.5))
        return row
    }
}
