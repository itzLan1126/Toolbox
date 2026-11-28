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
        // Finder can change it behind our back (⌘⇧. or `defaults`); re-render when a Toolbox window comes forward.
        // ponytail: The observer lives for the lifetime of the registry singleton.
        _ = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.revision += 1 }
        }
    }

    func setOn(_ on: Bool) {
        guard on != Self.read() else { revision += 1; return }
        CFPreferencesSetAppValue(Self.key, on as CFBoolean, Self.finder)
        let didSynchronize = CFPreferencesAppSynchronize(Self.finder)
        revision += 1
        guard didSynchronize else {
            showFailure()
            return
        }

        do {
            let process = try Process.run(URL(fileURLWithPath: "/usr/bin/killall"), arguments: ["Finder"])
            // ponytail: killall is short-lived, so wait here for its exit status.
            process.waitUntilExit()
            if process.terminationStatus != 0 { showFailure() }
        } catch {
            showFailure()
        }
    }

    private func showFailure() {
        NSApp.activate()
        let alert = NSAlert()
        alert.icon = AppInfo.icon(badge: ("exclamationmark", .systemOrange))
        alert.messageText = String(localized: "Couldn't show or hide hidden files")
        alert.informativeText = String(localized: "Please try again.")
        alert.runModal()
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
