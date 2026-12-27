import AppKit
import Observation
import ServiceManagement

@MainActor @Observable
final class SettingsStore {
    #if DEBUG
    static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    #else
    static let isTesting = false
    #endif
    static let appDefaults = isTesting ? UserDefaults(suiteName: "Toolbox.tests")! : UserDefaults.standard
    private let defaults: UserDefaults

    private var hiddenInMenu: Set<String> {
        didSet { defaults.set(Array(hiddenInMenu), forKey: "hiddenInMenu") }
    }

    private var menuOrder: [String] {
        didSet { defaults.set(menuOrder, forKey: "menuOrder") }
    }

    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    var launchAtLoginError: String?

    var language: String? {
        didSet {
            if let language { defaults.set([language], forKey: "AppleLanguages") } else { defaults.removeObject(forKey: "AppleLanguages") }
        }
    }
    private let launchLanguage: String?
    var languageNeedsRestart: Bool { language != launchLanguage }

    init(suiteName: String? = nil) {
        let defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? Self.appDefaults
        self.defaults = defaults
        hiddenInMenu = Set(defaults.stringArray(forKey: "hiddenInMenu") ?? [])
        menuOrder = defaults.stringArray(forKey: "menuOrder") ?? []
        // Read only the persistent domain to avoid falling through to the system's language list.
        let domainName = suiteName ?? Bundle.main.bundleIdentifier ?? ""
        let saved = (defaults.persistentDomain(forName: domainName)?["AppleLanguages"] as? [String])?.first
        language = saved
        launchLanguage = saved
        // System Settings can remove the login item behind our back; re-read when a Toolbox window comes forward.
        _ = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshLaunchAtLogin() }
        }
    }

    var orderedFeatures: [any Feature] {
        FeatureRegistry.all.sorted { (menuOrder.firstIndex(of: $0.id) ?? .max) < (menuOrder.firstIndex(of: $1.id) ?? .max) }
    }

    var menuFeatures: [any Feature] { orderedFeatures.filter { !hiddenInMenu.contains($0.id) } }
    var hiddenFeatures: [any Feature] { orderedFeatures.filter { hiddenInMenu.contains($0.id) } }

    func setShownInMenu(_ id: String, _ shown: Bool) {
        if shown { hiddenInMenu.remove(id) } else { hiddenInMenu.insert(id) }
    }

    func moveMenuFeature(_ id: String, onto target: String) {
        var visible = menuFeatures.map(\.id)
        guard id != target, let from = visible.firstIndex(of: id),
              let to = visible.firstIndex(of: target) else { return }
        visible.remove(at: from)
        visible.insert(id, at: to)
        menuOrder = visible + hiddenFeatures.map(\.id)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else if service.status != .notFound {
                // `.notFound` means it was already removed in System Settings; unregistering would throw.
                try service.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        refreshLaunchAtLogin()
    }

    private func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
