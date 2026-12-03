import SwiftUI

struct SettingsView: View {
    @State private var settings = SettingsStore.load()
    @State private var probeResult = "Not run yet"
    @State private var tryText = ""
    @State private var newWord = ""
    @Environment(\.colorScheme) private var colorScheme

    private var style: UIUserInterfaceStyle { colorScheme == .dark ? .dark : .light }

    var body: some View {
        NavigationStack {
            Form {
                setupSection
                previewSection
                themeSection
                layoutSection
                typingSection
                feedbackSection
                aiSection
                NavigationLink("Toolbar, clipboard & snippets") { ToolbarSettingsView(settings: $settings) }
                shortcutsSection
                dictionarySection
                aboutSection
            }
            .navigationTitle("OpenBoard")
            .onChange(of: settings) { _, new in SettingsStore.save(new) }
            .onChange(of: settings.themeID) { _, id in
                if id == "custom", settings.customTheme == nil {
                    var t = Theme.light
                    t.id = "custom"; t.name = "Custom"
                    settings.customTheme = t
                }
            }
        }
    }

    // MARK: - Sections

    private var setupSection: some View {
        Section("Enable the keyboard") {
            Text("1. Settings → General → Keyboard → Keyboards → Add New Keyboard… → OpenBoard")
            Text("2. Tap OpenBoard in that list and turn on Allow Full Access (needed for haptics, sound and syncing these settings; OpenBoard contains no network code)")
            Text("3. In any text field, hold 🌐 and pick OpenBoard")
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        }
    }

    private var previewSection: some View {
        Section("Preview") {
            KeyboardPreview(settings: settings, style: style)
                .frame(height: KeyboardView.height(for: settings))
                .listRowInsets(EdgeInsets())
            TextField("Type here with the real keyboard…", text: $tryText, axis: .vertical)
                .lineLimit(2...5)
        }
    }

    private var themeSection: some View {
        Section("Theme") {
            Picker("Theme", selection: $settings.themeID) {
                Text("Automatic (light/dark)").tag("auto")
                ForEach(Theme.presets) { Text($0.name).tag($0.id) }
                Text("Custom").tag("custom")
            }
            if settings.themeID == "custom" {
                ColorPicker("Background", selection: colorBinding(\.background))
                ColorPicker("Keys", selection: colorBinding(\.key))
                ColorPicker("Special keys", selection: colorBinding(\.specialKey))
                ColorPicker("Key pressed", selection: colorBinding(\.keyPressed))
                ColorPicker("Special key pressed", selection: colorBinding(\.specialKeyPressed))
                ColorPicker("Text", selection: colorBinding(\.text))
                ColorPicker("Accent", selection: colorBinding(\.accent))
            }
        }
    }

    private var layoutSection: some View {
        Section("Layout") {
            VStack(alignment: .leading) {
                Text("Key height")
                Slider(value: $settings.keyHeightScale, in: 0.8...1.3, step: 0.05)
            }
            VStack(alignment: .leading) {
                Text("Key corner radius")
                Slider(value: $settings.keyCornerRadius, in: 0...16, step: 1)
            }
            VStack(alignment: .leading) {
                Text("Font size")
                Slider(value: $settings.fontScale, in: 0.8...1.4, step: 0.05)
            }
            Toggle("Number row", isOn: $settings.showNumberRow)
            Picker("One-handed mode", selection: $settings.oneHanded) {
                ForEach(OneHandedMode.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Key preview popups", isOn: $settings.keyPopups)
        }
    }

    private var typingSection: some View {
        Section("Typing") {
            Toggle("Suggestion bar", isOn: $settings.showSuggestions)
            Picker("Autocorrect", selection: $settings.autocorrect) {
                ForEach(AutocorrectLevel.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Auto-capitalization", isOn: $settings.autoCapitalize)
            Toggle("Double-space inserts a period", isOn: $settings.doubleSpacePeriod)
            Toggle("Long-press for accents & symbols", isOn: $settings.longPressAccents)
            Toggle("Glide typing", isOn: $settings.glideTyping)
            Toggle("Learn from my typing (on device)", isOn: $settings.learnFromTyping)
        }
    }

    private var feedbackSection: some View {
        Section {
            Toggle("Haptic feedback", isOn: $settings.haptics)
            Picker("Haptic strength", selection: $settings.hapticStrength) {
                ForEach(HapticStrength.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Key click sound", isOn: $settings.soundClicks)
        } header: {
            Text("Feedback")
        } footer: {
            Text("Haptics and sound only work when Full Access is enabled for the keyboard.")
        }
    }

    private var aiSection: some View {
        Section {
            Picker("Intelligence", selection: $settings.aiMode) {
                ForEach(AIMode.allCases) { Text($0.title).tag($0) }
            }
            Toggle("✨ Rewrite & fix actions", isOn: $settings.aiRewriteActions)
            Button("Check Apple on-device model") {
                probeResult = "Running…"
                Task { probeResult = await AppleModelProbe.run(process: "app") }
            }
            Text(probeResult).font(.footnote).textSelection(.enabled)
        } header: {
            Text("AI")
        } footer: {
            Text("Uses Apple's on-device model when this device and keyboard allow it, and falls back to the built-in context-aware engine automatically. Text never leaves your device.")
        }
    }

    private var shortcutsSection: some View {
        Section {
            ForEach($settings.shortcuts) { $item in
                HStack {
                    TextField("Shortcut", text: $item.trigger)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Divider()
                    TextField("Expands to", text: $item.expansion)
                }
            }
            .onDelete { settings.shortcuts.remove(atOffsets: $0) }
            Button("Add shortcut") { settings.shortcuts.append(TextShortcut(trigger: "", expansion: "")) }
        } header: {
            Text("Text shortcuts")
        } footer: {
            Text("Example: omw → On my way!")
        }
    }

    private var dictionarySection: some View {
        Section("Personal dictionary (never autocorrected)") {
            ForEach(settings.personalWords, id: \.self) { Text($0) }
                .onDelete { settings.personalWords.remove(atOffsets: $0) }
            HStack {
                TextField("Add a word", text: $newWord)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Add") {
                    let w = newWord.trimmingCharacters(in: .whitespaces)
                    if !w.isEmpty, !settings.personalWords.contains(w) { settings.personalWords.append(w) }
                    newWord = ""
                }
            }
        }
    }

    private var aboutSection: some View {
        Section {
            Button("Forget what the keyboard learned") { settings.learningResetToken += 1 }
            Button("Reset all settings", role: .destructive) {
                let token = settings.learningResetToken
                settings = KeyboardSettings()
                settings.learningResetToken = token
            }
        } footer: {
            Text("OpenBoard is an original keyboard and is not affiliated with Google.")
        }
    }

    // MARK: - Helpers

    private func colorBinding(_ keyPath: WritableKeyPath<Theme, RGBA>) -> Binding<Color> {
        Binding(
            get: { Color(uiColor: (settings.customTheme ?? .light)[keyPath: keyPath].uiColor) },
            set: { new in
                var theme = settings.customTheme ?? Theme.light
                theme.id = "custom"; theme.name = "Custom"
                theme[keyPath: keyPath] = RGBA(UIColor(new))
                settings.customTheme = theme
            }
        )
    }
}
