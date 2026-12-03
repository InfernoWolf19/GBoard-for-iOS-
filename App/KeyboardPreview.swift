import SwiftUI

/// Live, non-interactive preview of the real keyboard (suggestion bar + key grid) with the current settings.
/// It is the same `KeyboardView` the extension uses, so what you see here is what you type on. It never
/// reacts to touches, so previews are silent and haptic-free.
struct KeyboardPreview: UIViewRepresentable {
    let settings: KeyboardSettings
    let style: UIUserInterfaceStyle

    /// Height of the preview for these settings (bar + keys), mirroring what the keyboard extension shows.
    static func height(for settings: KeyboardSettings) -> CGFloat {
        (barVisible(for: settings) ? SuggestionBarView.height : 0) + KeyboardView.height(for: settings)
    }

    static func toolbarItems(for settings: KeyboardSettings) -> [ToolbarItemID] {
        var items = ToolbarLayout.visibleItems(settings.toolbarItems)
        if !settings.aiRewriteActions { items.removeAll { $0 == .ai } }
        return items
    }

    static func barVisible(for settings: KeyboardSettings) -> Bool {
        settings.showSuggestions || !toolbarItems(for: settings).isEmpty
    }

    func makeUIView(context: Context) -> PreviewContainer { PreviewContainer() }

    func updateUIView(_ view: PreviewContainer, context: Context) {
        view.apply(settings: settings, style: style)
    }

    final class PreviewContainer: UIView {
        private let bar = SuggestionBarView()
        private let keyboard = KeyboardView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            keyboard.showsGlobeKey = true
            let stack = UIStackView(arrangedSubviews: [bar, keyboard])
            stack.axis = .vertical
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: topAnchor),
                stack.leadingAnchor.constraint(equalTo: leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: trailingAnchor),
                bar.heightAnchor.constraint(equalToConstant: SuggestionBarView.height),
            ])
            isUserInteractionEnabled = false
            clipsToBounds = true
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        func apply(settings: KeyboardSettings, style: UIUserInterfaceStyle) {
            let theme = Theme.resolve(settings: settings, style: style)
            overrideUserInterfaceStyle = style
            backgroundColor = theme.background.uiColor
            keyboard.apply(settings: settings, theme: theme)
            bar.apply(theme: theme)
            let items = KeyboardPreview.toolbarItems(for: settings)
            bar.toolbar.setItems(items)
            bar.toolbarAvailable = !items.isEmpty
            bar.slotsHidden = !settings.showSuggestions
            bar.actionsVisible = settings.aiRewriteActions
            bar.isHidden = !KeyboardPreview.barVisible(for: settings)
            bar.update(["hello", "help", "helmet"])
        }
    }
}
