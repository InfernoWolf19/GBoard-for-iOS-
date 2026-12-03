import XCTest
import UIKit

/// Renders the toolbar, clipboard, snippets and cursor panels to PNGs (CI uploads them in the `screenshots` artifact)
/// so the layout can be checked by eye. Note: the system Paste button (UIPasteControl) is drawn by iOS in a
/// secure remote layer and may be blank in these software renders.
@MainActor
final class ToolbarScreenshotTests: XCTestCase {
    private enum Content { case keys, trackpadKeys, clipboard(items: Bool, fullAccess: Bool), snippets(Bool), cursor }

    private func sampleStore() -> ClipboardStore {
        let store = ClipboardStore(fileURL: nil)
        store.add("Thanks so much! I'll send the report over this afternoon, once the numbers are checked.")
        store.add("Flight BA 249 lands 06:40, Terminal 5")
        store.add("https://example.com/some/long/path?with=query&and=more")
        store.add("Meet at the café on Friday at 7pm")
        store.add("123 Elm Street, Apt 4B, Springfield")
        store.togglePin(id: store.items.first { $0.text.hasPrefix("123 Elm") }!.id)
        return store
    }

    private func render(_ name: String, _ content: Content, style: UIUserInterfaceStyle, width: CGFloat = 390,
                        toolbarOpen: Bool = false) {
        var settings = KeyboardSettings()
        settings.shortcuts = [TextShortcut(trigger: "omw", expansion: "On my way!"),
                              TextShortcut(trigger: "addr", expansion: "12 High Street, London"),
                              TextShortcut(trigger: "sig", expansion: "Best regards, Sam")]
        settings.pinnedPhrases = ["Thanks, talk soon!", "Could you send that over when you get a chance?"]
        let theme = Theme.resolve(settings: settings, style: style)
        let height = KeyboardView.height(for: settings)

        let bar = SuggestionBarView()
        bar.apply(theme: theme)
        bar.toolbar.setItems(ToolbarLayout.visibleItems(settings.toolbarItems))
        bar.toolbarAvailable = true
        bar.update(["hello", "help", "helmet"])
        bar.setMenu([("Fix spelling", {})])

        let body: UIView
        switch content {
        case .keys, .trackpadKeys:
            let kb = KeyboardView()
            kb.showsGlobeKey = true
            kb.apply(settings: settings, theme: theme)
            body = kb
        case .clipboard(let items, let fullAccess):
            let p = ClipboardPanelView()
            p.store = items ? sampleStore() : ClipboardStore(fileURL: nil)
            p.apply(theme: theme)
            p.prepareForDisplay(hasFullAccess: fullAccess, hasNewClipboardText: items)
            body = p
        case .snippets(let filled):
            let p = SnippetsPanelView()
            p.apply(theme: theme)
            if filled { p.setContent(shortcuts: settings.shortcuts, pinnedPhrases: settings.pinnedPhrases) }
            else { p.setContent(shortcuts: [], pinnedPhrases: []) }
            body = p
        case .cursor:
            let p = CursorPadView()
            p.apply(theme: theme)
            body = p
        }

        let stack = UIStackView(arrangedSubviews: [bar, body])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.heightAnchor.constraint(equalToConstant: SuggestionBarView.height).isActive = true
        if !(body is KeyboardView) { body.heightAnchor.constraint(equalToConstant: height).isActive = true }

        let vc = UIViewController()
        vc.overrideUserInterfaceStyle = style
        vc.view.backgroundColor = theme.background.uiColor
        vc.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: vc.view.topAnchor),
            stack.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
        ])
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 500))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.layoutIfNeeded()
        if toolbarOpen { bar.setToolbarOpen(true, animated: false) }
        if case .trackpadKeys = content, let kb = body as? KeyboardView {
            let space = kb.keyViews.first { $0.action == .space }!
            let r = space.superview!.convert(space.frame, to: kb)
            kb.touchBegan(id: 1, at: CGPoint(x: r.midX, y: r.midY))
            kb.fireTrackpadHold(id: 1)
        }
        vc.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        if case .clipboard = content {
            var lines: [String] = []
            func dump(_ v: UIView, _ depth: Int) {
                lines.append(String(repeating: "  ", count: depth) + "\(type(of: v)) id=\(v.accessibilityIdentifier ?? "-") frame=\(v.frame) hidden=\(v.isHidden)")
                for c in v.subviews { dump(c, depth + 1) }
            }
            dump(stack, 0)
            try? lines.joined(separator: "\n").write(to: ScreenshotTests.outputDir.appendingPathComponent("debug-\(name).txt"), atomically: true, encoding: .utf8)
        }
        let size = CGSize(width: width, height: stack.frame.height)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in vc.view.layer.render(in: ctx.cgContext) }
        if let data = image.pngData() {
            try? data.write(to: ScreenshotTests.outputDir.appendingPathComponent("\(name).png"))
        }
        if case .trackpadKeys = content, let kb = body as? KeyboardView { kb.touchCancelled(id: 1) }
    }

    func testRenderToolbarAndPanels() {
        for (suffix, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            render("20-toolbar-closed-\(suffix)", .keys, style: style)
            render("21-toolbar-open-\(suffix)", .keys, style: style, toolbarOpen: true)
            render("22-clipboard-items-\(suffix)", .clipboard(items: true, fullAccess: true), style: style, toolbarOpen: true)
            render("23-clipboard-empty-\(suffix)", .clipboard(items: false, fullAccess: true), style: style, toolbarOpen: true)
            render("24-clipboard-nofullaccess-\(suffix)", .clipboard(items: false, fullAccess: false), style: style, toolbarOpen: true)
            render("25-cursorpad-\(suffix)", .cursor, style: style, toolbarOpen: true)
            render("26-snippets-\(suffix)", .snippets(true), style: style, toolbarOpen: true)
            render("27-snippets-empty-\(suffix)", .snippets(false), style: style, toolbarOpen: true)
            render("28-trackpad-active-\(suffix)", .trackpadKeys, style: style)
        }
        render("29-toolbar-open-320", .keys, style: .light, width: 320, toolbarOpen: true)
        render("30-clipboard-320", .clipboard(items: true, fullAccess: true), style: .light, width: 320, toolbarOpen: true)
        render("31-toolbar-open-430", .keys, style: .dark, width: 430, toolbarOpen: true)
    }
}
