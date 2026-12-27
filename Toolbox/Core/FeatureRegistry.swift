import Foundation

@MainActor
enum FeatureRegistry {
    static let keepAwake = KeepAwakeFeature(defaults: SettingsStore.appDefaults)
    static let all = ([
        KeepDisplayOnFeature(defaults: SettingsStore.appDefaults),
        HiddenFilesFeature(),
        CleaningModeFeature(),
        keepAwake,
        DarkModeFeature(),
    ] as [(any Feature)?]).compactMap { $0 }
}
