import SwiftUI

@main
struct OpenBoardApp: App {
    var body: some Scene {
        WindowGroup { SetupView() }
    }
}

struct SetupView: View {
    @State private var text = ""
    @State private var probeResult = "Not run yet"

    var body: some View {
        NavigationStack {
            Form {
                Section("Enable the keyboard") {
                    Text("1. Open Settings → General → Keyboard → Keyboards")
                    Text("2. Tap Add New Keyboard… and choose OpenBoard")
                    Text("3. In any text field, hold 🌐 and pick OpenBoard")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                Section("Apple on-device model") {
                    Button("Run model probe (host app)") {
                        probeResult = "Running…"
                        Task { probeResult = await AppleModelProbe.run(process: "app") }
                    }
                    Text(probeResult).font(.footnote).textSelection(.enabled)
                }
                Section("Try it") {
                    TextField("Type here…", text: $text, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("OpenBoard")
        }
    }
}
