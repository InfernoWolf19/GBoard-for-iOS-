import SwiftUI

/// Live, non-interactive preview of the real keyboard view with the current settings.
struct KeyboardPreview: UIViewRepresentable {
    let settings: KeyboardSettings
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> KeyboardView {
        let view = KeyboardView()
        view.showsGlobeKey = true
        return view
    }

    func updateUIView(_ view: KeyboardView, context: Context) {
        view.apply(settings: settings, theme: Theme.resolve(settings: settings, style: style))
    }
}
