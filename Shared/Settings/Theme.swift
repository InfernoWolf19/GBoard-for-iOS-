import UIKit

struct RGBA: Codable, Equatable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    init(hex: UInt32, alpha: Double = 1) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255,
                  g: Double((hex >> 8) & 0xFF) / 255,
                  b: Double(hex & 0xFF) / 255,
                  a: alpha)
    }

    init(_ color: UIColor) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(r: Double(r), g: Double(g), b: Double(b), a: Double(a))
    }

    var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: a) }
}

struct Theme: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var background: RGBA
    var key: RGBA
    var specialKey: RGBA
    var keyPressed: RGBA
    var specialKeyPressed: RGBA
    var text: RGBA
    var accent: RGBA

    static let light = Theme(
        id: "light", name: "Light",
        background: RGBA(hex: 0xE9EBEE), key: RGBA(hex: 0xFFFFFF), specialKey: RGBA(hex: 0xC9CDD3),
        keyPressed: RGBA(hex: 0xD7DAE0), specialKeyPressed: RGBA(hex: 0xFFFFFF),
        text: RGBA(hex: 0x111111), accent: RGBA(hex: 0x1A73E8))
    static let dark = Theme(
        id: "dark", name: "Dark",
        background: RGBA(hex: 0x1F1F1F), key: RGBA(hex: 0x3A3B3E), specialKey: RGBA(hex: 0x2A2B2E),
        keyPressed: RGBA(hex: 0x55575B), specialKeyPressed: RGBA(hex: 0x3F4044),
        text: RGBA(hex: 0xF1F3F4), accent: RGBA(hex: 0x8AB4F8))
    static let midnight = Theme(
        id: "midnight", name: "Midnight",
        background: RGBA(hex: 0x000000), key: RGBA(hex: 0x1C1C1E), specialKey: RGBA(hex: 0x111111),
        keyPressed: RGBA(hex: 0x2C2C2E), specialKeyPressed: RGBA(hex: 0x222222),
        text: RGBA(hex: 0xFFFFFF), accent: RGBA(hex: 0x0A84FF))
    static let ocean = Theme(
        id: "ocean", name: "Ocean",
        background: RGBA(hex: 0x0B2A3D), key: RGBA(hex: 0x14516F), specialKey: RGBA(hex: 0x0E3B54),
        keyPressed: RGBA(hex: 0x1D6E94), specialKeyPressed: RGBA(hex: 0x17506F),
        text: RGBA(hex: 0xE6F6FF), accent: RGBA(hex: 0x4FC3F7))
    static let forest = Theme(
        id: "forest", name: "Forest",
        background: RGBA(hex: 0x16251C), key: RGBA(hex: 0x2E5237), specialKey: RGBA(hex: 0x203A28),
        keyPressed: RGBA(hex: 0x3E6E4A), specialKeyPressed: RGBA(hex: 0x2B4C35),
        text: RGBA(hex: 0xE8F5E9), accent: RGBA(hex: 0x81C784))
    static let sunset = Theme(
        id: "sunset", name: "Sunset",
        background: RGBA(hex: 0x2B1630), key: RGBA(hex: 0x7A2E4F), specialKey: RGBA(hex: 0x4A1F3B),
        keyPressed: RGBA(hex: 0xB04A6B), specialKeyPressed: RGBA(hex: 0x6A2A52),
        text: RGBA(hex: 0xFFF0E6), accent: RGBA(hex: 0xFFB74D))
    static let rose = Theme(
        id: "rose", name: "Rose",
        background: RGBA(hex: 0xFCE4EC), key: RGBA(hex: 0xFFFFFF), specialKey: RGBA(hex: 0xF8BBD0),
        keyPressed: RGBA(hex: 0xF48FB1), specialKeyPressed: RGBA(hex: 0xFFFFFF),
        text: RGBA(hex: 0x4A1A2C), accent: RGBA(hex: 0xD81B60))
    static let mono = Theme(
        id: "mono", name: "Mono",
        background: RGBA(hex: 0xDADADA), key: RGBA(hex: 0xF5F5F5), specialKey: RGBA(hex: 0xBDBDBD),
        keyPressed: RGBA(hex: 0xC8C8C8), specialKeyPressed: RGBA(hex: 0xF5F5F5),
        text: RGBA(hex: 0x000000), accent: RGBA(hex: 0x000000))

    static let presets: [Theme] = [.light, .dark, .midnight, .ocean, .forest, .sunset, .rose, .mono]

    /// Resolves the theme to draw. "auto" follows the system appearance; "custom" uses the user's colors.
    static func resolve(settings: KeyboardSettings, style: UIUserInterfaceStyle) -> Theme {
        switch settings.themeID {
        case "auto":
            return style == .dark ? .dark : .light
        case "custom":
            return settings.customTheme ?? .light
        default:
            return presets.first { $0.id == settings.themeID } ?? .light
        }
    }
}
