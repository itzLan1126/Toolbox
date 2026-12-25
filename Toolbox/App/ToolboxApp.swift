import SwiftUI

@main
struct ToolboxApp: App {
    @NSApplicationDelegateAdaptor private var menuBar: MenuBarController
    @State private var updater = Updater()

    var body: some Scene {
        Settings {
            SettingsView()
                .environment(menuBar.settings)
                .environment(updater)
        }
    }
}
