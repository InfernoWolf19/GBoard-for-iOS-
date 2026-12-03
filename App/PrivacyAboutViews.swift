import SwiftUI

// MARK: - Privacy & data

struct PrivacyView: View {
    @EnvironmentObject private var model: SettingsModel
    @State private var confirmReset = false

    var body: some View {
        List {
            Section {
                Callout(symbol: "lock.shield.fill", tint: .green, title: "Nothing is sent anywhere",
                        text: "OpenBoard contains no networking code. It has no accounts, no analytics and no servers, so your typing cannot leave this iPhone.")
                    .listRowInsets(EdgeInsets(top: DS.s3, leading: DS.s4, bottom: DS.s3, trailing: DS.s4))
                    .listRowBackground(Color.clear)
            }

            Section {
                SyncStatusCard()
                    .listRowInsets(EdgeInsets(top: DS.s2, leading: DS.s4, bottom: DS.s2, trailing: DS.s4))
                    .listRowBackground(Color.clear)
            } header: {
                Text("Settings sync")
            }

            Section("Where your data lives") {
                InfoRow(symbol: "gearshape.fill", color: .gray, title: "Your settings",
                        text: "Theme, toggles, shortcuts, dictionary and pinned phrases. Stored in a storage area shared only between this app and the OpenBoard keyboard. Only this app writes to it; the keyboard just reads.")
                InfoRow(symbol: "brain.head.profile", color: .pink, title: "Learned words",
                        text: "Words and phrases the keyboard picks up while you type. Kept in the keyboard’s own private storage. The app cannot see them.")
                InfoRow(symbol: "doc.on.clipboard.fill", color: .teal, title: "Clipboard history",
                        text: "Text you copied, only with Full Access on. Kept in the keyboard’s private storage. Passwords, codes and card numbers are skipped.")
                InfoRow(symbol: "network.slash", color: .green, title: "Sent to anyone",
                        text: "Nothing. There is no code in OpenBoard that can make a network connection.")
            }

            Section {
                DataActionButton(
                    title: "Forget learned words", symbol: "brain.head.profile",
                    confirmTitle: "Forget learned words?",
                    confirmMessage: "OpenBoard erases what it learned from your typing. Your dictionary and shortcuts are kept.",
                    confirmButton: "Forget learned words",
                    doneText: "Requested. The keyboard erases it the next time it opens.",
                    action: { model.settings.learningResetToken += 1 })
                DataActionButton(
                    title: "Clear clipboard history", symbol: "doc.on.clipboard",
                    confirmTitle: "Clear clipboard history?",
                    confirmMessage: "Every clip the keyboard saved is deleted, including pinned ones.",
                    confirmButton: "Clear history",
                    doneText: "Requested. The keyboard clears it the next time it opens.",
                    action: { model.settings.clipboardClearToken += 1 })
            } header: {
                Text("Erase")
            } footer: {
                Text("The app cannot reach the keyboard’s private storage directly, so it leaves a note and the keyboard erases the data the next time it opens.")
            }

            Section {
                Button("Reset all settings", role: .destructive) { confirmReset = true }
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("privacy.reset")
            } footer: {
                Text("Puts every option back to its default. Your learned words and clipboard history are not touched.")
            }
        }
        .navigationTitle("Privacy & data")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Reset all settings?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset all settings", role: .destructive) { model.resetAllSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Theme, layout, typing options, shortcuts and dictionary go back to their defaults.")
        }
    }
}

// MARK: - About

struct AboutView: View {
    @EnvironmentObject private var model: SettingsModel

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(v) (\(b))"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: DS.s2) {
                    Image(systemName: "keyboard.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 88, height: 88)
                        .background(LinearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .accessibilityHidden(true)
                    Text("OpenBoard").font(.title2.bold())
                    Text(version).font(.footnote).foregroundStyle(.secondary)
                    Text("A private, customisable keyboard that works on your iPhone and nowhere else.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.s2)
                .listRowBackground(Color.clear)
            }
            Section {
                Button { model.setup = SetupRequest(step: 1) } label: {
                    SettingsRowLabel(symbol: "keyboard.badge.ellipsis", color: .blue, title: "Setup guide", summary: "Add the keyboard and allow Full Access")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("about.setup")
                NavigationLink(value: Route.acknowledgements) {
                    SettingsRowLabel(symbol: "heart.text.square.fill", color: .pink, title: "Acknowledgements", summary: "Licences and attributions")
                }
                .accessibilityIdentifier("about.acknowledgements")
                NavigationLink(value: Route.privacy) {
                    SettingsRowLabel(symbol: "hand.raised.fill", color: .blue, title: "Privacy & data")
                }
            }
            Section {
                Text(Legal.trademarkNotice)
                    .font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("Independence")
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Acknowledgements

struct AcknowledgementsView: View {
    var body: some View {
        List {
            Section {
                Text(Legal.tatoebaAttribution)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("ack.tatoeba")
                Text(Legal.changesNotice).font(.footnote).foregroundStyle(.secondary)
                if let url = URL(string: Legal.tatoebaURL) {
                    Link(destination: url) { Label("Tatoeba Project", systemImage: "arrow.up.right.square").frame(minHeight: 44) }
                }
                if let url = URL(string: Legal.licenceURL) {
                    Link(destination: url) { Label("CC BY 2.0 FR licence", systemImage: "arrow.up.right.square").frame(minHeight: 44) }
                }
            } header: {
                Text("Language model: Tatoeba")
            } footer: {
                Text("Opening a link leaves OpenBoard and uses your browser. OpenBoard itself makes no network connections.")
            }

            Section {
                Text(Legal.supplementNotice)
            } header: {
                Text("Chat vocabulary")
            }

            Section {
                Text("The interface uses Apple’s SF Symbols.")
            } header: {
                Text("Symbols")
            }

            Section {
                Text(Legal.trademarkNotice).font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("Trademarks")
            }
        }
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }
}
