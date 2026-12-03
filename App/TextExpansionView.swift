import SwiftUI

enum TextTab: String, CaseIterable, Identifiable {
    case shortcuts = "Shortcuts"
    case dictionary = "Dictionary"
    var id: String { rawValue }
}

private enum EditorTarget: Identifiable {
    case new
    case edit(TextShortcut)
    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let s): return s.id.uuidString
        }
    }
    var shortcut: TextShortcut? {
        if case .edit(let s) = self { return s }
        return nil
    }
}

/// Text shortcuts (omw -> On my way!) and the personal dictionary, in one screen with a segmented switch.
struct TextExpansionView: View {
    let initialTab: TextTab
    @EnvironmentObject private var model: SettingsModel
    @State private var tab: TextTab
    @State private var editor: EditorTarget?
    @State private var newWord = ""
    @State private var wordTouched = false
    @FocusState private var wordFocused: Bool

    init(initialTab: TextTab) {
        self.initialTab = initialTab
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $tab) {
                    ForEach(TextTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("text.tab")
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: DS.s2, leading: 0, bottom: DS.s2, trailing: 0))
            }
            if tab == .shortcuts { shortcutsContent } else { dictionaryContent }
        }
        .navigationTitle("Shortcuts & dictionary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if tab == .shortcuts {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editor = .new } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add shortcut")
                        .accessibilityIdentifier("shortcuts.add")
                }
            }
        }
        .sheet(item: $editor) { target in
            ShortcutEditor(existing: model.settings.shortcuts, editing: target.shortcut) { saved in
                if let i = model.settings.shortcuts.firstIndex(where: { $0.id == saved.id }) {
                    model.settings.shortcuts[i] = saved
                } else {
                    model.settings.shortcuts.append(saved)
                }
            }
        }
    }

    // MARK: Shortcuts

    @ViewBuilder private var shortcutsContent: some View {
        if model.settings.shortcuts.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("No shortcuts yet", systemImage: "text.badge.plus")
                } description: {
                    Text("Type a short form and OpenBoard expands it, like “omw” into “On my way!”.")
                } actions: {
                    Button("Add a shortcut") { editor = .new }.buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            }
        } else {
            Section {
                ForEach(model.settings.shortcuts) { item in
                    Button { editor = .edit(item) } label: { ShortcutRow(item: item) }
                        .buttonStyle(.plain)
                }
                .onDelete { model.settings.shortcuts.remove(atOffsets: $0) }
            } footer: {
                Text("Expands as soon as you finish typing the shortcut. Matching ignores capital letters. Swipe left to delete.")
            }
        }
    }

    // MARK: Dictionary

    private var wordIssue: DictionaryIssue? {
        DictionaryValidator.validate(newWord, existing: model.settings.personalWords)
    }

    @ViewBuilder private var dictionaryContent: some View {
        Section {
            HStack(spacing: DS.s2) {
                TextField("Add a word", text: $newWord)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($wordFocused)
                    .submitLabel(.done)
                    .onSubmit { addWord() }
                    .onChange(of: newWord) { _, _ in wordTouched = true }
                    .accessibilityIdentifier("dictionary.field")
                Button("Add") { addWord() }
                    .buttonStyle(.borderedProminent)
                    .disabled(wordIssue != nil)
                    .accessibilityIdentifier("dictionary.add")
            }
            .frame(minHeight: 44)
        } footer: {
            if wordTouched, let issue = wordIssue, issue != .empty {
                Text(issue.message).foregroundStyle(.red)
            } else {
                Text("Words here are never autocorrected, and they show up in suggestions. Good for names, places and jargon.")
            }
        }
        if model.settings.personalWords.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("Your dictionary is empty", systemImage: "character.book.closed")
                } description: {
                    Text("Add names, places or terms the keyboard keeps “correcting”.")
                }
                .listRowBackground(Color.clear)
            }
        } else {
            Section {
                ForEach(DictionaryValidator.sorted(model.settings.personalWords), id: \.self) { Text($0) }
                    .onDelete { offsets in
                        let sorted = DictionaryValidator.sorted(model.settings.personalWords)
                        let gone = Set(offsets.map { sorted[$0] })
                        model.settings.personalWords.removeAll { gone.contains($0) }
                    }
            } header: {
                Text(SettingsSummary.count(model.settings.personalWords.count, "word"))
            }
        }
    }

    private func addWord() {
        guard wordIssue == nil else { return }
        model.settings.personalWords.append(DictionaryValidator.clean(newWord))
        newWord = ""
        wordTouched = false
    }
}

struct ShortcutRow: View {
    let item: TextShortcut

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.s3) { trigger; arrow; expansion }
            VStack(alignment: .leading, spacing: DS.s2) { trigger; expansion }
        }
        .frame(minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.trigger) expands to \(item.expansion)")
        .accessibilityHint("Double tap to edit")
    }

    private var trigger: some View {
        Text(item.trigger)
            .font(.subheadline.monospaced().weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Color.accentColor.opacity(0.12), in: Capsule())
            .foregroundStyle(Color.accentColor)
    }

    private var arrow: some View {
        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
    }

    private var expansion: some View {
        Text(item.expansion).foregroundStyle(.primary).lineLimit(2)
    }
}

struct ShortcutEditor: View {
    let existing: [TextShortcut]
    let editing: TextShortcut?
    let onSave: (TextShortcut) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var trigger: String
    @State private var expansion: String
    @State private var touched = false

    init(existing: [TextShortcut], editing: TextShortcut?, onSave: @escaping (TextShortcut) -> Void) {
        self.existing = existing
        self.editing = editing
        self.onSave = onSave
        _trigger = State(initialValue: editing?.trigger ?? "")
        _expansion = State(initialValue: editing?.expansion ?? "")
    }

    private var issue: ShortcutIssue? {
        ShortcutValidator.validate(trigger: trigger, expansion: expansion, existing: existing, editing: editing?.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("When you type") {
                    TextField("Shortcut, for example omw", text: $trigger)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("shortcut.trigger")
                        .onChange(of: trigger) { _, _ in touched = true }
                }
                Section {
                    TextField("For example On my way!", text: $expansion, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityIdentifier("shortcut.expansion")
                        .onChange(of: expansion) { _, _ in touched = true }
                } header: {
                    Text("It becomes")
                } footer: {
                    if touched, let issue {
                        Text(issue.message).foregroundStyle(.red)
                    } else {
                        Text("Capital letters in the shortcut don’t matter.")
                    }
                }
            }
            .navigationTitle(editing == nil ? "New shortcut" : "Edit shortcut")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(TextShortcut(id: editing?.id ?? UUID(),
                                            trigger: ShortcutValidator.clean(trigger),
                                            expansion: ShortcutValidator.clean(expansion)))
                        dismiss()
                    }
                    .disabled(issue != nil)
                    .accessibilityIdentifier("shortcut.save")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
