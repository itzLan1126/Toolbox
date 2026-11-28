import KeyboardShortcuts
import SwiftUI

/// The only place that knows about KeyboardShortcuts. Shortcuts are keyed by feature id and stored in UserDefaults.
@MainActor @Observable
final class ShortcutManager {
    static let shared = ShortcutManager()

    /// Bumped whenever any shortcut changes so labels re-render.
    private var revision = 0

    private init() {}

    static func register(_ feature: any Feature) {
        KeyboardShortcuts.onKeyUp(for: .init(feature.id)) { [weak feature] in
            guard let feature else { return }
            feature.setOn(!feature.isOn)
        }
    }

    /// e.g. "⌃⌥⌘A", or nil when unset.
    func label(for id: String) -> String? {
        _ = revision
        return KeyboardShortcuts.getShortcut(for: .init(id))?.description
    }

    /// Set / change / clear control for the Shortcuts page.
    static func recorder(for id: String) -> some View {
        KeyboardShortcuts.Recorder(for: .init(id), onChange: { _ in shared.revision += 1 })
    }
}
