import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Diagnostic: can this process (host app or keyboard extension) actually call Apple's on-device model?
/// The same function runs in both so a difference between them reveals extension restrictions.
enum AppleModelProbe {
    static func run(process: String) async -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let model = SystemLanguageModel.default
            switch model.availability {
            case .available:
                break
            case .unavailable(let reason):
                return "[\(process)] model unavailable: \(reason)"
            @unknown default:
                return "[\(process)] model availability unknown"
            }
            do {
                let session = LanguageModelSession(instructions: "Fix typos. Reply with only the corrected text.")
                let start = Date()
                let response = try await session.respond(
                    to: Prompt("teh quick brwon fox jumpd ovr the lazy dog"),
                    options: GenerationOptions(temperature: 0)
                )
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                return "[\(process)] OK in \(ms)ms (context \(model.contextSize)): \(response.content)"
            } catch {
                return "[\(process)] call failed: \(error)"
            }
        }
        #endif
        return "[\(process)] FoundationModels needs iOS 26+"
    }
}
