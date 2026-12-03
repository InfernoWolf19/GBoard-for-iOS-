import XCTest
import UIKit

@MainActor private func findView(_ id: String, in root: UIView) -> UIView? {
    if root.accessibilityIdentifier == id { return root }
    for v in root.subviews { if let f = findView(id, in: v) { return f } }
    return nil
}

@MainActor private func hostInWindow(_ view: UIView, width: CGFloat, height: CGFloat) -> UIWindow {
    let vc = UIViewController()
    view.translatesAutoresizingMaskIntoConstraints = false
    vc.view.addSubview(view)
    NSLayoutConstraint.activate([
        view.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
        view.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
        view.topAnchor.constraint(equalTo: vc.view.topAnchor),
        view.heightAnchor.constraint(equalToConstant: height),
    ])
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: height + 20))
    window.rootViewController = vc
    window.makeKeyAndVisible()
    vc.view.layoutIfNeeded()
    return window
}

private final class BarRecorder: SuggestionBarDelegate, ToolbarViewDelegate {
    var taps: [ToolbarItemID] = []
    var suggestions: [String] = []
    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: String) { suggestions.append(suggestion) }
    func suggestionBar(_ bar: SuggestionBarView, didTap toolbarItem: ToolbarItemID) { taps.append(toolbarItem) }
    func toolbarView(_ toolbar: ToolbarView, didTap item: ToolbarItemID) { taps.append(item) }
}

@MainActor
final class ToolbarViewTests: XCTestCase {
    private var window: UIWindow!
    private let recorder = BarRecorder()

    private func makeToolbar(width: CGFloat, items: [ToolbarItemID] = ToolbarItemID.allCases) -> ToolbarView {
        let t = ToolbarView()
        t.delegate = recorder
        t.apply(theme: .light)
        t.setItems(items)
        window = hostInWindow(t, width: width, height: SuggestionBarView.height)
        t.layoutIfNeeded()
        return t
    }

    func testEveryButtonFiresItsOwnCallback() {
        let t = makeToolbar(width: 390)
        for item in ToolbarItemID.allCases where item != .ai {
            recorder.taps.removeAll()
            let b = try! XCTUnwrap(t.button(for: item), "\(item)")
            XCTAssertEqual(b.accessibilityIdentifier, "ob-tool-\(item.rawValue)")
            b.sendActions(for: .touchUpInside)
            XCTAssertEqual(recorder.taps, [item])
        }
    }

    func testAIButtonOpensAMenuInsteadOfACallback() {
        let t = makeToolbar(width: 390)
        t.setAIMenu(UIMenu(children: [UIAction(title: "Fix") { _ in }]))
        let b = try! XCTUnwrap(t.button(for: .ai))
        XCTAssertTrue(b.showsMenuAsPrimaryAction)
        XCTAssertNotNil(b.menu)
        b.sendActions(for: .touchUpInside)
        XCTAssertTrue(recorder.taps.isEmpty)
    }

    func testAIMenuSetBeforeItemsStillReachesTheButton() {
        let t = ToolbarView()
        t.setAIMenu(UIMenu(children: [UIAction(title: "Fix") { _ in }]))
        t.setItems([.clipboard, .ai])
        XCTAssertNotNil(t.button(for: .ai)?.menu)
    }

    func testButtonsAreEvenlySizedAtLeast44AndFullHeight() {
        for width in [320, 375, 390, 430] as [CGFloat] {
            let t = makeToolbar(width: width - SuggestionBarView.toggleWidth)
            let frames = t.items.map { t.button(for: $0)!.frame }
            for f in frames {
                XCTAssertGreaterThanOrEqual(f.width, 44, "width \(width)")
                XCTAssertEqual(f.height, SuggestionBarView.height, accuracy: 0.5)
            }
            XCTAssertEqual(Set(frames.map { round($0.width) }).count, 1, "equal widths at \(width)")
        }
    }

    /// No dead zones: every point along the row belongs to exactly the button whose cell it is in.
    func testEveryPointOfTheRowHitsTheRightButton() {
        for width in [320, 390, 430] as [CGFloat] {
            let t = makeToolbar(width: width - SuggestionBarView.toggleWidth)
            let items = t.items
            let cell = max(ToolbarView.minButtonWidth, t.bounds.width / CGFloat(items.count))
            var x: CGFloat = 0.5
            while x < min(t.bounds.width, cell * CGFloat(items.count)) {
                for y in [1, 22, 43] as [CGFloat] {
                    let hit = t.hitTest(CGPoint(x: x, y: y), with: nil)
                    let expected = items[min(items.count - 1, Int(x / cell))]
                    XCTAssertEqual(hit?.accessibilityIdentifier, "ob-tool-\(expected.rawValue)", "x \(x) y \(y) width \(width)")
                }
                x += 2
            }
        }
    }

