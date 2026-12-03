import SwiftUI

/// First-run guide (also re-openable from About). Three steps: add the keyboard, allow Full Access, switch to it.
/// iOS does not tell an app which keyboards are enabled or which one is showing, so progress is confirmed by the
/// user (checkmarks), never guessed.
struct SetupGuideView: View {
    let startStep: Int
    @EnvironmentObject private var model: SettingsModel
    @Environment(\.dismiss) private var dismiss
    @State private var step: Int
    @State private var tryText = ""
    @AppStorage(SetupKeys.added) private var stepAdded = false
    @AppStorage(SetupKeys.fullAccess) private var stepAccess = false
    @AppStorage(SetupKeys.switched) private var stepSwitched = false
    @AppStorage(SetupKeys.onboarded) private var onboarded = false

    init(startStep: Int) {
        self.startStep = startStep
        _step = State(initialValue: min(max(startStep, 1), 4))
    }

    private var allDone: Bool { stepAdded && stepAccess && stepSwitched }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(spacing: DS.s5) {
                    switch step {
                    case 1: addStep
                    case 2: accessStep
                    case 3: switchStep
                    default: doneStep
                    }
                }
                .padding(.horizontal, DS.s4)
                .padding(.bottom, DS.s5)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            bottomBar
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack {
            if step <= 3 {
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { i in
                        Capsule()
                            .fill(i <= step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: i == step ? 24 : 8, height: 8)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(step) of 3")
            }
            Spacer()
            Button(step > 3 || onboarded ? "Close" : "Skip for now") { finish() }
                .font(.body)
                .frame(minHeight: 44)
                .accessibilityIdentifier("setup.close")
        }
        .padding(.horizontal, DS.s4)
        .padding(.top, DS.s2)
    }

