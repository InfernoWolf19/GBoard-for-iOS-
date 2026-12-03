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
    case emoji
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
    static func rows(for mode: KeyboardMode, showsGlobe: Bool, showsNumberRow: Bool = false) -> [[RowItem]] {
        var rows: [[RowItem]]
        switch mode {
        case .letters:
            rows = [
                chars("qwertyuiop"),
                [.spacer(weight: 0.5)] + chars("asdfghjkl") + [.spacer(weight: 0.5)],
                [.key(.shift, weight: 1.5)] + chars("zxcvbnm") + [.key(.delete, weight: 1.5)],
            ]
            if showsNumberRow { rows.insert(chars("1234567890"), at: 0) }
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
        if showsGlobe {
            row.append(.key(.globe, weight: 1.0))
            row.append(.key(.emoji, weight: 1.0))
            row.append(.key(.space, weight: 4.75))
        } else {
            row.append(.key(.emoji, weight: 1.25))
            row.append(.key(.space, weight: 5.5))
        }
        row.append(.key(.returnKey, weight: 2.0))
        return row
    }
}

extension KeyboardLayout {
    /// Long-press alternates (lowercase). Uppercase is derived by the caller.
    private static let alternateTable: [String: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å", "ā"],
        "c": ["ç", "ć", "č"],
        "d": ["ð"],
        "e": ["è", "é", "ê", "ë", "ē", "ė", "ę"],
        "i": ["î", "ï", "í", "ī", "į", "ì"],
        "l": ["ł"],
        "n": ["ñ", "ń"],
        "o": ["ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ"],
        "s": ["ß", "ś", "š"],
        "u": ["û", "ü", "ù", "ú", "ū"],
        "y": ["ÿ", "ý"],
        "z": ["ž", "ź", "ż"],
        "0": ["°"],
        "-": ["–", "—", "•"],
        "$": ["€", "£", "¥", "¢"],
        "&": ["§"],
        "\"": ["“", "”", "„", "«", "»"],
        "'": ["‘", "’", "`"],
        ".": ["…"],
        "?": ["¿"],
        "!": ["¡"],
    ]

    static func alternates(for character: String, uppercase: Bool) -> [String] {
        let base = alternateTable[character.lowercased()] ?? []
        return uppercase ? base.map { $0.uppercased() } : base
    }
}
