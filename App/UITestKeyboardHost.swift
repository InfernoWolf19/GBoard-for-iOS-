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
