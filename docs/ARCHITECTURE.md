# OpenBoard architecture and team rules

iOS custom keyboard (Swift/UIKit extension + SwiftUI host app). Generated with XcodeGen from `project.yml`.
**There is no Swift toolchain in the Linux sandbox. CI (macOS runner, Xcode 26.6, iOS 26.5 SDK) is the only compiler/test runner.**

## Targets and folders
| Folder | Target(s) | Contents |
|---|---|---|
| `Shared/` | keyboard extension, app, tests | everything reusable; **must be extension-safe** (no `UIApplication.shared`) |
| `Shared/UI/` | same | `KeyboardView` (key grid + ALL touch handling), `KeyView`, `KeyPreviewView`, `AccentPickerView`, `SuggestionBarView`, `EmojiPanelView` |
| `Shared/Settings/` | same | `KeyboardSettings` (Codable, tolerant decode), `Theme`, `SettingsStore` (App Group UserDefaults; app writes, keyboard reads) |
| `Shared/Intelligence/` | same | `LocalEngine`, `UserLanguageModel`, `SeedLanguageData`, `SpellSource`, `AppleIntelligence`, `IntelligenceRouter` |
| `Shared/Glide/` | same | shape-matching glide decoder |
| `Keyboard/` | extension only | `KeyboardViewController` (UIKit glue) |
| `App/` | app only | SwiftUI settings app |
| `Tests/` | unit tests | pure/logic + UI-in-a-window tests, `ScreenshotTests` renders PNGs |

## Hard facts (verified from Apple docs; see docs/RESEARCH.md)
- Keyboard extension memory is capped (no official number; assume ~50 MB, keep our footprint small). Network/shared-container WRITE/haptics/sound/pasteboard need Full Access (`hasFullAccess`); the app writes settings and the keyboard only reads the App Group.
- The keyboard's private writable area = its own container (`UserLanguageModel.defaultFileURL()`).
- Apple on-device model (`FoundationModels`, iOS 26+) has a 4096-token context window and is NOT guaranteed usable from a keyboard extension: always degrade to the local engine (see `IntelligenceRouter` circuit breaker).
- The user wants: instant, context-aware suggestions/autocorrect like the stock iOS keyboard, flawless hit boxes, a polished iOS-quality look, and rich features (clipboard, toolbar, sound, haptics, customisation). They are NOT going to test things for us: it must be verified in CI.

## Rules for every contributor (human or agent)
1. **Own your files.** Only edit files in your assignment. For a shared file (`KeyboardSettings.swift`, `project.yml`, `KeyboardViewController.swift`) make the smallest possible edit and merge carefully.
2. **Compile and test through CI.** Commit, push to branch `claude/brave-allen-fot9d2`, then run `scripts/ci-wait.sh`. Never claim something works until its CI run is green AND your own tests assert the behaviour. Do not weaken/skip/delete tests to get green.
3. **Git**: other agents push to the same branch. Before pushing: `git fetch origin claude/brave-allen-fot9d2 && git merge --no-edit FETCH_HEAD` (merge, never rebase, never force-push). If your push is rejected, fetch+merge and push again. Commit often with clear messages. Co-author trailer is added by the orchestrator, not required for you.
4. **Look at it.** For anything visual, extend `Tests/ScreenshotTests.swift`-style rendering (or a new test file) and read the PNGs from the run artifact (`gh run download <id> -n screenshots`). The previous attempt shipped a blank keyboard because no test looked at it.
5. **Performance budget** (keyboard extension): a keystroke must handle in < 8 ms on the main thread (no network, no blocking AI, no big file reads). Heavy work is async and cancellable.
6. Honest reporting: say exactly what was verified (CI test names, screenshots seen) and what could not be (anything needing a real device).
7. Don't add third-party dependencies. Don't use private APIs. Don't send user text off-device. No Google trademarks/assets/code (this is an original keyboard).
