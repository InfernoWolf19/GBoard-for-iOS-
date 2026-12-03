# End-to-end keyboard tests (real extension in the iOS Simulator)

CI job `e2e` in `.github/workflows/build.yml` (parallel to the fast unit job `build`, about 8 min).
Run it with `scripts/ci-wait.sh` (`CI_JOB=e2e scripts/ci-wait.sh` waits for just this job).

## What is automated
1. `scripts/e2e-simulator.sh <udid>` builds app + keyboard extension + UI tests (scheme `OpenBoardUI`), erases and boots a simulator, installs the app.
2. **Enabling the keyboard** (`UITests/EnableKeyboardViaSettingsTests.swift`): XCUITest drives the real Settings app: General > Keyboard > Keyboards > Add New Keyboard > OpenBoard. Result verified from CI logs: `AppleKeyboards = [en_US@sw=QWERTY;hw=Automatic, emoji@sw=Emoji, com.example.openboard.keyboard]` (entry = extension bundle id).
   - Writing the plist directly (PlistBuddy on the shut-down simulator's `.GlobalPreferences.plist`) did NOT work on iOS 26.4: `defaults read -g AppleKeyboards` stayed "does not exist". `E2E_PLIST_ENTRY=<entry>` still runs that experiment. The Settings flow is the supported route and also exercises the real user path.
   - Full Access is NOT enabled; typing does not need it.
3. `UITests/KeyboardUITestCase.swift` launches the app with `-UITestKeyboardHost` (`App/UITestKeyboardHost.swift`: one UITextView, id `uitest.textview`). The stock keyboard may come first; the test taps its globe (`Next keyboard`, which sits outside the Keyboard element on iPhones) until OpenBoard's keys (`ob-key-*` identifiers) appear. It fails loudly if OpenBoard never shows, so it can never silently test the stock keyboard.
4. All taps are real synthesized touches at key coordinates, so they go through `KeyboardView`'s own touch handling (the code that previously shipped dead hit boxes).

## What each test proves (`UITests/KeyboardEndToEndTests.swift`)
| Test | Proves |
|---|---|
| testKeyboardIsOpenBoardAndAllKeysAreOnScreen | extension loads and draws; 26 letters + space/delete/shift/123/emoji/return exist with sane frames |
| testLettersSpaceAndAutoCapitalisation | "hello" -> "Hello", "Hello world" |
| testShiftCapitalisesOneLetter | shift affects exactly one letter |
| testDoubleSpaceInsertsPeriodThenCapitalises | "Hello" + 2 spaces -> "Hello. ", next letter capital |
| testBackspaceAndRepeat | delete removes one char; holding repeats |
| testNumbersAndSymbols | 123 / #+= / ABC mode switching and inserted symbols |
| testAutocorrectFixesTypo | "go teh " -> "Go the " |
| testSuggestionBarTapInsertsSuggestion | bar shows candidates; tap inserts it + space |
| testLongPressAccent | long-press + drag to option inserts "é" |
| testEmojiPanel | panel opens, emoji inserts, ABC returns |
| testReturnInsertsNewline | newline, then auto-capital |

## Artifacts
`e2e-screenshots` (per-test PNGs, `00-openboard-visible`, `zz-final`, key moments), `e2e-xcresult` (full result bundles), `e2e-logs` (build/test logs, `enable-diagnostics.txt`, `enabled-with.txt`, crash reports if any).
Download: `gh run download <id> -R InfernoWolf19/GBoard-for-iOS- -n e2e-screenshots`.

## Limitations (need a physical device)
Haptics and key sound, the Full Access flow/prompt, real-device latency, memory limit enforcement, glide typing by finger, Apple on-device AI availability. The simulator keyboard is hosted by the same keyboard-service machinery as on device, but it is not a device.
Tests depend on accessibility identifiers `ob-key-<label>` (KeyboardView), `ob-suggestion-0..2` and `ob-ai-actions` (SuggestionBarView): keep them when refactoring. Accent test assumes the strip for "e" is clamped to the left edge (option N centred at x = 24 + 36N).
