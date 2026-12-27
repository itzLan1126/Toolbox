import Sparkle
import SwiftUI

/// Wraps Sparkle so the rest of the app doesn't import it.
@MainActor @Observable
final class Updater {
    @ObservationIgnored private let controller: SPUStandardUpdaterController
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    private var updater: SPUUpdater { controller.updater }

    private var checksAutomatically = false
    private var downloadsAutomatically = false
    private(set) var lastCheck: Date?
    private(set) var canCheckForUpdates = false

    init() {
        // An update would replace a debug build with the release app.
        #if DEBUG
        let startsUpdater = false
        #else
        let startsUpdater = true
        #endif
        controller = SPUStandardUpdaterController(startingUpdater: startsUpdater, updaterDelegate: nil, userDriverDelegate: nil)
        observations = [
            observe(\.automaticallyChecksForUpdates) { [weak self] in
                self?.checksAutomatically = $0.automaticallyChecksForUpdates
            },
            observe(\.automaticallyDownloadsUpdates) { [weak self] in
                self?.downloadsAutomatically = $0.automaticallyDownloadsUpdates
            },
            observe(\.lastUpdateCheckDate) { [weak self] in
                self?.lastCheck = $0.lastUpdateCheckDate
            },
            observe(\.canCheckForUpdates) { [weak self] in
                self?.canCheckForUpdates = $0.canCheckForUpdates
            },
        ]
    }

    var automaticallyChecks: Bool {
        get { checksAutomatically }
        set { updater.automaticallyChecksForUpdates = newValue }
    }

    var automaticallyDownloads: Bool {
        get { downloadsAutomatically }
        set { updater.automaticallyDownloadsUpdates = newValue }
    }

    func checkForUpdates() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    private func observe<Value>(
        _ source: KeyPath<SPUUpdater, Value>,
        update: @escaping @MainActor @Sendable (SPUUpdater) -> Void
    ) -> NSKeyValueObservation {
        updater.observe(source, options: .initial) { updater, _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { update(updater) }
            } else {
                DispatchQueue.main.async { update(updater) }
            }
        }
    }
}
