# End-to-end keyboard tests (real extension in the iOS Simulator)

Two parallel CI jobs in `.github/workflows/build.yml` next to the fast unit job `build`:
- `e2e` (core typing suite, ~8 min) and `e2e-features` (glide, toolbar/panels, trackpad, settings sync, quick settings, Full Access, ~10 min). Each boots and enables its own simulator via `scripts/e2e-simulator.sh <udid> core|features`.
- `CI_JOB=e2e-features scripts/ci-wait.sh` waits for just one job.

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

## Feature suite (`e2e-features`)
| Test class | Proves |
|---|---|
| KeyboardFeaturesEndToEndTests | glide typing by one continuous synthesized finger path (hello/world/thank, two glides), toolbar open/close, clipboard/snippets/cursor panels, cursor pad moves the caret, space-bar trackpad (10 pt per character), emoji panel state |
| KeyboardSettingsSyncTests | host app writes KeyboardSettings through the App Group (`-UITestApplySettings <base64 json>`, App/UITestKeyboardHost.swift); keyboard shows number row, ocean theme background pixel, autocorrect off, shortcut expansion, hidden suggestion bar, double-space off |
| KeyboardQuickSettingsTests | the same kind of settings changed INSIDE the keyboard (toolbar gear -> `ob-set-*`), the path for installs without App Groups |
| EnableFullAccessViaSettingsTests + KeyboardFullAccessTests | Allow Full Access through Settings (tap the switch at the row's trailing edge, then the "Allow" alert); clipboard panel then drops its no-Full-Access state |

## Findings worth remembering
- **Signing matters for the App Group.** `CODE_SIGNING_ALLOWED=NO` leaves only a linker-signed ad-hoc signature with NO entitlements (`codesign -d --entitlements` empty, empty `__entitlements` section), so app and keyboard each get a private UserDefaults and app-to-keyboard sync silently fails. The e2e build uses `CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES`, which embeds the entitlements; then all settings-sync tests pass. `e2e-out/entitlements.txt` (artifact `*-logs`) prints what is embedded.
- **Glide needs slow swipes in CI.** The CI simulator renders few frames per second and KeyboardView receives one touchesMoved per frame, so fast synthesized swipes lose their corners. Tests glide for 2.5 s. DEBUG keyboards expose `ob-debug-glide` (points received, swept keys, top candidates); tests attach it.
- **Rotated toolbar chevron.** `ob-toolbar-toggle` is rotated with a view transform while the toolbar is open; its accessibility frame then reads `{0,0,36,44}` (wrong for VoiceOver/XCUITest). The test taps by position instead. A real fix would swap the image instead of transforming the button.
- Multi-point touch paths use private XCTest classes through `UITests/TouchPath.m` (test-only, never shipped).
