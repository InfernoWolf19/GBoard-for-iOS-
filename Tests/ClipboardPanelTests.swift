import XCTest
import UIKit

@MainActor private func panelWindow(_ view: UIView, width: CGFloat = 390, height: CGFloat = 218) -> UIWindow {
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

@MainActor private func descendant(_ id: String, in root: UIView) -> UIView? {
    if root.accessibilityIdentifier == id { return root }
    for v in root.subviews { if let f = descendant(id, in: v) { return f } }
    return nil
}

private final class ClipDelegate: ClipboardPanelDelegate {
    var selected: [String] = []
    var pasted: [(String, Bool)] = []
    var saveRequests = 0
    var backs = 0
    var onPaste: (() -> Void)?
    func clipboardPanel(_ panel: ClipboardPanelView, didSelect text: String) { selected.append(text) }
    func clipboardPanel(_ panel: ClipboardPanelView, didPaste text: String, concealed: Bool) { pasted.append((text, concealed)); onPaste?() }
    func clipboardPanelDidRequestSave(_ panel: ClipboardPanelView) { saveRequests += 1 }
    func clipboardPanelDidTapBack(_ panel: ClipboardPanelView) { backs += 1 }
}

@MainActor
final class ClipboardPanelTests: XCTestCase {
    private var window: UIWindow!
    private let delegate = ClipDelegate()
    private var store: ClipboardStore!
    private var panel: ClipboardPanelView!

    override func setUp() {
        super.setUp()
        store = ClipboardStore(fileURL: nil)
        store.add("third"); store.add("second"); store.add("first")
        panel = ClipboardPanelView()
        panel.delegate = delegate
        panel.store = store
        panel.apply(theme: .light)
        window = panelWindow(panel)
        panel.prepareForDisplay(hasFullAccess: true, hasNewClipboardText: false)
        settle()
    }

    /// Forces the table to create its visible cells.
    private func settle() {
        panel.layoutIfNeeded()
        panel.table.setNeedsLayout()
        panel.table.layoutIfNeeded()
    }

    private func rowCount() -> Int { panel.table.numberOfRows(inSection: 0) }

    func testListsClipsAndTappingARowInsertsIt() {
        XCTAssertEqual(rowCount(), 3)
        panel.tableView(panel.table, didSelectRowAt: IndexPath(row: 0, section: 0))
        panel.tableView(panel.table, didSelectRowAt: IndexPath(row: 2, section: 0))
        XCTAssertEqual(delegate.selected, ["first", "third"])
    }

    func testPinButtonPinsAndMovesTheClipToTheTop() throws {
        settle()
        let pin = try XCTUnwrap(descendant("ob-clip-pin-2", in: panel) as? UIButton) // "third"
        pin.obFire(.touchUpInside)
        XCTAssertEqual(store.displayItems().first?.text, "third")
        XCTAssertTrue(store.displayItems().first!.pinned)
        settle()
        XCTAssertEqual(panel.table.numberOfRows(inSection: 0), 3)
        XCTAssertEqual(try XCTUnwrap(descendant("ob-clip-pin-0", in: panel) as? UIButton).accessibilityLabel, "Unpin")
    }

    func testDeleteButtonRemovesTheClip() throws {
        settle()
        let del = try XCTUnwrap(descendant("ob-clip-delete-0", in: panel) as? UIButton)
        del.obFire(.touchUpInside)
        XCTAssertEqual(store.items.map(\.text), ["second", "third"])
        XCTAssertEqual(rowCount(), 2)
    }

    func testClearAllKeepsPinnedClips() throws {
        store.togglePin(id: store.items.first { $0.text == "second" }!.id)
        panel.reload()
        let clear = try XCTUnwrap(descendant("ob-clip-clear", in: panel) as? UIButton)
        XCTAssertTrue(clear.isEnabled)
        clear.obFire(.touchUpInside)
        XCTAssertEqual(store.items.map(\.text), ["second"])
        XCTAssertFalse(clear.isEnabled, "nothing left to clear")
    }

    func testPinnedFilter() throws {
        store.togglePin(id: store.items.first { $0.text == "second" }!.id)
        let filter = try XCTUnwrap(descendant("ob-clip-filter", in: panel) as? UISegmentedControl)
        filter.selectedSegmentIndex = 1
        filter.obFire(.valueChanged)
        XCTAssertEqual(rowCount(), 1)
        filter.selectedSegmentIndex = 0
        filter.obFire(.valueChanged)
        XCTAssertEqual(rowCount(), 3)
    }

    func testEmptyStateShowsAHintInsteadOfABlankList() {
        store.removeAll()
        panel.reload()
        XCTAssertEqual(rowCount(), 0)
        let label = panel.table.backgroundView as? UILabel
        XCTAssertEqual(label?.isHidden, false)
        XCTAssertTrue(label?.text?.contains("Nothing saved yet") ?? false)
    }

    func testWithoutFullAccessAFriendlyExplanationReplacesTheList() throws {
        panel.prepareForDisplay(hasFullAccess: false, hasNewClipboardText: false)
        panel.layoutIfNeeded()
        let note = try XCTUnwrap(descendant("ob-clip-noaccess", in: panel))
        XCTAssertFalse(note.isHidden)
        XCTAssertTrue(panel.table.isHidden)
        XCTAssertTrue(try XCTUnwrap(descendant("ob-clip-save", in: panel)).superview!.isHidden, "no controls that can't work")
        XCTAssertEqual(try XCTUnwrap(descendant("ob-clip-back", in: panel) as? UIButton).isHidden, false, "ABC always works")
        panel.prepareForDisplay(hasFullAccess: true, hasNewClipboardText: false)
        XCTAssertTrue(note.isHidden)
        XCTAssertFalse(panel.table.isHidden)
    }

    func testSaveAndBackButtonsCallTheDelegate() throws {
        try XCTUnwrap(descendant("ob-clip-save", in: panel) as? UIButton).obFire(.touchUpInside)
        try XCTUnwrap(descendant("ob-clip-back", in: panel) as? UIButton).obFire(.touchUpInside)
        XCTAssertEqual(delegate.saveRequests, 1)
        XCTAssertEqual(delegate.backs, 1)
    }

    func testSystemPasteDeliversTheTextToTheDelegate() {
        let done = expectation(description: "pasted")
        delegate.onPaste = { done.fulfill() }
        panel.paste(itemProviders: [NSItemProvider(object: "pasted text" as NSString)])
        wait(for: [done], timeout: 10) // item providers load asynchronously; CI runners can be slow
        XCTAssertEqual(delegate.pasted.first?.0, "pasted text")
        XCTAssertEqual(delegate.pasted.first?.1, false)
    }

    func testSystemPasteOfAConcealedItemIsFlagged() {
        let provider = NSItemProvider(object: "hunter two" as NSString)
        provider.registerDataRepresentation(forTypeIdentifier: ClipboardFilter.concealedType, visibility: .all) { completion in
            completion(Data("1".utf8), nil); return nil
        }
        let done = expectation(description: "pasted")
        delegate.onPaste = { done.fulfill() }
        panel.paste(itemProviders: [provider])
        wait(for: [done], timeout: 10) // item providers load asynchronously; CI runners can be slow
        XCTAssertEqual(delegate.pasted.first?.1, true)
    }

    func testPanelHasTheSystemPasteControl() {
        XCTAssertNotNil(descendant("ob-clip-paste", in: panel) as? UIPasteControl)
    }

    func testRowsFillTheWidthAndFitInsideThePanel() throws {
        settle()
        let cell = try XCTUnwrap(descendant("ob-clip-row-0", in: panel))
        let f = cell.convert(cell.bounds, to: panel)
        XCTAssertEqual(f.width, panel.bounds.width, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(f.height, 44)
        XCTAssertLessThanOrEqual(panel.table.frame.maxY, panel.bounds.height - PanelBottomBar.height + 0.5)
    }
}

private final class PadRecorder: CursorPadDelegate {
    var moves: [CursorMove] = []
    var deletes = 0
    var backs = 0
    func cursorPad(_ pad: CursorPadView, didRequest move: CursorMove) { moves.append(move) }
    func cursorPadDidTapDelete(_ pad: CursorPadView) { deletes += 1 }
    func cursorPadDidTapBack(_ pad: CursorPadView) { backs += 1 }
}

@MainActor
final class CursorPadTests: XCTestCase {
    private var window: UIWindow!
    private let recorder = PadRecorder()
    private var pad: CursorPadView!

    override func setUp() {
        super.setUp()
        pad = CursorPadView()
        pad.delegate = recorder
        pad.apply(theme: .light)
        window = panelWindow(pad)
        pad.layoutIfNeeded()
    }

    func testEveryButtonFiresItsMoveOnPress() {
        let expected: [CursorMove] = [.wordLeft, .up, .wordRight, .left, .right, .lineStart, .down, .lineEnd]
        for move in expected {
            let b = try! XCTUnwrap(pad.button(for: .move(move)))
            b.obFire(.touchDown)
            b.obFire(.touchUpInside)
        }
        XCTAssertEqual(recorder.moves, expected)
        let del = try! XCTUnwrap(pad.button(for: .delete))
        del.obFire(.touchDown)
        del.obFire(.touchUpInside)
        XCTAssertEqual(recorder.deletes, 1)
    }

    func testHoldingRepeatsAndReleasingStops() throws {
        let b = try XCTUnwrap(pad.button(for: .move(.left)))
        b.obFire(.touchDown)
        XCTAssertTrue(pad.isRepeating)
        RunLoop.current.run(until: Date().addingTimeInterval(0.75))
        XCTAssertGreaterThan(recorder.moves.count, 2, "repeats while held")
        b.obFire(.touchUpOutside)
        XCTAssertFalse(pad.isRepeating)
        let n = recorder.moves.count
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(recorder.moves.count, n, "stops after release")
    }

    func testNoDeadZonesAboveTheBottomBar() {
        let area = pad.bounds.height - PanelBottomBar.height
        var misses = 0
        var y: CGFloat = 0.5
        while y < area {
            var x: CGFloat = 0.5
            while x < pad.bounds.width {
                if !(pad.hitTest(CGPoint(x: x, y: y), with: nil) is CursorPadButton) { misses += 1 }
                x += 2
            }
            y += 2
        }
        XCTAssertEqual(misses, 0)
    }

    func testButtonsAreBigEnough() {
        for b in pad.buttons {
            XCTAssertGreaterThanOrEqual(b.frame.width, 80)
            XCTAssertGreaterThanOrEqual(b.frame.height, 44)
        }
        XCTAssertEqual(pad.buttons.count, 9)
    }

    func testBackButton() throws {
        try XCTUnwrap(descendant("ob-cursor-back", in: pad) as? UIButton).obFire(.touchUpInside)
        XCTAssertEqual(recorder.backs, 1)
    }
}

private final class SnippetRecorder: SnippetsPanelDelegate {
    var inserted: [String] = []
    var backs = 0
    func snippetsPanel(_ panel: SnippetsPanelView, didSelect text: String) { inserted.append(text) }
    func snippetsPanelDidTapBack(_ panel: SnippetsPanelView) { backs += 1 }
}

@MainActor
final class SnippetsPanelTests: XCTestCase {
    private var window: UIWindow!
    private let recorder = SnippetRecorder()
    private var panel: SnippetsPanelView!

    override func setUp() {
        super.setUp()
        panel = SnippetsPanelView()
        panel.delegate = recorder
        panel.apply(theme: .light)
        window = panelWindow(panel)
    }

    func testPhrasesThenShortcutsAndTapInsertsTheExpansion() {
        panel.setContent(shortcuts: [TextShortcut(trigger: "omw", expansion: "On my way!"),
                                     TextShortcut(trigger: "", expansion: "ignored"),
                                     TextShortcut(trigger: "x", expansion: "")],
                         pinnedPhrases: ["See you soon", "  "])
        panel.layoutIfNeeded()
        XCTAssertEqual(panel.table.numberOfSections, 2)
        XCTAssertEqual(panel.table.numberOfRows(inSection: 0), 1)
        XCTAssertEqual(panel.table.numberOfRows(inSection: 1), 1)
        panel.tableView(panel.table, didSelectRowAt: IndexPath(row: 0, section: 1))
        panel.tableView(panel.table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(recorder.inserted, ["On my way!", "See you soon"])
    }

    func testEmptyStatePointsToTheApp() {
        panel.setContent(shortcuts: [], pinnedPhrases: [])
        XCTAssertEqual(panel.table.numberOfSections, 0)
        let label = panel.table.backgroundView as? UILabel
        XCTAssertEqual(label?.isHidden, false)
        XCTAssertTrue(label?.text?.contains("OpenBoard app") ?? false)
    }

    func testBackButton() throws {
        try XCTUnwrap(descendant("ob-snippets-back", in: panel) as? UIButton).obFire(.touchUpInside)
        XCTAssertEqual(recorder.backs, 1)
    }
}
