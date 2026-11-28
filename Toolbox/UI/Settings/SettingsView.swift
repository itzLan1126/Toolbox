import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            FeaturesSettingsView()
                .tabItem { Label("Features", systemImage: "square.grid.2x2") }
            ShortcutsSettingsView()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 520)
    }
}

#Preview {
    SettingsView()
        .environment(SettingsStore())
        .environment(Updater())
}
