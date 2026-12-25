import AppKit

/// A selection feature's options: its row's submenu, or a menu of its own when opened with the shortcut.
@MainActor
final class SelectionMenu: NSMenu, NSMenuDelegate {
    private let feature: any SelectionFeature
    private let showsTitle: Bool

    init(_ feature: any SelectionFeature, showsTitle: Bool = false) {
        self.feature = feature
        self.showsTitle = showsTitle
        super.init(title: feature.title)
        autoenablesItems = false
        delegate = self
        menuNeedsUpdate(self)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    /// Rebuilt on each opening, because the state can change while the main menu stays open.
    func menuNeedsUpdate(_ menu: NSMenu) {
        items = (showsTitle ? [.sectionHeader(title: feature.title)] : []) + optionItems(for: feature)
    }

    private func optionItems(for feature: some SelectionFeature) -> [NSMenuItem] {
        feature.options.map { option in
            let item = NSMenuItem(title: option.title, action: #selector(selectOption(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = { feature.select(option) } as @MainActor () -> Void
            item.state = option == feature.current ? .on : .off
            item.isEnabled = !feature.isApplying
            return item
        }
    }

    @objc private func selectOption(_ sender: NSMenuItem) {
        if let select = sender.representedObject as? @MainActor () -> Void {
            DispatchQueue.main.async { select() }
        }
    }
}
