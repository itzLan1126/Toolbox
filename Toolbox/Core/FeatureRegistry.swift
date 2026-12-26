import Foundation

/// Every feature. Register new tools here; menu order is user-defined in `SettingsStore`.
@MainActor
enum FeatureRegistry {
    static let keepAwake = KeepAwakeFeature(defaults: SettingsStore.appDefaults)
    static let all: [any Feature] = [
        KeepDisplayOnFeature(defaults: SettingsStore.appDefaults),
        HiddenFilesFeature(),
        CleaningModeFeature(),
        keepAwake,
    ] + [DarkModeFeature()].compactMap { $0 }
}
