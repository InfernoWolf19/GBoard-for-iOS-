import XCTest

/// Glide typing, toolbar, panels, cursor tools and the space-bar trackpad on the REAL keyboard extension.
final class KeyboardFeaturesEndToEndTests: KeyboardUITestCase {

    // MARK: - Glide typing (one continuous finger path through key centres)

    /// Slow on purpose: the CI simulator renders few frames per second and KeyboardView only sees one touchesMoved per
    /// frame, so a fast swipe loses its corners (observed: 'hello' became 'Ho'). A real device samples at 60-120 Hz.
    private static let glideSeconds: TimeInterval = 2.5

    private func centre(_ ch: Character) -> CGPoint {
        let f = key(String(ch)).frame
        return CGPoint(x: f.midX, y: f.midY)
    }

    /// Waypoints through the key centres of `word`, densified (a real finger reports a touch every few points).
    private func path(for word: String) -> [CGPoint] {
        var letters: [Character] = []
        for ch in word where ch != letters.last { letters.append(ch) } // "ll": the finger just pauses on l
        let centres = letters.map { centre($0) }
        var out: [CGPoint] = [centres[0]]
        for (a, b) in zip(centres, centres.dropFirst()) {
            let steps = max(2, Int(hypot(b.x - a.x, b.y - a.y) / 8))
            for i in 1...steps {
                let t = CGFloat(i) / CGFloat(steps)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return out
    }

    /// DEBUG builds of the keyboard publish what the decoder saw (points received, swept keys, top candidates).
    private func glideDebug() -> String {
        let e = element(ids: ["ob-debug-glide"])
        return e.exists ? e.label : "(ob-debug-glide not present)"
    }

    private func glideAndExpect(_ word: String, inserted: String) {
        XCTAssertTrue(key("h").waitForExistence(timeout: 5))
        let p = path(for: word)
        note("glide-path-\(word)", "\(p.count) points, first \(p.first!), last \(p.last!)")
        guard swipe(through: p, duration: Self.glideSeconds) else { return }
        // Give the decoder + suggestion refresh a moment, then report exactly what came out.
        _ = waitUntil(4) { !self.text.isEmpty }
        Thread.sleep(forTimeInterval: 0.6)
        let slots = (0..<3).map { element(ids: ["ob-suggestion-\($0)"]).label }
        note("glide-result-\(word)", "text=\(text.debugDescription) suggestions=\(slots)")
        shot("10-glide-\(word)")
        let debug = glideDebug()
        note("glide-debug-\(word)", debug)
        XCTAssertEqual(text, inserted, "glide '\(word)' inserted \(text.debugDescription); alternates in bar: \(slots); keyboard debug: \(debug)")
        XCTAssertEqual(slots[0].lowercased(), word, "lead alternate should be the glided word; bar=\(slots)")
        XCTAssertGreaterThanOrEqual(slots.filter { !$0.isEmpty }.count, 2, "bar should offer alternates after a glide; bar=\(slots)")
    }

    func testGlideHello() { glideAndExpect("hello", inserted: "Hello ") }
    func testGlideWorld() { glideAndExpect("world", inserted: "World ") }
    func testGlideThank() { glideAndExpect("thank", inserted: "Thank ") }

    /// A second glide continues the sentence (lower case, separated by the space the first glide left).
    func testTwoGlidesMakeASentence() {
        XCTAssertTrue(key("h").waitForExistence(timeout: 5))
        swipe(through: path(for: "hello"), duration: Self.glideSeconds)
        assertText("Hello ", timeout: 6, "debug: \(glideDebug())")
        note("glide-debug-1", glideDebug())
        swipe(through: path(for: "world"), duration: Self.glideSeconds)
        note("glide-debug-2", glideDebug())
        assertText("Hello world ", timeout: 6, "debug: \(glideDebug())")
    }

    // MARK: - Toolbar and panels

    func testToolbarTogglesAndShowsTools() {
        tapID("ob-toolbar-toggle")
        for tool in ["clipboard", "snippets", "emoji", "cursor"] {
            XCTAssertTrue(element(ids: ["ob-tool-\(tool)"]).waitForExistence(timeout: 5), "tool \(tool) missing")
        }
        shot("11-toolbar-open")
        // While open, the chevron is rotated by a view transform and XCUITest/VoiceOver see its accessibility frame as
        // {0,0,36,44} (verified from the hierarchy dump), so tap where it really is: left of the first tool button.
        let toggle = element(ids: ["ob-toolbar-toggle"])
        note("toggle-frame-while-open", "label=\(toggle.label) frame=\(toggle.frame)")
        let first = element(ids: ["ob-tool-clipboard"]).frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: first.minX / 2, dy: first.midY)).tap()
        XCTAssertTrue(element(ids: ["ob-suggestion-0"]).waitForExistence(timeout: 5), "suggestions did not return after closing the toolbar")
    }

