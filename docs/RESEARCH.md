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
