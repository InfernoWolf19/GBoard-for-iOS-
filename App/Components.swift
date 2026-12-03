import SwiftUI

/// Spacing grid and shared sizes (4-pt grid).
enum DS {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 24
}

extension RGBA {
    var color: Color { Color(uiColor: uiColor) }
}

/// Rounded-square icon with a white SF Symbol, like the tiles in Apple's Settings.
struct IconTile: View {
    let symbol: String
    let color: Color
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [color.opacity(0.8), color], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Navigation row: icon tile, title and a one-line summary of the current state.
struct SettingsRowLabel: View {
    let symbol: String
    let color: Color
    let title: String
    var summary: String? = nil

    var body: some View {
        HStack(spacing: DS.s3) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                if let summary {
                    Text(summary).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Toggle with an optional icon and an explanation underneath.
struct ToggleRow: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var color: Color = .blue
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: DS.s3) {
                if let symbol { IconTile(symbol: symbol, color: color) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let detail {
                        Text(detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Icon + heading + paragraph, used for explanations.
struct InfoRow: View {
    let symbol: String
    let color: Color
    let title: String
    let text: String
    var badge: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: DS.s3) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: DS.s2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    if let badge {
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(color.opacity(0.15), in: Capsule())
                            .foregroundStyle(color)
                    }
                }
                Text(text).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Tinted note box.
struct Callout: View {
    let symbol: String
    let tint: Color
    var title: String? = nil
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: DS.s3) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if let title { Text(title).font(.subheadline.weight(.semibold)) }
                Text(text).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The real keyboard, framed. Never interactive.
struct KeyboardPreviewCard: View {
    let settings: KeyboardSettings
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        KeyboardPreview(settings: settings, style: scheme == .dark ? .dark : .light)
            .frame(height: KeyboardPreview.height(for: settings))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.10)))
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Keyboard preview")
            .accessibilityIdentifier("keyboard.preview")
    }
}

/// Keyboard preview pinned above the home indicator so changes are visible while scrolling settings.
/// At accessibility text sizes there is too little room, so it becomes the first row of the list instead.
struct PinnedPreviewModifier: ViewModifier {
    let settings: KeyboardSettings
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View {
        if type.isAccessibilitySize {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                KeyboardPreviewCard(settings: settings)
                    .padding(.horizontal, DS.s4)
                    .padding(.vertical, DS.s3)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
                    .overlay(alignment: .top) { Divider() }
            }
        }
    }
}

extension View {
    func pinnedPreview(_ settings: KeyboardSettings) -> some View { modifier(PinnedPreviewModifier(settings: settings)) }
}

/// First list row at accessibility text sizes (where the pinned preview is off).
struct InlinePreviewRow: View {
    let settings: KeyboardSettings
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if type.isAccessibilitySize {
            Section {
                KeyboardPreviewCard(settings: settings)
                    .listRowInsets(EdgeInsets(top: DS.s2, leading: DS.s4, bottom: DS.s2, trailing: DS.s4))
                    .listRowBackground(Color.clear)
            }
        }
    }
}

/// Destructive action with a confirmation dialog and a "done" note afterwards.
struct DataActionButton: View {
    let title: String
    let symbol: String
    let confirmTitle: String
    let confirmMessage: String
    let confirmButton: String
    let doneText: String
    let action: () -> Void
    @State private var asking = false
    @State private var requested = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(role: .destructive) { asking = true } label: {
                Label(title, systemImage: symbol)
            }
            if requested {
                Text(doneText).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog(confirmTitle, isPresented: $asking, titleVisibility: .visible) {
            Button(confirmButton, role: .destructive) {
                action()
                withAnimation { requested = true }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }
}

func openAppSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}

/// Tells the user whether this installation can hand settings to the keyboard (App Group present).
struct SyncStatusCard: View {
    private var available: Bool { SettingsStore.isSharedContainerAvailable }

    var body: some View {
        if available {
            Callout(symbol: "checkmark.circle.fill", tint: .green, title: "Settings sync to the keyboard ✓",
                    text: "Changes you make here reach the keyboard. Changes made inside the keyboard’s own ⚙︎ panel only show up here if you granted Full Access.")
                .accessibilityIdentifier("sync.status.ok")
        } else {
            Callout(symbol: "exclamationmark.triangle.fill", tint: .orange, title: "Settings can’t reach the keyboard",
                    text: "Your installation can’t share settings with the keyboard (common when sideloading with a free Apple ID). Change settings from the keyboard itself: tap ⌄ › ⚙︎ in the keyboard’s toolbar.")
                .accessibilityIdentifier("sync.status.unavailable")
        }
    }
}
