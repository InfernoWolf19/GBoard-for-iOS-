# OpenBoard

An original, Gboard-style custom keyboard for iOS, written in Swift/UIKit. Not affiliated with Google.

## Features
- QWERTY, numbers and symbols layers; shift / caps lock (double-tap shift)
- Auto-capitalization that respects the text field's settings
- Suggestion bar (completions) and autocorrect via the on-device `UITextChecker`
- Double-space inserts a period, hold-to-repeat delete, haptics, dark mode
- No network access and no Full Access request: nothing leaves the device

## Not yet implemented
Glide typing, long-press accent popups, emoji panel, themes, multilingual layouts.

## Build
The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).

    brew install xcodegen && xcodegen generate && open OpenBoard.xcodeproj

GitHub Actions (`.github/workflows/build.yml`) runs the unit tests and uploads an **unsigned** `OpenBoard-unsigned.ipa` artifact.

## Installing
The CI `.ipa` is unsigned, so it won't install as-is. Re-sign and install it with your Apple ID using a sideloading tool (e.g. AltStore or Sideloadly), or open the project in Xcode and run it on your device. Change the `com.example` bundle ID prefix in `project.yml` to your own first.
