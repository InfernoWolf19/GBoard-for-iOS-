import XCTest

final class ClipboardStoreTests: XCTestCase {
    private var url: URL!
    private var clock = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() {
        super.setUp()
        url = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString).json")
        clock = Date(timeIntervalSince1970: 1_700_000_000)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        super.tearDown()
    }

    private func make(max: Int = 30, expiry: ClipExpiry = .day, maxLength: Int = 10_000) -> ClipboardStore {
        ClipboardStore(fileURL: url, maxItems: max, expiry: expiry, maxItemLength: maxLength, now: { [unowned self] in self.clock })
    }

    func testAddKeepsNewestFirstAndTrimsWhitespace() {
        let s = make()
        XCTAssertEqual(s.add("  first \n"), .added)
        clock += 1
        XCTAssertEqual(s.add("second"), .added)
        XCTAssertEqual(s.items.map(\.text), ["second", "first"])
    }

    func testEmptyAndWhitespaceAreRejected() {
        let s = make()
        XCTAssertEqual(s.add(""), .empty)
        XCTAssertEqual(s.add("  \n\t "), .empty)
        XCTAssertTrue(s.isEmpty)
    }

    func testDuplicateMovesToTopAndKeepsPin() {
        let s = make()
        s.add("alpha"); s.add("beta")
        let alpha = s.items.first { $0.text == "alpha" }!
        s.togglePin(id: alpha.id)
        clock += 10
        XCTAssertEqual(s.add("alpha"), .bumped)
        XCTAssertEqual(s.items.count, 2)
        XCTAssertEqual(s.items.first?.text, "alpha")
        XCTAssertTrue(s.items.first!.pinned, "dedupe must not unpin")
        XCTAssertEqual(s.items.first?.createdAt, clock)
    }

    func testPinnedShowFirstInDisplayOrder() {
        let s = make()
        s.add("a"); s.add("b"); s.add("c") // c, b, a
        s.togglePin(id: s.items.first { $0.text == "a" }!.id)
        XCTAssertEqual(s.displayItems().map(\.text), ["a", "c", "b"])
        XCTAssertEqual(s.displayItems(pinnedOnly: true).map(\.text), ["a"])
    }

    func testTogglePinTwiceUnpinsAndUnknownIdIsIgnored() {
        let s = make()
        s.add("a")
        let id = s.items[0].id
        XCTAssertEqual(s.togglePin(id: id), true)
        XCTAssertEqual(s.togglePin(id: id), false)
        XCTAssertNil(s.togglePin(id: UUID()))
    }

    func testCapDropsOldestUnpinnedButNeverPinned() {
        let s = make(max: 3)
        s.add("keep")
        s.togglePin(id: s.items[0].id)
        for i in 0..<6 { clock += 1; s.add("item \(i)") }
        XCTAssertEqual(s.items.filter { !$0.pinned }.map(\.text), ["item 5", "item 4", "item 3"])
        XCTAssertTrue(s.items.contains { $0.text == "keep" && $0.pinned })
    }

    func testConfigureShrinksTheCap() {
        let s = make(max: 10)
        for i in 0..<8 { clock += 1; s.add("n\(i)") }
        s.configure(maxItems: 2, expiry: .day)
        XCTAssertEqual(s.items.map(\.text), ["n7", "n6"])
    }

    func testPinLimit() {
        let s = make(max: 100)
        for i in 0..<(ClipboardStore.maxPinned + 1) { s.add("p\(i)") }
        var pinned = 0
        for item in s.items { if s.togglePin(id: item.id) == true { pinned += 1 } }
        XCTAssertEqual(pinned, ClipboardStore.maxPinned)
    }

    func testUnpinnedExpireButPinnedStay() {
        let s = make(expiry: .hour)
        s.add("old"); s.add("pinned old")
        s.togglePin(id: s.items.first { $0.text == "pinned old" }!.id)
        clock += 3599
        s.purgeExpired()
        XCTAssertEqual(s.items.count, 2, "not expired yet")
        clock += 2
        s.purgeExpired()
        XCTAssertEqual(s.items.map(\.text), ["pinned old"])
    }

    func testExpiryChoicesAndNever() {
        XCTAssertEqual(ClipExpiry.hour.seconds, 3600)
        XCTAssertEqual(ClipExpiry.day.seconds, 86_400)
        XCTAssertEqual(ClipExpiry.week.seconds, 604_800)
        XCTAssertNil(ClipExpiry.never.seconds)
        let s = make(expiry: .never)
        s.add("forever")
        clock += 86_400 * 365
        s.purgeExpired()
        XCTAssertEqual(s.items.count, 1)
    }

    func testExpiredItemsAreDroppedWhenLoading() {
        let s = make(expiry: .hour)
        s.add("stale")
        clock += 7200
        let reloaded = make(expiry: .hour)
        XCTAssertTrue(reloaded.isEmpty)
    }

    func testOverlongTextIsRejectedNotTruncated() {
        let s = make(maxLength: 10)
        XCTAssertEqual(s.add(String(repeating: "x", count: 11)), .tooLong)
        XCTAssertEqual(s.add(String(repeating: "x", count: 10)), .added)
        XCTAssertEqual(s.items[0].text.count, 10)
    }

    func testSensitiveAndConcealedAreNeverStored() {
        let s = make()
        XCTAssertEqual(s.add("482913"), .sensitive)
        XCTAssertEqual(s.add("Tr0ub4dor&3"), .sensitive)
        XCTAssertEqual(s.add("harmless text", concealed: true), .sensitive)
        XCTAssertTrue(s.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "nothing should have been written")
    }

    func testDeleteClearUnpinnedAndRemoveAll() {
        let s = make()
        s.add("a"); s.add("b"); s.add("c")
        s.togglePin(id: s.items.first { $0.text == "a" }!.id)
        s.delete(id: s.items.first { $0.text == "b" }!.id)
        XCTAssertEqual(Set(s.items.map(\.text)), ["a", "c"])
        s.clearUnpinned()
        XCTAssertEqual(s.items.map(\.text), ["a"])
        s.removeAll()
        XCTAssertTrue(s.isEmpty)
    }

    func testPersistenceRoundTrip() {
        let s = make()
        s.add("one"); clock += 1; s.add("two")
        s.togglePin(id: s.items.first { $0.text == "one" }!.id)
        let again = make()
        XCTAssertEqual(again.items, s.items)
        XCTAssertTrue(again.items.contains { $0.text == "one" && $0.pinned })
    }

    func testDeletionIsPersisted() {
        let s = make()
        s.add("gone")
        s.delete(id: s.items[0].id)
        XCTAssertTrue(make().isEmpty)
    }

    func testCorruptFileLoadsEmptyAndIsReplacedOnNextSave() throws {
        try Data([0xFF, 0x00, 0x13]).write(to: url)
        let s = make()
        XCTAssertTrue(s.isEmpty)
        XCTAssertEqual(s.add("fresh"), .added)
        XCTAssertEqual(make().items.map(\.text), ["fresh"])
    }

    func testOneDamagedItemDoesNotLoseTheRest() throws {
        let good = ClipItem(text: "good", createdAt: clock)
        let goodJSON = String(data: try JSONEncoder().encode(good), encoding: .utf8)!
        let json = #"{"version":1,"items":[{"nonsense":true},\#(goodJSON)]}"#
        try json.data(using: .utf8)!.write(to: url)
        XCTAssertEqual(make().items.map(\.text), ["good"])
    }

    func testWorksWithoutAFileURL() {
        let s = ClipboardStore(fileURL: nil, now: { [unowned self] in self.clock })
        XCTAssertEqual(s.add("memory only"), .added)
        XCTAssertEqual(s.items.count, 1)
    }

    func testDefaultLocationIsTheKeyboardsPrivateContainerNotTheAppGroup() throws {
        let path = try XCTUnwrap(ClipboardStore.defaultFileURL()).path
        XCTAssertTrue(path.contains("Application Support"), path)
        XCTAssertFalse(path.contains("AppGroup"), path)
        XCTAssertFalse(path.contains("group.com.example.openboard"), path)
    }
}
