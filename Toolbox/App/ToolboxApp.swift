import SwiftUI

@main
struct ToolboxApp: App {
    @NSApplicationDelegateAdaptor private var menuBar: MenuBarController
    @State private var updater = Updater()

    init() {
        FeatureRegistry.all.forEach(ShortcutManager.register)
    }

    var body: some Scene {
        Settings {
            SettingsView()
                .environment(menuBar.settings)
                .environment(updater)
        }
    }
}
