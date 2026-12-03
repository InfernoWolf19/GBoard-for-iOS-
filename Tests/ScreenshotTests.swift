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
        bar.heightAnchor.constraint(equalToConstant: 44).isActive = true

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
        let image = renderer.image { _ in
            vc.view.drawHierarchy(in: CGRect(x: 0, y: 0, width: width, height: height), afterScreenUpdates: true)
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
}
