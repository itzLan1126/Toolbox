import SwiftUI

/// Sets Finder's AppleShowAllFiles preference and restarts Finder.
@MainActor @Observable
final class HiddenFilesFeature: ToggleFeature {
    let id = "hiddenFiles"
    let title = String(localized: "Show Hidden Files")
    let systemImage = "eye.fill"
    let tint = Color.indigo

    private static let key = "AppleShowAllFiles" as CFString
    private let finder: CFString

    /// Re-read only when the preference may have changed: reading syncs Finder's preferences, too slow for every render.
    private(set) var isOn: Bool

    init(finder: CFString = "com.apple.finder" as CFString) {
        self.finder = finder
        isOn = Self.read(finder)
        // `defaults write` can change it behind our back; re-render when a Toolbox window comes forward.
        // Finder's ⌘⇧. only flips the current Finder session and never writes this preference, so it can't be followed.
        // ponytail: The observer lives for the lifetime of the registry singleton.
        _ = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isOn = Self.read(self.finder)
            }
        }
    }

    func toggle() {
        setOn(!Self.read(finder))
    }

    /// Always re-applies, so retrying after a failed Finder restart restarts it again.
    func setOn(_ on: Bool) {
        CFPreferencesSetAppValue(Self.key, on as CFBoolean, finder)
        let didSynchronize = CFPreferencesAppSynchronize(finder)
        isOn = Self.read(finder)
        guard didSynchronize else {
            showFailure()
            return
        }

        // SIGTERM like `killall Finder`, so Finder relaunches. No Finder running (or already gone) is fine: it reads the value at launch.
        let restarted = NSRunningApplication.runningApplications(withBundleIdentifier: finder as String)
            .allSatisfy { kill($0.processIdentifier, SIGTERM) == 0 || errno == ESRCH }
        if !restarted { showFailure() }
    }

    private func showFailure() {
        showAlert(badge: ("exclamationmark", .systemOrange), title: String(localized: "Couldn't show or hide hidden files"), message: String(localized: "Please try again."))
    }

    private static func read(_ finder: CFString) -> Bool {
        CFPreferencesAppSynchronize(finder)
        let value = CFPreferencesCopyAppValue(key, finder)
        // Older macOS wrote "YES"/"TRUE" strings; accept either form.
        if let b = value as? Bool { return b }
        if let s = value as? String { return ["yes", "true", "1"].contains(s.lowercased()) }
        return false
    }
}
