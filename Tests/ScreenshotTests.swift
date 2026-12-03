import XCTest
import UIKit

/// Renders the real keyboard layout to PNGs so layout can be inspected visually (CI uploads them as an artifact).
@MainActor
final class ScreenshotTests: XCTestCase {
    static var outputDir: URL = {
        let base = ProcessInfo.processInfo.environment["OPENBOARD_SCREENSHOT_DIR"]
            .map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory.appendingPathComponent("openboard-shots")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    private func render(name: String, width: CGFloat, settings: KeyboardSettings, mode: KeyboardMode = .letters,
                        style: UIUserInterfaceStyle = .light, suggestions: [String] = ["hello", "help", "helmet"]) {
        let keyboard = KeyboardView()
        keyboard.showsGlobeKey = true
        keyboard.apply(settings: settings, theme: Theme.resolve(settings: settings, style: style))
        keyboard.setMode(mode)
        let bar = SuggestionBarView()
        bar.apply(theme: Theme.resolve(settings: settings, style: style))
        bar.update(suggestions)
        let stack = UIStackView(arrangedSubviews: [bar, keyboard])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.heightAnchor.constraint(equalToConstant: SuggestionBarView.height).isActive = true

        let vc = UIViewController()
        vc.overrideUserInterfaceStyle = style
        vc.view.backgroundColor = Theme.resolve(settings: settings, style: style).background.uiColor
        vc.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: vc.view.topAnchor),
            stack.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
        ])
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 400))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.layoutIfNeeded()
        let height = stack.frame.height
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        let image = renderer.image { ctx in
            vc.view.layer.render(in: ctx.cgContext)
        }
        if let data = image.pngData() {
            try? data.write(to: Self.outputDir.appendingPathComponent("\(name).png"))
        }
    }

    func testRenderScreens() {
        var s = KeyboardSettings()
        render(name: "01-letters-light-390", width: 390, settings: s)
        render(name: "02-letters-dark-390", width: 390, settings: s, style: .dark)
        render(name: "03-numbers-390", width: 390, settings: s, mode: .numbers)
        render(name: "04-symbols-390", width: 390, settings: s, mode: .symbols)
        render(name: "05-small-320", width: 320, settings: s)
        render(name: "06-large-430", width: 430, settings: s)
        s.showNumberRow = true
        render(name: "07-numberrow-390", width: 390, settings: s)
        s.showNumberRow = false
        s.themeID = "ocean"
        render(name: "08-ocean-390", width: 390, settings: s)
        s.themeID = "sunset"
        render(name: "09-sunset-390", width: 390, settings: s)
        s.themeID = "auto"
        s.oneHanded = .right
        render(name: "10-onehanded-390", width: 390, settings: s)
    }

    func testRenderQuickSettingsPanel() {
        for (name, style, full) in [("40-quicksettings-light", UIUserInterfaceStyle.light, false),
                                    ("41-quicksettings-dark", UIUserInterfaceStyle.dark, true)] {
            let theme = style == .dark ? Theme.dark : Theme.light
            let panel = QuickSettingsPanelView()
            var s = KeyboardSettings(); s.soundClicks = true; s.themeID = style == .dark ? "dark" : "auto"
            panel.configure(settings: s, theme: theme, hasFullAccess: full)
            let vc = UIViewController()
            vc.overrideUserInterfaceStyle = style
            panel.frame = CGRect(x: 0, y: 0, width: 390, height: KeyboardView.height(for: s) + SuggestionBarView.height)
            vc.view.addSubview(panel)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
            window.rootViewController = vc
            window.makeKeyAndVisible()
            panel.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(size: panel.bounds.size).image { panel.layer.render(in: $0.cgContext) }
            try? image.pngData()?.write(to: Self.outputDir.appendingPathComponent("\(name).png"))
        }
    }
}

