import SwiftUI
import AudioToolbox

// MARK: - Typing & autocorrect

struct TypingView: View {
    @EnvironmentObject private var model: SettingsModel

    var body: some View {
        List {
            InlinePreviewRow(settings: model.settings)
            Section {
                ForEach(AutocorrectLevel.allCases) { level in
                    AutocorrectOption(level: level, selected: model.settings.autocorrect == level) {
                        model.settings.autocorrect = level
                    }
                }
            } header: {
                Text("Autocorrect")
            } footer: {
                Text("Backspace right after a correction puts back exactly what you typed.")
            }

            Section("As you type") {
                ToggleRow(title: "Suggestion bar", detail: "Three word suggestions above the keys.", symbol: "rectangle.3.group.fill", color: .blue,
                          isOn: $model.settings.showSuggestions)
                ToggleRow(title: "Auto-capitalisation", detail: "Starts sentences and names with a capital letter.", symbol: "textformat.size", color: .indigo,
                          isOn: $model.settings.autoCapitalize)
                ToggleRow(title: "Double-space for a period", detail: "Tap space twice to type “. ” and start a new sentence.", symbol: "arrow.turn.down.right", color: .orange,
                          isOn: $model.settings.doubleSpacePeriod)
                ToggleRow(title: "Glide typing", detail: "Slide across the letters of a word instead of tapping each one.", symbol: "scribble.variable", color: .purple,
                          isOn: $model.settings.glideTyping)
                ToggleRow(title: "Long-press for accents", detail: "Hold a letter for é, ü, ñ and other variants.", symbol: "a.circle.fill", color: .teal,
                          isOn: $model.settings.longPressAccents)
            }

            Section {
                ToggleRow(title: "Learn from my typing", detail: "Remembers the words and names you use so suggestions fit you.", symbol: "brain.head.profile", color: .pink,
                          isOn: $model.settings.learnFromTyping)
                DataActionButton(
                    title: "Forget what the keyboard learned", symbol: "trash",
                    confirmTitle: "Forget learned words?",
                    confirmMessage: "OpenBoard erases the words and phrases it learned from your typing. Your dictionary and shortcuts are not touched.",
                    confirmButton: "Forget learned words",
                    doneText: "Requested. The keyboard erases it the next time it opens.",
                    action: { model.settings.learningResetToken += 1 })
            } header: {
                Text("Learning")
            } footer: {
                Text("What it learns never leaves the keyboard’s private storage on this iPhone.")
            }
        }
        .navigationTitle("Typing & autocorrect")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AutocorrectOption: View {
    let level: AutocorrectLevel
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: DS.s3) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: DS.s2) {
                        Text(level.title).font(.headline).foregroundStyle(.primary)
                        if level == .gentle {
                            Text("Recommended")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.green.opacity(0.15), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }
                    Text(level.blurb).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let ex = level.example {
                        HStack(spacing: 6) {
                            Text(ex.typed).strikethrough().foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                            Text(ex.becomes).fontWeight(.semibold)
                        }
                        .font(.footnote.monospaced())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("autocorrect.\(level.rawValue)")
    }
}

// MARK: - AI & intelligence

struct IntelligenceView: View {
    @EnvironmentObject private var model: SettingsModel
    @State private var running = false
    @State private var report: AppleModelReport?

    var body: some View {
        List {
            Section {
                InfoRow(symbol: "bolt.fill", color: .orange, title: "1. Built-in language model",
                        text: "A compact English model bundled with the keyboard. It predicts the next word, fixes typos and learns your vocabulary instantly, with no waiting.",
                        badge: "Always on")
                InfoRow(symbol: "sparkles", color: .indigo, title: "2. Apple’s on-device model",
                        text: "Adds ✨ rewrites such as friendlier, shorter or more formal. Needs an iPhone that supports Apple Intelligence, running iOS 26 or later.",
                        badge: "When available")
                InfoRow(symbol: "lock.iphone", color: .green, title: "3. Nothing leaves your iPhone",
                        text: "Both run entirely on this device. OpenBoard contains no networking code, so your text cannot be sent anywhere.",
                        badge: "Always")
            } header: {
                Text("How OpenBoard thinks")
            }

            Section {
                ToggleRow(title: "Use Apple’s on-device model",
                          detail: "When this iPhone supports it. Otherwise OpenBoard quietly uses the built-in engine.",
                          symbol: "sparkles", color: .indigo,
                          isOn: Binding(get: { model.settings.aiMode == .auto },
                                        set: { model.settings.aiMode = $0 ? .auto : .off }))
                ToggleRow(title: "✨ Rewrite & fix actions",
                          detail: "The sparkle button beside the suggestions. On devices without Apple’s model it offers a spelling fix only.",
                          symbol: "wand.and.stars", color: .purple,
                          isOn: $model.settings.aiRewriteActions)
            } header: {
                Text("Settings")
            }

            Section {
                Button { runCheck() } label: {
                    HStack {
                        Label("Check Apple on-device model", systemImage: "stethoscope")
                        Spacer()
                        if running { ProgressView() }
                    }
                    .frame(minHeight: 44)
                }
                .disabled(running)
                .accessibilityIdentifier("ai.check")
                if let report {
                    ReportCard(report: report)
                        .listRowInsets(EdgeInsets(top: DS.s3, leading: DS.s4, bottom: DS.s3, trailing: DS.s4))
                }
            } header: {
                Text("Check this iPhone")
            } footer: {
                Text("Runs a tiny test from this app. The keyboard has stricter limits than an app, so if iOS blocks the model there, OpenBoard falls back to its built-in engine on its own.")
            }
        }
        .navigationTitle("AI & intelligence")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func runCheck() {
        running = true
        Task {
            let raw = await AppleModelProbe.run(process: "app")
            report = AppleModelReportParser.parse(raw)
            running = false
        }
    }
}

struct ReportCard: View {
    let report: AppleModelReport

