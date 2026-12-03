import SwiftUI

// MARK: - Theme miniatures

/// Faithful miniature of the keyboard in a theme's colours (cheap enough to draw ten at once).
struct ThemeMiniature: View {
    let theme: Theme

    var body: some View {
        GeometryReader { geo in
            let pad: CGFloat = 7
            let gap: CGFloat = 3
            let w = geo.size.width - pad * 2
            let h = geo.size.height - pad * 2
            let kw = (w - gap * 9) / 10
            let kh = (h - gap * 3) / 4
            let sw3 = (w - kw * 7 - gap * 8) / 2
            let sw4 = kw * 2
            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    ForEach(0..<10, id: \.self) { _ in key(theme.key, kw, kh) }
                }
                HStack(spacing: gap) {
                    ForEach(0..<9, id: \.self) { _ in key(theme.key, kw, kh) }
                }
                HStack(spacing: gap) {
                    key(theme.specialKey, sw3, kh)
                    ForEach(0..<7, id: \.self) { _ in key(theme.key, kw, kh) }
                    key(theme.specialKey, sw3, kh)
                }
                HStack(spacing: gap) {
                    key(theme.specialKey, sw4, kh)
                    key(theme.key, w - sw4 * 2 - gap * 2, kh)
                    key(theme.accent, sw4, kh)
                }
            }
            .padding(pad)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(theme.background.color)
    }

    private func key(_ c: RGBA, _ w: CGFloat, _ h: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(c.color)
            .frame(width: max(w, 1), height: max(h, 1))
    }
}

private struct DiagonalHalf: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct ThemeTile<Preview: View>: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    let preview: Preview

    init(title: String, selected: Bool, action: @escaping () -> Void, @ViewBuilder preview: () -> Preview) {
        self.title = title
        self.selected = selected
        self.action = action
        self.preview = preview()
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                preview
                    .aspectRatio(1.5, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: selected ? 3 : 1))
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .font(.title3)
                                .padding(4)
                        }
                    }
                Text(title)
                    .font(.footnote.weight(selected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) theme")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("theme.\(title)")
    }
}

// MARK: - Appearance

struct AppearanceView: View {
    @EnvironmentObject private var model: SettingsModel
    @Environment(\.colorScheme) private var scheme

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: DS.s3)]
    private var systemTheme: Theme { scheme == .dark ? .dark : .light }

    var body: some View {
        let s = model.settings
        List {
            InlinePreviewRow(settings: s)
            Section {
                LazyVGrid(columns: columns, spacing: DS.s4) {
                    ThemeTile(title: "Automatic", selected: s.themeID == "auto", action: { model.settings.themeID = "auto" }) {
                        ZStack {
                            ThemeMiniature(theme: .light)
                            ThemeMiniature(theme: .dark).mask(DiagonalHalf())
                        }
                    }
                    ForEach(Theme.presets) { t in
                        ThemeTile(title: t.name, selected: s.themeID == t.id, action: { model.settings.themeID = t.id }) {
                            ThemeMiniature(theme: t)
                        }
                    }
                    ThemeTile(title: "Custom", selected: s.themeID == "custom", action: { model.selectCustomTheme(seed: Theme.resolve(settings: s, style: scheme == .dark ? .dark : .light)) }) {
                        ThemeMiniature(theme: s.customTheme ?? systemTheme)
                    }
                }
                .padding(.vertical, DS.s2)
                .listRowInsets(EdgeInsets(top: DS.s2, leading: DS.s4, bottom: DS.s2, trailing: DS.s4))
            } header: {
                Text("Themes")
            } footer: {
                Text("Automatic switches between Light and Dark together with iOS.")
            }
            Section {
                NavigationLink(value: Route.customTheme) {
                    SettingsRowLabel(symbol: "eyedropper.halffull", color: .pink, title: "Custom colours",
                                     summary: "Pick every colour yourself")
                }
                .accessibilityIdentifier("appearance.custom")
            }
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .pinnedPreview(s)
    }
}

// MARK: - Custom theme editor

struct CustomThemeView: View {
    @EnvironmentObject private var model: SettingsModel
    @Environment(\.colorScheme) private var scheme

