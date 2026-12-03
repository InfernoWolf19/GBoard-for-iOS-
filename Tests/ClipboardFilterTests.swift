import XCTest
import UIKit

final class ClipboardFilterTests: XCTestCase {
    func testOneTimeCodesAndPinsAreSensitive() {
        for s in ["482913", "1234", "12345678", "482 913", "482-913", "  7731  "] {
            XCTAssertTrue(ClipboardFilter.isSensitive(s), s)
        }
    }

    func testCardNumbersNeedAValidLuhnChecksum() {
        XCTAssertTrue(ClipboardFilter.isSensitive("4242 4242 4242 4242"))
        XCTAssertTrue(ClipboardFilter.isSensitive("4242-4242-4242-4242"))
        XCTAssertFalse(ClipboardFilter.isSensitive("4242 4242 4242 4243"))
    }

    func testKnownSecretFormats() {
        let secrets = ["sk-abcdefghijklmnopqrstuvwxyz123456",
                       "ghp_abcdefghijklmnopqrstuvwxyz0123456789",
                       "AKIAIOSFODNN7EXAMPLE",
                       "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.dBjftJeZ4CVPmB92K27uhbUJU1p1r",
                       "-----BEGIN RSA PRIVATE KEY-----\nMIIE"]
        for s in secrets { XCTAssertTrue(ClipboardFilter.isSensitive(s), s) }
    }

    func testPasswordLookingTokens() {
        for s in ["Tr0ub4dor&3", "Passw0rd", "xK9#mP2$vL8@", "correcthorse9!"] {
            XCTAssertTrue(ClipboardFilter.isSensitive(s), s)
        }
    }

    func testOrdinaryTextIsKept() {
        let ok = ["Hello world", "Meeting at 3pm tomorrow, room 4", "https://example.com/path?x=1&y=2",
                  "john.doe1@example.com", "correct horse battery staple", "12345678901",
                  "Call me at 555 1234 when you land", "OpenBoard", "www.example.com/Page_1",
                  "Dear Sam,\nThanks for the update.\nBest, Alex"]
        for s in ok { XCTAssertFalse(ClipboardFilter.isSensitive(s), s) }
    }

    func testEmptyIsNotSensitive() { XCTAssertFalse(ClipboardFilter.isSensitive("   ")) }

    // MARK: - ClipboardCapture against a private (named) pasteboard, so the test never touches the real clipboard.

    func testConcealedTypeDetection() {
        XCTAssertTrue(ClipboardCapture.isConcealed(typeIdentifiers: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertTrue(ClipboardCapture.isConcealed(typeIdentifiers: ["org.nspasteboard.TransientType"]))
        XCTAssertFalse(ClipboardCapture.isConcealed(typeIdentifiers: ["public.utf8-plain-text"]))
    }

    func testSaveFromPasteboard() {
        let pb = UIPasteboard.withUniqueName()
        let store = ClipboardStore(fileURL: nil)
        XCTAssertEqual(ClipboardCapture.save(from: pb, into: store), .nothingToSave)
        pb.string = "a copied sentence"
        XCTAssertEqual(ClipboardCapture.save(from: pb, into: store), .saved)
        XCTAssertEqual(ClipboardCapture.save(from: pb, into: store), .alreadySaved)
        XCTAssertEqual(store.items.map(\.text), ["a copied sentence"])
        pb.string = "482913"
        XCTAssertEqual(ClipboardCapture.save(from: pb, into: store), .sensitive)
        XCTAssertEqual(store.items.count, 1)
    }

    func testConcealedPasteboardItemIsNotSaved() {
        let pb = UIPasteboard.withUniqueName()
        pb.setItems([["public.utf8-plain-text": "not a password to look at",
                      ClipboardFilter.concealedType: "1"]], options: [:])
        let store = ClipboardStore(fileURL: nil)
        XCTAssertEqual(ClipboardCapture.save(from: pb, into: store), .sensitive)
        XCTAssertTrue(store.isEmpty)
    }

    func testNewTextDetectionUsesChangeCount() {
        let pb = UIPasteboard.withUniqueName()
        pb.string = "hello there"
        XCTAssertTrue(ClipboardCapture.hasNewText(in: pb, lastSeenChangeCount: -1))
        XCTAssertFalse(ClipboardCapture.hasNewText(in: pb, lastSeenChangeCount: pb.changeCount))
    }
}