    private var color: Color {
        switch report.status {
        case .working: return .green
        case .unavailable, .needsNewerOS: return .orange
        case .failed, .unknown: return .red
        }
    }

    private var symbol: String {
        switch report.status {
        case .working: return "checkmark.circle.fill"
        case .unavailable, .needsNewerOS: return "exclamationmark.triangle.fill"
        case .failed, .unknown: return "xmark.octagon.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Callout(symbol: symbol, tint: color, title: report.headline, text: report.advice)
            DisclosureGroup("Technical details") {
                Text(report.technical)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.footnote)
        }
    }
}

// MARK: - Sound & haptics

struct FeedbackView: View {
    @EnvironmentObject private var model: SettingsModel

    var body: some View {
        List {
            Section {
                ToggleRow(title: "Haptic feedback", detail: "A tap under your finger on every key.", symbol: "hand.tap.fill", color: .red,
                          isOn: $model.settings.haptics)
                if model.settings.haptics {
                    ForEach(HapticStrength.allCases) { strength in
                        Button {
                            model.settings.hapticStrength = strength
                            HapticDemo.play(strength)
                        } label: {
                            HStack(spacing: DS.s3) {
                                Image(systemName: model.settings.hapticStrength == strength ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(model.settings.hapticStrength == strength ? Color.accentColor : Color.secondary)
                                Text(strength.title).foregroundStyle(.primary)
                                Spacer(minLength: 0)
                                Text("Tap to feel").font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(model.settings.hapticStrength == strength ? [.isSelected] : [])
                        .accessibilityIdentifier("haptic.\(strength.rawValue)")
                    }
                }
            } header: {
                Text("Haptics")
            } footer: {
                if model.settings.haptics { Text("Tap a strength to feel it now. The keyboard uses the one you pick.") }
            }

            Section {
                ToggleRow(title: "Key click sound", detail: "The classic click while you type.", symbol: "speaker.wave.2.fill", color: .orange,
                          isOn: $model.settings.soundClicks)
                HStack(spacing: DS.s2) {
                    soundButton("Letter", KeyFeedback.letterSound)
                    soundButton("Delete", KeyFeedback.deleteSound)
                    soundButton("Shift", KeyFeedback.modifierSound)
                }
                .padding(.vertical, 2)
            } header: {
                Text("Sound")
            } footer: {
                Text("These are the same system sounds the keyboard plays.")
            }

            Section {
                Callout(symbol: "lock.open.fill", tint: .blue, title: "Needs Full Access",
                        text: "iOS only lets a keyboard use the Taptic Engine and the speaker when Full Access is on. Without it the keyboard stays silent and still. OpenBoard has no networking code, so Full Access never sends your typing anywhere.")
                    .listRowInsets(EdgeInsets(top: DS.s3, leading: DS.s4, bottom: 0, trailing: DS.s4))
                    .listRowBackground(Color.clear)
                if !SettingsStore.isSharedContainerAvailable {
                    Callout(symbol: "exclamationmark.triangle.fill", tint: .orange, title: "Switch them on in the keyboard",
                            text: "This installation can’t share settings with the keyboard, so the switches on this page won’t reach it. Turn sounds and haptics on from the keyboard’s ⚙︎ panel (tap ⌄ › ⚙︎ in its toolbar), and allow Full Access.")
                        .listRowInsets(EdgeInsets(top: DS.s2, leading: DS.s4, bottom: DS.s3, trailing: DS.s4))
                        .listRowBackground(Color.clear)
                } else {
                    SyncStatusCard()
                        .listRowInsets(EdgeInsets(top: DS.s2, leading: DS.s4, bottom: DS.s3, trailing: DS.s4))
                        .listRowBackground(Color.clear)
                }
                Button { openAppSettings() } label: {
                    Label("Open Settings", systemImage: "gearshape").frame(minHeight: 44)
                }
            }
        }
        .navigationTitle("Sound & haptics")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func soundButton(_ title: String, _ id: UInt32) -> some View {
        Button { SoundDemo.play(id) } label: {
            VStack(spacing: 4) {
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Color.accentColor)
                Text(title).font(.footnote)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(title) sound")
    }
}

enum HapticDemo {
    static func play(_ strength: HapticStrength) {
        let style: UIImpactFeedbackGenerator.FeedbackStyle
        switch strength {
        case .light: style = .light
        case .medium: style = .medium
        case .heavy: style = .heavy
        }
        let g = UIImpactFeedbackGenerator(style: style)
        g.prepare()
        g.impactOccurred()
    }
}

enum SoundDemo {
    static func play(_ id: UInt32) { AudioServicesPlaySystemSound(id) }
}