    func testChangingItemsRebuildsTheRow() {
        let t = makeToolbar(width: 354, items: [.clipboard, .emoji])
        XCTAssertEqual(t.items, [.clipboard, .emoji])
        t.setItems([.cursor, .paste, .clipboard])
        XCTAssertEqual(t.items, [.cursor, .paste, .clipboard])
        XCTAssertNil(t.button(for: .emoji))
    }

    // MARK: - Suggestion bar integration

    private func makeBar(width: CGFloat = 390) -> SuggestionBarView {
        let bar = SuggestionBarView()
        bar.delegate = recorder
        bar.apply(theme: .light)
        bar.toolbar.setItems(ToolbarLayout.visibleItems(ToolbarLayout.defaultEntries))
        bar.toolbarAvailable = true
        bar.update(["hello", "help", "helmet"])
        window = hostInWindow(bar, width: width, height: SuggestionBarView.height)
        return bar
    }

    func testToggleSwapsSuggestionsForTheToolbarAndBack() throws {
        let bar = makeBar()
        let toggle = try XCTUnwrap(findView("ob-toolbar-toggle", in: bar) as? UIButton)
        let slot = try XCTUnwrap(findView("ob-suggestion-0", in: bar))
        XCTAssertFalse(bar.isToolbarOpen)
        XCTAssertTrue(bar.toolbar.isHidden)
        XCTAssertFalse(slot.superview!.isHidden)

        toggle.sendActions(for: .touchUpInside)
        XCTAssertTrue(bar.isToolbarOpen)
        XCTAssertFalse(bar.toolbar.isHidden)

        bar.setToolbarOpen(false, animated: false)
        XCTAssertFalse(bar.isToolbarOpen)
        XCTAssertTrue(bar.toolbar.isHidden)
        XCTAssertFalse(slot.superview!.isHidden)
        XCTAssertEqual(bar.toolbar.alpha, 0)
    }

    func testOpenToolbarForwardsTapsAndHidesSuggestionSlots() throws {
        let bar = makeBar()
        bar.setToolbarOpen(true, animated: false)
        let slot = try XCTUnwrap(findView("ob-suggestion-0", in: bar))
        XCTAssertTrue(slot.superview!.isHidden, "suggestion slots must not receive touches while the toolbar is open")
        bar.layoutIfNeeded()
        bar.toolbar.button(for: .clipboard)?.sendActions(for: .touchUpInside)
        bar.toolbar.button(for: .cursor)?.sendActions(for: .touchUpInside)
        XCTAssertEqual(recorder.taps, [.clipboard, .cursor])
    }

    func testToolbarOccupiesTheBarRightOfTheToggleAndTheToggleIsAFullHeightTarget() throws {
        let bar = makeBar()
        bar.setToolbarOpen(true, animated: false)
        bar.layoutIfNeeded()
        let toggle = try XCTUnwrap(findView("ob-toolbar-toggle", in: bar))
        XCTAssertGreaterThanOrEqual(toggle.frame.width, 36)
        XCTAssertEqual(toggle.frame.height, SuggestionBarView.height, accuracy: 0.5)
        XCTAssertEqual(bar.toolbar.frame.minX, toggle.frame.maxX, accuracy: 0.5)
        XCTAssertEqual(bar.toolbar.frame.maxX, bar.bounds.width, accuracy: 0.5)
        XCTAssertTrue(bar.hitTest(CGPoint(x: 10, y: 22), with: nil) === toggle)
    }

    func testToolbarCannotOpenWhenEveryButtonIsHidden() throws {
        let bar = makeBar()
        bar.toolbarAvailable = false
        bar.setToolbarOpen(true, animated: false)
        XCTAssertFalse(bar.isToolbarOpen)
        XCTAssertTrue(try XCTUnwrap(findView("ob-toolbar-toggle", in: bar)).isHidden)
    }

    func testSuggestionsStillWorkWithTheToggleBesideThem() throws {
        let bar = makeBar()
        let slot = try XCTUnwrap(findView("ob-suggestion-1", in: bar) as? UIButton)
        slot.sendActions(for: .touchUpInside)
        XCTAssertEqual(recorder.suggestions, ["help"])
        let first = try XCTUnwrap(findView("ob-suggestion-0", in: bar))
        XCTAssertGreaterThanOrEqual(first.convert(first.bounds, to: bar).minX, SuggestionBarView.toggleWidth - 0.5)
    }
}
