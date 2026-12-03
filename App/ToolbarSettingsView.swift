import SwiftUI

/// Toolbar, clipboard history rules, pinned phrases and cursor options.
struct ToolbarSettingsView: View {
    @EnvironmentObject private var model: SettingsModel
    @State private var newPhrase = ""

    private var phraseIssue: String? {
        let p = newPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.isEmpty { return nil }
        return model.settings.pinnedPhrases.contains(p) ? "That phrase is already pinned." : nil
    }

    private var canAddPhrase: Bool {
        !newPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && phraseIssue == nil
    }

    var body: some View {
        List {
            InlinePreviewRow(settings: model.settings)
            Section {
                NavigationLink(value: Route.toolbarButtons) {
                    SettingsRowLabel(symbol: "square.grid.2x2.fill", color: .teal, title: "Toolbar buttons",
                                     summary: "\(ToolbarLayout.visibleItems(model.settings.toolbarItems).count) shown · drag to reorder")
                }
                .accessibilityIdentifier("toolbar.buttons")
            } footer: {
                Text("Tap the arrow at the left of the suggestion bar to open the toolbar.")
            }

            Section {
                Picker("Delete unpinned clips", selection: $model.settings.clipboardExpiry) {
                    ForEach(ClipExpiry.allCases) { Text($0.title).tag($0) }
                }
                .frame(minHeight: 44)
                Stepper("Keep up to \(model.settings.clipboardMaxItems) clips",
                        value: $model.settings.clipboardMaxItems, in: 5...100, step: 5)
                    .frame(minHeight: 44)
                DataActionButton(
                    title: "Clear clipboard history", symbol: "trash",
                    confirmTitle: "Clear clipboard history?",
                    confirmMessage: "Every clip the keyboard saved is deleted, including pinned ones.",
                    confirmButton: "Clear history",
                    doneText: "Requested. The keyboard clears it the next time it opens.",
                    action: { model.settings.clipboardClearToken += 1 })
            } header: {
                Text("Clipboard history")
            } footer: {
                Text("Needs Full Access. Text only. Clips stay inside the keyboard on this iPhone and are never uploaded. Passwords, one-time codes, card numbers and anything a password manager marks as secret are never saved. iOS shows its own “Allow Paste” prompt when a keyboard reads the clipboard by itself; the Paste button in the clipboard panel avoids it.")
            }

            Section {
                if model.settings.pinnedPhrases.isEmpty {
                    Text("No pinned phrases yet.").foregroundStyle(.secondary).frame(minHeight: 44, alignment: .leading)
                }
                ForEach(model.settings.pinnedPhrases, id: \.self) { Text($0) }
                    .onDelete { model.settings.pinnedPhrases.remove(atOffsets: $0) }
                HStack(spacing: DS.s2) {
                    TextField("Add a phrase", text: $newPhrase)
                        .submitLabel(.done)
                        .onSubmit { addPhrase() }
                    Button("Add") { addPhrase() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canAddPhrase)
                }
                .frame(minHeight: 44)
            } header: {
                Text("Pinned phrases")
            } footer: {
                if let issue = phraseIssue {
                    Text(issue).foregroundStyle(.red)
                } else {
                    Text("Shown in the Snippets panel together with your text shortcuts. Tap one to insert it. Swipe left to delete.")
                }
            }

            Section {
                ToggleRow(title: "Space bar cursor control", symbol: "arrow.left.and.right", color: .indigo,
                          isOn: $model.settings.spaceTrackpad)
            } header: {
                Text("Cursor")
            } footer: {
                Text("Hold the space bar for a moment, then slide left or right to move the cursor. Release without sliding to type a space. iOS lets a keyboard move the cursor but not select text, select all or undo.")
            }
        }
        .navigationTitle("Toolbar & clipboard")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addPhrase() {
        guard canAddPhrase else { return }
        model.settings.pinnedPhrases.append(newPhrase.trimmingCharacters(in: .whitespacesAndNewlines))
        newPhrase = ""
    }
}

/// Reorder and hide toolbar buttons. The list is always in edit mode so the drag handles are visible.
struct ToolbarButtonsView: View {
    @EnvironmentObject private var model: SettingsModel

    var body: some View {
        List {
            InlinePreviewRow(settings: model.settings)
            Section {
                ForEach($model.settings.toolbarItems) { $entry in
                    if let item = entry.item {
                        HStack(spacing: DS.s3) {
                            IconTile(symbol: item.symbol, color: entry.visible ? .teal : .gray)
                            Toggle(item.title, isOn: $entry.visible)
                        }
                        .frame(minHeight: 44)
                    }
                }
                .onMove { model.settings.toolbarItems = ToolbarLayout.moved(model.settings.toolbarItems, from: $0, to: $1) }
            } footer: {
                Text("Drag the handles to reorder. Switch off what you don’t use.")
            }
            Section {
                Button("Reset to default") { model.settings.toolbarItems = ToolbarLayout.defaultEntries }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Toolbar buttons")
        .navigationBarTitleDisplayMode(.inline)
        .pinnedPreview(model.settings)
    }
}
