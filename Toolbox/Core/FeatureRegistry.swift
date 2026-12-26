import Foundation

/// Every feature. Register new tools here; menu order is user-defined in `SettingsStore`.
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