    private var bottomBar: some View {
        VStack(spacing: DS.s2) {
            Button {
                if step <= 3 { withAnimation { step += 1 } } else { finish() }
            } label: {
                Text(primaryTitle).font(.headline).frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("setup.next")
            if step > 1 && step <= 3 {
                Button("Back") { withAnimation { step -= 1 } }
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, DS.s4)
        .padding(.vertical, DS.s3)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var primaryTitle: String {
        switch step {
        case 1, 2: return "Continue"
        case 3: return allDone ? "Finish" : "Continue"
        default: return "Start typing"
        }
    }

    private func finish() {
        onboarded = true
        dismiss()
        model.setup = nil
    }

    // MARK: Steps

    private var addStep: some View {
        VStack(spacing: DS.s4) {
            SetupIllustration(symbol: "keyboard.fill", badge: "plus.circle.fill", badgeColor: .green, tint: .blue)
            title("Add the keyboard", "OpenBoard has to be switched on once in iOS Settings.")
            VStack(alignment: .leading, spacing: DS.s3) {
                NumberedLine(number: 1, text: "Tap **Open Settings** below.")
                NumberedLine(number: 2, text: "Choose **Keyboards**.")
                NumberedLine(number: 3, text: "Switch on **OpenBoard**.")
            }
            .card()
            Button { openAppSettings() } label: {
                Label("Open Settings", systemImage: "gearshape.fill").frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("setup.openSettings")
            Text("Prefer the long way? Settings > General > Keyboard > Keyboards > Add New Keyboard > OpenBoard.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            doneToggle("I’ve added OpenBoard", isOn: $stepAdded)
        }
    }

    private var accessStep: some View {
        VStack(spacing: DS.s4) {
            SetupIllustration(symbol: "lock.shield.fill", badge: "checkmark.circle.fill", badgeColor: .green, tint: .indigo)
            title("Allow Full Access", "Optional, but it switches on the finishing touches. On the same Settings page, turn on **Allow Full Access**.")
            VStack(alignment: .leading, spacing: DS.s3) {
                InfoRow(symbol: "hand.tap.fill", color: .red, title: "Haptics", text: "A tiny tap under your finger on every key.")
                InfoRow(symbol: "speaker.wave.2.fill", color: .orange, title: "Key sounds", text: "The classic click while you type.")
                InfoRow(symbol: "doc.on.clipboard.fill", color: .teal, title: "Clipboard history", text: "Paste something you copied earlier.")
                InfoRow(symbol: "arrow.triangle.2.circlepath", color: .blue, title: "Settings sync", text: "Reliably hands the choices you make in this app to the keyboard.")
            }
            .card()
            Callout(symbol: "lock.fill", tint: .green, title: "Your typing stays on your iPhone",
                    text: "OpenBoard contains no networking code at all, so it has no way to send anything anywhere. Everything it learns and everything you copy is kept on this device. iOS shows the same generic warning for every keyboard that asks for Full Access; it is Apple’s wording, not a sign that data is collected.")
            Text("Without Full Access OpenBoard still types, suggests and corrects. You only miss the items above.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            doneToggle("Full Access is allowed", isOn: $stepAccess)
        }
    }

    private var switchStep: some View {
        VStack(spacing: DS.s4) {
            SetupIllustration(symbol: "globe", badge: "hand.tap.fill", badgeColor: .orange, tint: .teal)
            title("Switch to OpenBoard", "In any text field, tap the globe key. Hold it to pick from a list.")
            TextField("Tap here, then switch to OpenBoard", text: $tryText, axis: .vertical)
                .lineLimit(2...4)
                .padding(DS.s3)
                .frame(minHeight: 44)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor.opacity(0.4)))
                .accessibilityIdentifier("setup.tryField")
            Callout(symbol: "info.circle.fill", tint: .blue, title: "How to tell it worked",
                    text: "You will see OpenBoard’s suggestion bar above the keys. iOS does not let apps see which keyboard is showing, so confirm it yourself below.")
            doneToggle("I can see the OpenBoard keyboard", isOn: $stepSwitched)
        }
    }

    private var doneStep: some View {
        VStack(spacing: DS.s4) {
            SetupIllustration(symbol: "checkmark.seal.fill", badge: nil, badgeColor: .green, tint: .green)
            title(allDone ? "You’re all set" : "Almost there",
                  allDone ? "OpenBoard is ready. Everything can be changed later from this app."
                          : "You can finish the remaining steps whenever you like. The setup guide is always in About.")
            VStack(alignment: .leading, spacing: DS.s3) {
                CheckLine(done: stepAdded, text: "Keyboard added")
                CheckLine(done: stepAccess, text: "Full Access allowed (optional)")
                CheckLine(done: stepSwitched, text: "Switched to OpenBoard")
            }
            .card()
        }
    }

    // MARK: Helpers

    private func title(_ t: String, _ subtitle: LocalizedStringKey) -> some View {
        VStack(spacing: DS.s2) {
            Text(t).font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text(subtitle).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func doneToggle(_ label: String, isOn: Binding<Bool>) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: DS.s3) {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isOn.wrappedValue ? Color.green : Color.secondary)
                Text(label).foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn.wrappedValue ? [.isSelected] : [])
    }
}

// MARK: - Pieces

/// Big illustration built from SF Symbols only.
struct SetupIllustration: View {
    let symbol: String
    let badge: String?
    let badgeColor: Color
    let tint: Color
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 150

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [tint.opacity(0.9), tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size, height: size)
                .shadow(color: tint.opacity(0.35), radius: 16, y: 8)
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
            if let badge {
                Image(systemName: badge)
                    .font(.system(size: size * 0.28))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, badgeColor)
                    .background(Circle().fill(Color(uiColor: .systemGroupedBackground)).padding(2))
                    .offset(x: size * 0.34, y: size * 0.30)
            }
        }
        .frame(height: size + 16)
        .padding(.top, DS.s2)
        .accessibilityHidden(true)
    }
}

struct NumberedLine: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.s3) {
            Text("\(number)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.accentColor))
                .accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

struct CheckLine: View {
    let done: Bool
    let text: String

    var body: some View {
        HStack(spacing: DS.s3) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.green : Color.secondary)
            Text(text)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "done" : "not done")
    }
}

extension View {
    /// Grouped-list style card for use outside a List.
    func card() -> some View {
        padding(DS.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
