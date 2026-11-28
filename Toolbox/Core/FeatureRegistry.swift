import Foundation

/// Every feature. Register new tools here; menu order is user-defined in `SettingsStore`.
@MainActor
enum FeatureRegistry {
    static let all: [any Feature] = [
        KeepAwakeFeature(),
        HiddenFilesFeature(),
        CleaningModeFeature(),
    ]
}
