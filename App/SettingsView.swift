import SwiftUI

/// Root of the settings app: Home list with a live keyboard preview, plus the first-run setup guide.
struct SettingsView: View {
    @StateObject private var model = SettingsModel()
    @State private var path: [Route] = Route.launchPath(AppLaunch.route)

    var body: some View {
        NavigationStack(path: $path) {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .appearance: AppearanceView()
                    case .customTheme: CustomThemeView()
                    case .layout: LayoutView()
                    case .typing: TypingView()
                    case .ai: IntelligenceView()
                    case .feedback: FeedbackView()
                    case .toolbar: ToolbarSettingsView()
                    case .toolbarButtons: ToolbarButtonsView()
                    case .shortcuts: TextExpansionView(initialTab: .shortcuts)
                    case .dictionary: TextExpansionView(initialTab: .dictionary)
                    case .privacy: PrivacyView()
                    case .about: AboutView()
                    case .acknowledgements: AcknowledgementsView()
                    }
                }
        }
        .environmentObject(model)
        .preferredColorScheme(AppLaunch.colorScheme)
        .fullScreenCover(item: $model.setup) { request in
            SetupGuideView(startStep: request.step)
                .environmentObject(model)
        }
        .onAppear {
            if let step = AppLaunch.setupStep {
                model.setup = SetupRequest(step: step)
            } else if AppLaunch.route == nil, !UserDefaults.standard.bool(forKey: SetupKeys.onboarded) {
                model.setup = SetupRequest(step: 1)
            }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var model: SettingsModel
    @AppStorage(SetupKeys.added) private var stepAdded = false
    @AppStorage(SetupKeys.fullAccess) private var stepAccess = false
    @AppStorage(SetupKeys.switched) private var stepSwitched = false

    private var setupDone: Bool { stepAdded && stepAccess && stepSwitched }
    private var doneCount: Int { [stepAdded, stepAccess, stepSwitched].filter { $0 }.count }

    var body: some View {
        let s = model.settings
        List {
            Section {
                KeyboardPreviewCard(settings: s)
                    .listRowInsets(EdgeInsets(top: DS.s2, leading: DS.s4, bottom: DS.s2, trailing: DS.s4))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } footer: {
                Text("This is the real keyboard. It updates the moment you change a setting.")
            }

            Section {
                SyncStatusCard()
                    .listRowInsets(EdgeInsets(top: DS.s2, leading: DS.s4, bottom: DS.s2, trailing: DS.s4))
                    .listRowBackground(Color.clear)
            }

            if !setupDone {
                Section {
                    Button { model.setup = SetupRequest(step: 1) } label: {
                        HStack(spacing: DS.s3) {
                            IconTile(symbol: "keyboard.badge.ellipsis", color: .accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Finish setting up").font(.headline).foregroundStyle(.primary)
                                Text(doneCount == 0 ? "Three quick steps to start typing with OpenBoard"
                                                     : "\(doneCount) of 3 steps done")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.setup")
                    .listRowBackground(Color.accentColor.opacity(0.12))
                }
            }

            Section("Look & feel") {
                row(.appearance, "paintpalette.fill", .pink, "Appearance", SettingsSummary.appearance(s))
                row(.layout, "slider.horizontal.3", .orange, "Layout & keys", SettingsSummary.layout(s))
            }
            Section("Typing") {
                row(.typing, "textformat.abc", .blue, "Typing & autocorrect", SettingsSummary.typing(s))
                row(.ai, "sparkles", .indigo, "AI & intelligence", SettingsSummary.ai(s))
            }
            Section("Feedback & tools") {
                row(.feedback, "hand.tap.fill", .red, "Sound & haptics", SettingsSummary.feedback(s))
                row(.toolbar, "doc.on.clipboard.fill", .teal, "Toolbar & clipboard", SettingsSummary.toolbar(s))
                row(.shortcuts, "text.badge.plus", .green, "Text shortcuts & dictionary", SettingsSummary.text(s))
            }
            Section("Your data") {
                row(.privacy, "hand.raised.fill", .blue, "Privacy & data", "Everything stays on this iPhone")
                row(.about, "info.circle.fill", .gray, "About OpenBoard", nil)
            }
        }
        .navigationTitle("OpenBoard")
    }

    private func row(_ route: Route, _ symbol: String, _ color: Color, _ title: String, _ summary: String?) -> some View {
        NavigationLink(value: route) {
            SettingsRowLabel(symbol: symbol, color: color, title: title, summary: summary)
        }
        .accessibilityIdentifier("home.row.\(title)")
    }
}
