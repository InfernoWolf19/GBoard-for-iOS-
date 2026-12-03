import XCTest
import UIKit

final class ToolbarModelTests: XCTestCase {
    func testDefaultOrderAndVisibility() {
        let d = ToolbarLayout.defaultEntries
        XCTAssertEqual(d.compactMap(\.item), ToolbarItemID.allCases)
        XCTAssertEqual(ToolbarLayout.visibleItems(d), [.clipboard, .snippets, .emoji, .cursor, .ai, .paste, .settings])
        XCTAssertFalse(d.first { $0.id == "copy" }!.visible, "copy is opt-in")
    }

    func testEveryItemHasATitleAndSymbol() {
        for item in ToolbarItemID.allCases {
            XCTAssertFalse(item.title.isEmpty)
            XCTAssertNotNil(UIImage(systemName: item.symbol), "missing SF Symbol \(item.symbol)")
        }
    }

    func testReorder() {
        let d = ToolbarLayout.defaultEntries
        XCTAssertEqual(ToolbarLayout.moved(d, from: [0], to: 3).compactMap(\.item),
                       [.snippets, .emoji, .clipboard, .cursor, .ai, .paste, .copy, .settings])
        XCTAssertEqual(ToolbarLayout.moved(d, from: [3], to: 0).first?.item, .cursor)
        XCTAssertEqual(ToolbarLayout.moved(d, from: [0], to: d.count).last?.item, .clipboard)
        XCTAssertEqual(ToolbarLayout.moved(d, from: [0, 1], to: 4).compactMap(\.item).prefix(4),
                       [.emoji, .cursor, .clipboard, .snippets])
        XCTAssertEqual(ToolbarLayout.moved(d, from: [2], to: 2), d, "dropping in place changes nothing")
        XCTAssertEqual(ToolbarLayout.moved(d, from: [99], to: 0), d, "out of range index is ignored")
    }

    func testHidingRemovesFromVisibleButKeepsPosition() {
        var d = ToolbarLayout.defaultEntries
        d[1].visible = false // snippets
        XCTAssertEqual(ToolbarLayout.visibleItems(d), [.clipboard, .emoji, .cursor, .ai, .paste, .settings])
        XCTAssertEqual(d[1].item, .snippets)
        for i in d.indices { d[i].visible = false }
        XCTAssertTrue(ToolbarLayout.visibleItems(d).isEmpty)
    }

    func testNormalizeDropsUnknownAndDuplicatesAndAppendsMissing() {
        var weird = [ToolbarEntry(.emoji), ToolbarEntry(.clipboard, visible: false), ToolbarEntry(.emoji)]
        weird.insert(try! JSONDecoder().decode(ToolbarEntry.self, from: #"{"id":"teleport"}"#.data(using: .utf8)!), at: 1)
        let n = ToolbarLayout.normalized(weird)
        XCTAssertEqual(n.compactMap(\.item), [.emoji, .clipboard, .snippets, .cursor, .ai, .paste, .copy, .settings])
        XCTAssertFalse(n[1].visible, "user's choice survives")
        XCTAssertEqual(n.count, Set(n.map(\.id)).count)
    }

    func testSettingsDefaultsAndRoundTrip() throws {
        XCTAssertEqual(KeyboardSettings().toolbarItems, ToolbarLayout.defaultEntries)
        var s = KeyboardSettings()
        s.toolbarItems = ToolbarLayout.moved(s.toolbarItems, from: [4], to: 0)
        s.toolbarItems[2].visible = false
        s.pinnedPhrases = ["See you soon", "Thanks!"]
        s.clipboardExpiry = .week
        s.clipboardMaxItems = 55
        s.clipboardClearToken = 3
        s.spaceTrackpad = false
        let back = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        XCTAssertEqual(back.toolbarItems.first?.item, .ai)
    }

    func testOldSettingsWithoutNewKeysGetDefaults() throws {
        let s = try JSONDecoder().decode(KeyboardSettings.self, from: #"{"themeID":"dark"}"#.data(using: .utf8)!)
        XCTAssertEqual(s.toolbarItems, ToolbarLayout.defaultEntries)
        XCTAssertEqual(s.clipboardExpiry, .day)
        XCTAssertEqual(s.clipboardMaxItems, 30)
        XCTAssertTrue(s.spaceTrackpad)
        XCTAssertTrue(s.pinnedPhrases.isEmpty)
    }

    func testTolerantDecodeOfDamagedToolbarSetting() throws {
        // Wrong type entirely -> default list.
        var s = try JSONDecoder().decode(KeyboardSettings.self, from: #"{"toolbarItems":"oops","clipboardExpiry":"fortnight"}"#.data(using: .utf8)!)
        XCTAssertEqual(s.toolbarItems, ToolbarLayout.defaultEntries)
        XCTAssertEqual(s.clipboardExpiry, .day, "unknown expiry falls back")
        // Unknown ids dropped, missing visible flag = visible, missing buttons appended.
        s = try JSONDecoder().decode(KeyboardSettings.self,
            from: #"{"toolbarItems":[{"id":"cursor"},{"id":"nope","visible":true},{"id":"emoji","visible":false}],"clipboardMaxItems":100000}"#.data(using: .utf8)!)
        XCTAssertEqual(s.toolbarItems.prefix(2).compactMap(\.item), [.cursor, .emoji])
        XCTAssertTrue(s.toolbarItems[0].visible)
        XCTAssertFalse(s.toolbarItems[1].visible)
        XCTAssertEqual(Set(s.toolbarItems.compactMap(\.item)), Set(ToolbarItemID.allCases))
        XCTAssertEqual(s.clipboardMaxItems, 200, "absurd limits are clamped")
    }
}
