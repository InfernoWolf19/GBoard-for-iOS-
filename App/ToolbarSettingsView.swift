import SwiftUI

/// Toolbar buttons (order + visibility), clipboard history rules, pinned phrases and cursor options.
struct ToolbarSettingsView: View {
    @Binding var settings: KeyboardSettings
    @State private var newPhrase = ""

    var body: some View {
        Form {
            toolbarSection
            clipboardSection
            phrasesSection
            cursorSection
        }
        .navigationTitle("Toolbar & clipboard")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var toolbarSection: some View {
        Section {
            List {
                ForEach($settings.toolbarItems) { $entry in
                    if let item = entry.item {
                        HStack(spacing: 12) {
                            Image(systemName: item.symbol)
                                .frame(width: 26)
                                .foregroundStyle(entry.visible ? Color.accentColor : Color.secondary)
                            Toggle(item.title, isOn: $entry.visible)
                        }
                    }
                }
                .onMove { settings.toolbarItems = ToolbarLayout.moved(settings.toolbarItems, from: $0, to: $1) }
            }
            .environment(\.editMode, .constant(.active))
            Button("Reset to default") { settings.toolbarItems = ToolbarLayout.defaultEntries }
        } header: {
            Text("Toolbar buttons")
        } footer: {
            Text("Tap the arrow at the left of the suggestion bar to open the toolbar. Drag to reorder; switch off what you don't use.")
        }
    }

    private var clipboardSection: some View {
        Section {
            Picker("Delete unpinned clips", selection: $settings.clipboardExpiry) {
                ForEach(ClipExpiry.allCases) { Text($0.title).tag($0) }
            }
            Stepper("Keep up to \(settings.clipboardMaxItems) clips", value: $settings.clipboardMaxItems, in: 5...100, step: 5)
            Button("Clear clipboard history", role: .destructive) { settings.clipboardClearToken += 1 }
        } header: {
            Text("Clipboard history")
        } footer: {
            Text("Needs Full Access. Text only. Clips are kept only inside the keyboard on this device, never uploaded. Passwords, one-time codes, card numbers and anything a password manager marks as secret are never saved. iOS shows its own \"Allow Paste\" prompt when a keyboard reads the clipboard by itself; the Paste button in the clipboard panel avoids it. Clearing happens the next time the keyboard opens.")
        }
    }

    private var phrasesSection: some View {
        Section {
            ForEach(settings.pinnedPhrases, id: \.self) { Text($0) }
                .onDelete { settings.pinnedPhrases.remove(atOffsets: $0) }
                .onMove { settings.pinnedPhrases.move(fromOffsets: $0, toOffset: $1) }
            HStack {
                TextField("Add a phrase", text: $newPhrase)
                Button("Add") {
                    let p = newPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !p.isEmpty, !settings.pinnedPhrases.contains(p) { settings.pinnedPhrases.append(p) }
                    newPhrase = ""
                }
            }
        } header: {
            Text("Pinned phrases (Snippets)")
        } footer: {
            Text("Shown in the Snippets panel together with your text shortcuts. Tap one to insert it.")
        }
    }

    private var cursorSection: some View {
        Section {
            Toggle("Space bar cursor control", isOn: $settings.spaceTrackpad)
        } header: {
            Text("Cursor")
        } footer: {
            Text("Hold the space bar for a moment, then slide left or right to move the cursor. Release without sliding to type a space. iOS lets a keyboard move the cursor but not select text, select all or undo.")
        }
    }
}
