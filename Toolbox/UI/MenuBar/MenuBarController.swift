import SwiftUI

/// The status item and its menu: one row per visible feature, then Settings and Quit.
@MainActor
final class MenuBarController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let settings = SettingsStore()
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private let keyWindowHolder = KeyWindowHolder()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(named: "MenuBarIcon")
        statusItem.button?.setAccessibilityLabel("Toolbox")
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        self.statusItem = statusItem
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateMenu(with: settings.menuFeatures)
    }

    @discardableResult
    func updateMenu(with features: [any Feature]) -> NSMenu {
        menu.items = features.map(featureItem)
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        addCommand(String(localized: "Settings…"), key: ",", target: self, action: #selector(openSettings))
        addCommand(String(localized: "Quit Toolbox"), key: "q", target: NSApp, action: #selector(NSApplication.terminate))
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        keyWindowHolder.makeKeyAndOrderFront(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        keyWindowHolder.orderOut(nil)
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for case let row as MenuRowView in menu.items.map(\.view) {
            row.isHighlighted = row.enclosingMenuItem === item
        }
    }

    // MARK: Items

    private func featureItem(_ feature: any Feature) -> NSMenuItem {
        let item = NSMenuItem(title: feature.title, action: nil, keyEquivalent: "")
        let action = { [menu] in
            let on = !feature.isOn
            if feature.closesMenu && on {
                menu.cancelTracking()
                DispatchQueue.main.async { feature.setOn(on) }
            } else {
                feature.setOn(on)
            }
        }
        item.view = MenuRowView(FeatureMenuRow(feature: feature, action: action), action: action)
        return item
    }

    /// An item with a custom view swallows its key equivalent without sending the action, so a hidden standard item handles it.
    private func addCommand(_ title: String, key: String, target: AnyObject, action selector: Selector) {
        let action = { [menu] in
            menu.cancelTracking()
            DispatchQueue.main.async { _ = NSApp.sendAction(selector, to: target, from: nil) }
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = MenuRowView(CommandMenuRow(title: title, shortcut: "⌘" + key.uppercased(), action: action), action: action)
        menu.addItem(item)

        let shortcutItem = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        shortcutItem.target = target
        shortcutItem.isHidden = true
        shortcutItem.allowsKeyEquivalentWhenHidden = true
        menu.addItem(shortcutItem)
    }

    /// `openSettings` needs a SwiftUI scene, so go through the item SwiftUI adds to the app's (never shown) main menu.
    @objc private func openSettings() {
        guard let appMenu = NSApp.mainMenu?.items.first?.submenu,
              let index = appMenu.items.firstIndex(where: { $0.keyEquivalent == "," }) else { return }
        appMenu.performActionForItem(at: index)
        // Activation is only a request on macOS 14+ and is refused when ⌘, chose the item, so order the window front regardless.
        DispatchQueue.main.async {
            // ponytail: matches SwiftUI's private Settings window identifier; update if SwiftUI renames it
            guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }) else { return }
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }), window.screen != screen {
                let area = screen.visibleFrame
                window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
            }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }
}

/// Switches draw their accent color only in a key window, and a menu's window becomes key only if the app
/// already has one. A nonactivating panel provides it without taking focus from the frontmost app.
private final class KeyWindowHolder: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: .nonactivatingPanel, backing: .buffered, defer: true)
    }

    override var canBecomeKey: Bool { true }
}