    private var seed: Theme { Theme.resolve(settings: model.settings, style: scheme == .dark ? .dark : .light) }

    var body: some View {
        List {
            InlinePreviewRow(settings: model.settings)
            Section {
                Menu {
                    ForEach(Theme.presets) { t in
                        Button(t.name) { copy(t) }
                    }
                } label: {
                    HStack {
                        Label("Start from a preset", systemImage: "square.on.square")
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                }
            } footer: {
                Text("Copies a theme’s colours so you can tweak them.")
            }
            Section("Colours") {
                picker("Background", \.background)
                picker("Keys", \.key)
                picker("Special keys", \.specialKey)
                picker("Key pressed", \.keyPressed)
                picker("Special key pressed", \.specialKeyPressed)
                picker("Text", \.text)
                picker("Accent", \.accent)
            }
        }
        .navigationTitle("Custom colours")
        .navigationBarTitleDisplayMode(.inline)
        .pinnedPreview(model.settings)
        .onAppear { model.selectCustomTheme(seed: seed) }
    }

    private func picker(_ title: String, _ keyPath: WritableKeyPath<Theme, RGBA>) -> some View {
        ColorPicker(title, selection: binding(keyPath), supportsOpacity: false)
            .frame(minHeight: 44)
    }

    private func binding(_ keyPath: WritableKeyPath<Theme, RGBA>) -> Binding<Color> {
        Binding(
            get: { (model.settings.customTheme ?? seed)[keyPath: keyPath].color },
            set: { new in
                var theme = model.settings.customTheme ?? seed
                theme.id = "custom"; theme.name = "Custom"
                theme[keyPath: keyPath] = RGBA(UIColor(new))
                model.settings.customTheme = theme
                model.settings.themeID = "custom"
            })
    }

    private func copy(_ preset: Theme) {
        var t = preset
        t.id = "custom"; t.name = "Custom"
        model.settings.customTheme = t
        model.settings.themeID = "custom"
    }
}

// MARK: - Layout & keys

struct LayoutView: View {
    @EnvironmentObject private var model: SettingsModel

    var body: some View {
        let s = model.settings
        List {
            InlinePreviewRow(settings: s)
            Section("Size & shape") {
                slider("Key height", value: $model.settings.keyHeightScale, range: 0.8...1.3, step: 0.05,
                       display: "\(Int((s.keyHeightScale * 100).rounded()))%", id: "layout.height")
                slider("Key corner radius", value: $model.settings.keyCornerRadius, range: 0...16, step: 1,
                       display: "\(Int(s.keyCornerRadius)) pt", id: "layout.radius")
                slider("Letter size", value: $model.settings.fontScale, range: 0.8...1.4, step: 0.05,
                       display: "\(Int((s.fontScale * 100).rounded()))%", id: "layout.font")
            }
            Section {
                ToggleRow(title: "Number row", detail: "Digits 1 to 0 above the letters.", symbol: "textformat.123", color: .orange,
                          isOn: $model.settings.showNumberRow)
                ToggleRow(title: "Key preview popups", detail: "A bubble shows the letter under your finger.", symbol: "bubble.middle.top.fill", color: .blue,
                          isOn: $model.settings.keyPopups)
            } header: {
                Text("Keys")
            }
            Section {
                VStack(alignment: .leading, spacing: DS.s2) {
                    Text("One-handed mode")
                    Picker("One-handed mode", selection: $model.settings.oneHanded) {
                        ForEach(OneHandedMode.allCases) { Text($0.pickerTitle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("layout.oneHanded")
                }
                .padding(.vertical, 2)
            } footer: {
                Text("Squeezes the keys toward one side so your thumb reaches everything. Tap the arrow beside the keys to go back to full width.")
            }
            Section {
                Button("Reset layout to defaults") { model.resetLayout() }
            }
        }
        .navigationTitle("Layout & keys")
        .navigationBarTitleDisplayMode(.inline)
        .pinnedPreview(s)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                        display: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(display).foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(display)
                .accessibilityIdentifier(id)
        }
        .padding(.vertical, 2)
    }
}
