import SwiftUI

struct ShortcutsSettingsView: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Form {
            ForEach(settings.orderedFeatures, id: \.id) { feature in
                LabeledContent {
                    ShortcutManager.recorder(for: feature.id)
                } label: {
                    Label {
                        Text(feature.title)
                    } icon: {
                        FeatureIcon(feature: feature)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview {
    ShortcutsSettingsView()
        .environment(SettingsStore())
}
