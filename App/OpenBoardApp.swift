import SwiftUI

@main
struct OpenBoardApp: App {
    var body: some Scene {
        WindowGroup {
            if CommandLine.arguments.contains("-UITestKeyboardHost") {
                UITestKeyboardHost()
            } else {
                SettingsView()
            }
        }
    }
}
