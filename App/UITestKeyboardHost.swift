import SwiftUI
import UIKit

/// Minimal screen for end-to-end UI tests (launch with `-UITestKeyboardHost`): one empty UITextView that the
/// test focuses so the real OpenBoard keyboard extension appears. It adds no behaviour of its own; the test
/// reads the text view's value to see exactly what the keyboard inserted.
struct UITestKeyboardHost: View {
    var body: some View {
        UITestTextView()
            .padding(8)
            .ignoresSafeArea(.keyboard)
    }
}

private struct UITestTextView: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.font = .systemFont(ofSize: 20)
        tv.text = ""
        tv.autocapitalizationType = .sentences
        tv.autocorrectionType = .default
        tv.spellCheckingType = .default
        tv.accessibilityIdentifier = "uitest.textview"
        tv.layer.borderColor = UIColor.separator.cgColor
        tv.layer.borderWidth = 1
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {}
}

/// Launch-argument hooks for the end-to-end tests (UITests/). Only active with `-UITestKeyboardHost`.
enum UITestSupport {
    /// Writes the keyboard settings the keyboard extension will read through the App Group: defaults, or the
    /// KeyboardSettings JSON (partial is fine, decoding is tolerant) given as base64 after `-UITestApplySettings`.
    static func applyLaunchSettings() {
        let args = CommandLine.arguments
        guard args.contains("-UITestKeyboardHost") else { return }
        var settings = KeyboardSettings()
        if let i = args.firstIndex(of: "-UITestApplySettings"), i + 1 < args.count,
           let data = Data(base64Encoded: args[i + 1]),
           let decoded = try? JSONDecoder().decode(KeyboardSettings.self, from: data) {
            settings = decoded
        }
        SettingsStore.save(settings)
    }
}
