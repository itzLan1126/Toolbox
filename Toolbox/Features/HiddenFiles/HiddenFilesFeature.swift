import SwiftUI

/// Sets Finder's AppleShowAllFiles preference and restarts Finder.
@MainActor @Observable
final class HiddenFilesFeature: Feature {
    let id = "hiddenFiles"
    let title = String(localized: "Show Hidden Files")
    let systemImage = "eye.fill"
    let tint = Color.indigo

    private static let key = "AppleShowAllFiles" as CFString
    private static let finder = "com.apple.finder" as CFString

    /// Bumped to re-render when the preference may have changed; `isOn` itself is always read live.
    private var revision = 0
    var isOn: Bool {
        _ = revision
        return Self.read()
    }

    init() {
        // `defaults write` can change it behind our back; re-render when a Toolbox window comes forward.
        // Finder's ⌘⇧. only flips the current Finder session and never writes this preference, so it can't be followed.
        // ponytail: The observer lives for the lifetime of the registry singleton.
        _ = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.revision += 1 }
        }
    }

    /// Always re-applies, so retrying after a failed Finder restart restarts it again.
    func setOn(_ on: Bool) {
        CFPreferencesSetAppValue(Self.key, on as CFBoolean, Self.finder)
        let didSynchronize = CFPreferencesAppSynchronize(Self.finder)
        revision += 1
        guard didSynchronize else {
            showFailure()
            return
        }

        // killall's exit status is ignored: it fails only when Finder isn't running, and Finder reads the value at launch.
        if (try? Process.run(URL(fileURLWithPath: "/usr/bin/killall"), arguments: ["Finder"])) == nil { showFailure() }
    }

    private func showFailure() {
        showAlert(badge: ("exclamationmark", .systemOrange), title: String(localized: "Couldn't show or hide hidden files"), message: String(localized: "Please try again."))
    }

    private static func read() -> Bool {
        CFPreferencesAppSynchronize(finder)
        let value = CFPreferencesCopyAppValue(key, finder)
        // Older macOS wrote "YES"/"TRUE" strings; accept either form.
        if let b = value as? Bool { return b }
        if let s = value as? String { return ["yes", "true", "1"].contains(s.lowercased()) }
        return false
    }
}
