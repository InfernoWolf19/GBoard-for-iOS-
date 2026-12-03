# Research notes

Findings that drive the OpenBoard design. "Source" = read directly from Apple; "Unverified" = not confirmed by Apple.

## Keyboard extension (Source: Apple UIKit docs, App Extension Programming Guide)
- Runs in an isolated process with a memory limit; the system terminates it if exceeded. No official number is published (third parties say ~30-60 MB: unverified).
- Cannot read the text field directly; uses `textDocumentProxy` (insert/delete text, selected text, surrounding context, move cursor).
- Not used in secure (password) fields or phone-pad fields; iOS swaps in the system keyboard.
- Default sandbox: no network, no write access to the app's shared group container (reading is permitted), no mic. The extension can always write to its own container.
- `RequestsOpenAccess` + the user enabling "Allow Full Access" unlocks network, shared-container writes, location/contacts with permission. Check at runtime with `hasFullAccess`.
- Haptics: no Apple statement found. A third-party keyboard library says they need Full Access (unverified). OpenBoard gates haptics on `hasFullAccess`.

## Apple on-device model, FoundationModels (Source: Apple TN3193 and Apple forum answers by Apple engineers)
- Context window: 4096 tokens per session; ~3-4 characters/token for English. Instructions, prompts, schemas and responses all count. `exceededContextWindowSize` is thrown when full; start a new session.
- Memory: the model is managed by the OS and shared across Apple Intelligence; the app's memory increase is "very minimal". Requests run serially on the Neural Engine.
- Rate limiting applies on battery when the process is in the background; Apple advises `respond` (not streaming) in that case. No numbers published.
- Open question: Apple DTS says "some extensions don't allow XPC due to privacy reason, and hence can't use a model via the Foundation Models framework". Keyboard extensions are not named. OpenBoard therefore probes at runtime and falls back automatically.
- iOS 27 (WWDC26, Apple developer guide): Language Model protocol for third-party providers, image input, Dynamic Profiles, Evaluations framework, Core AI. GitHub's hosted runners only have Xcode 26.6 / iOS 26.5 SDK, so OpenBoard compiles against the iOS 26 API.

## Glide typing
Standard approach (SHARK2 / word-gesture keyboards): normalise the touch path, compare it against each candidate word's ideal path through key centres with dynamic time warping, weight by a language model.

## Toolbar, clipboard history and cursor control (what a keyboard extension can and cannot do on iOS 26)
Sources: Apple documentation pages fetched on 2026-12-03 (UIPasteboard, UIPasteControl, UITextDocumentProxy, "Handling text interactions in custom keyboards", App Extension Programming Guide > Custom Keyboard), the nspasteboard.org convention page, and Apple Developer Forum threads. Items marked "Unverified" need a real device.

**Pasteboard access**
- Full Access (`RequestsOpenAccess` + user toggle, `hasFullAccess`) is what grants "ability to use the `UIPasteboard` class" (Apple, Custom Keyboard guide). Without it a keyboard has no usable pasteboard, so the clipboard panel shows an explanation instead.
- Since iOS 14 the system notifies the user when an app gets general-pasteboard content from another app "without user intent" (UIPasteboard doc). Since iOS 16 programmatic reads (`UIPasteboard.general.string`) show the "Allow Paste" alert (UIPasteControl doc); iOS 16.1 added a per-app Allow/Deny setting (MacRumors).
- No prompt (Apple, UIPasteboard doc): `changeCount`, `numberOfItems`, `types`, `itemSet(withPasteboardTypes:)`, `hasStrings/hasURLs/hasImages/hasColors`, `NSItemProvider.canLoadObject(ofClass:)` and the pattern-detection methods (`detectPatterns`/`detectedPatterns(for:)`, which report only WHICH patterns match, e.g. probableWebURL, number). OpenBoard uses `changeCount` + `hasStrings` + `types` to hint that there is something new to save, never to read it.
- `UIPasteControl` (iOS 16+) is the system Paste button: "Use this class to paste without a user prompt". Its `target` must be a `UIPasteConfigurationSupporting` object (a UIView/UIResponder whose `pasteConfiguration` accepts the type) and it hands the item providers to `paste(itemProviders:)` (Apple forum 711248). It cannot be placed in a `UIMenu` (forum 823447). The Apple docs say nothing about app extensions; OpenBoard embeds it in the clipboard panel and it compiles and lays out in CI. Unverified without a device: that it actually delivers text from inside a keyboard extension, and that it is enabled when Full Access is on. Forum reports of `PBErrorDomain Code=13 "Operation not authorized"` after the pasteboard content is ~15 min old (711248) are a further risk. Because of this uncertainty the panel ALSO has a plain "Save" button (programmatic read, may show the Allow Paste alert), and the toolbar Paste button uses the programmatic path.
- No silent polling: reading the pasteboard on a timer would raise the prompt over and over (and iOS shows a "pasted from" banner), so capture is always an explicit tap (Paste control, Save, toolbar Paste, or Copy from the toolbar, where we know the text ourselves).
- Writing: `UIPasteboard.general.string = ...` needs Full Access. `setItemProviders(_:localOnly:expirationDate:)` can set `localOnly` (no Universal Clipboard) and an expiry (Apple). A `concealed:` variant of `setItemProviders`/`setObjects` is listed in the iOS 26 docs (listed under "Instance Methods"; semantics not documented there).
- Never store secrets: password managers tag secrets with `org.nspasteboard.ConcealedType` (also `TransientType`, `AutoGeneratedType`); this is a community convention, not an Apple API, and some apps do not set it (1Password forum). OpenBoard skips items whose `types` contain any of these, and additionally refuses text that LOOKS like a secret (4-8 digit codes, Luhn-valid card numbers, JWT/API-key/PEM formats, single-token mixed-class passwords). Heuristics err towards not saving.
- Storage: the history is a JSON file in the keyboard's own Application Support directory (the only place the extension can always write; the App Group is not written by the keyboard and the history is never shared with the app). Nothing is sent over a network.

**Text document proxy** (UITextDocumentProxy + "Handling text interactions in custom keyboards")
- Possible: `insertText`, `deleteBackward`, `hasText`, `documentContextBeforeInput/AfterInput`, `selectedText` (read-only), `adjustTextPosition(byCharacterOffset:)` (move the insertion point by N characters), `setMarkedText/unmarkText`, `documentIdentifier`.
- Not possible: there is no API to create or extend a selection, to select all, to undo/redo, to move by line or word natively, or to read the whole document (context is a window supplied by the host app). So OpenBoard's cursor pad moves by character, by word and by line START/END and up/down by newline-separated line, computed from the before/after context (`CursorMath`); soft-wrapped visual lines are not visible to a keyboard, so Up/Down move between paragraphs/lines split by "\n". The toolbar "Copy" copies the EXISTING selection (made by the user with iOS's own gestures); we never fake select-all or undo.
- Unverified: a Japanese blog report says the offset is counted in UTF-16 units rather than characters (emoji). OpenBoard counts Swift Characters as Apple documents; across emoji the cursor may move differently on a device.
- Cursor movement is asynchronous w.r.t. the context properties, so the cursor pad re-reads the context for every repeat step and the space-bar trackpad only refreshes suggestions when the drag ends.
