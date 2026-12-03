import SwiftUI

@main
struct OpenBoardApp: App {
    init() { UITestSupport.applyLaunchSettings() } // no-op unless launched with -UITestKeyboardHost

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