    func testClipboardPanelOpensAndReturns() {
        tapID("ob-toolbar-toggle")
        tapID("ob-tool-clipboard")
        XCTAssertTrue(element(ids: ["ob-clip-back"]).waitForExistence(timeout: 6), "clipboard panel did not open")
        let noAccess = element(ids: ["ob-clip-noaccess"]).exists
        note("clipboard-state", "no-full-access view visible: \(noAccess)")
        shot("12-clipboard")
        XCTAssertFalse(key("space").exists, "keys should be replaced by the panel")
        tapID("ob-clip-back")
        XCTAssertTrue(key("space").waitForExistence(timeout: 6), "keys did not return")
    }

    /// Without Full Access the clipboard panel must explain why it is empty (this job never enabled Full Access).
    func testClipboardShowsNoFullAccessState() {
        tapID("ob-toolbar-toggle")
        tapID("ob-tool-clipboard")
        XCTAssertTrue(element(ids: ["ob-clip-noaccess"]).waitForExistence(timeout: 6),
                      "expected the 'needs Full Access' state without Full Access")
    }

    func testSnippetsPanelOpensAndReturns() {
        tapID("ob-toolbar-toggle")
        tapID("ob-tool-snippets")
        XCTAssertTrue(element(ids: ["ob-snippets-back"]).waitForExistence(timeout: 6), "snippets panel did not open")
        shot("13-snippets")
        tapID("ob-snippets-back")
        XCTAssertTrue(key("space").waitForExistence(timeout: 6))
    }

    func testCursorPadMovesCaretLeft() {
        type("abc")
        assertText("Abc")
        tapID("ob-toolbar-toggle")
        tapID("ob-tool-cursor")
        XCTAssertTrue(element(ids: ["ob-cursor-left"]).waitForExistence(timeout: 6), "cursor pad did not open")
        shot("14-cursor-pad")
        tapID("ob-cursor-left")
        tapID("ob-cursor-left")
        tapID("ob-cursor-back")
        XCTAssertTrue(key("x").waitForExistence(timeout: 6))
        type("x")
        assertText("Axbc")
    }

    func testCursorPadRightAndDelete() {
        type("abc")
        tapID("ob-toolbar-toggle")
        tapID("ob-tool-cursor")
        tapID("ob-cursor-left")
        tapID("ob-cursor-left")
        tapID("ob-cursor-right")   // caret now between b and c
        tapID("ob-cursor-delete")  // deletes b
        tapID("ob-cursor-back")
        assertText("Ac")
    }

    // MARK: - Space-bar trackpad

    /// Hold the space bar 0.35 s, then drag left: 10 pt per character, so 60 pt moves the caret 6 characters.
    func testSpaceBarTrackpadMovesCaret() {
        type("hello world")
        assertText("Hello world")
        let space = key("space")
        XCTAssertTrue(space.waitForExistence(timeout: 5))
        let start = space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        shot("15-before-trackpad")
        start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: -60, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        shot("16-after-trackpad")
        type("x")
        // 6 characters left of the end of "Hello world" is between "Hello" and " world".
        assertText("Hellox world")
    }

    // MARK: - Emoji panel + suggestion bar (record, do not assert: the bar is being hidden)

    func testEmojiPanelSuggestionBarState() {
        type("hi ")
        tapKey("emoji")
        XCTAssertTrue(app.buttons["ABC"].waitForExistence(timeout: 6))
        let bar = element(ids: ["ob-suggestion-0", "ob-suggestion-1", "ob-suggestion-2"])
        note("emoji-panel-suggestion-bar", "suggestion slots present while emoji panel is open: \(bar.exists)")
        shot("17-emoji-with-bar-state")
    }
}
