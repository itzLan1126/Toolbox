import KeyboardShortcuts
import SwiftUI

/// The only place that knows about KeyboardShortcuts. Shortcuts are keyed by feature id and stored in UserDefaults.
@MainActor @Observable
final class ShortcutManager {
    static let shared = ShortcutManager()

    private var revision = 0

    private init() {}

    static func register(showPicker: @escaping (any SelectionFeature) -> Void) {
        for feature in FeatureRegistry.all {
            let name = KeyboardShortcuts.Name(feature.id)
            switch feature.control {
            case .toggle(let toggle):
                KeyboardShortcuts.onKeyUp(for: name) { [weak toggle] in toggle?.toggle() }
            case .selection(let selection):
                KeyboardShortcuts.onKeyUp(for: name) { showPicker(selection) }
            }
        }
    }

    func label(for id: String) -> String? {
        _ = revision
        return KeyboardShortcuts.getShortcut(for: .init(id))?.description
    }

    static func recorder(for id: String) -> some View {
        KeyboardShortcuts.Recorder(for: .init(id), onChange: { _ in shared.revision += 1 })
            .shortcutValidation { shortcut in
                guard let owner = feature(using: shortcut, besides: id, in: FeatureRegistry.all) else { return .allow }
                return .disallow(reason: String(localized: "This shortcut is already used by “\(owner.title)”."))
            }
    }

    static func feature(
        using shortcut: KeyboardShortcuts.Shortcut,
        besides id: String,
        in features: [any Feature]
    ) -> (any Feature)? {
        features.first { $0.id != id && KeyboardShortcuts.getShortcut(for: .init($0.id)) == shortcut }
    }
}
