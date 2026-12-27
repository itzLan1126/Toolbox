import AppKit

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
            let action = { [weak self, weak item] in
                guard let self, let item, item.isEnabled else { return }
                cancelTracking()
                selectOption(item)
            }
            item.view = MenuRowView(OptionMenuRow(
                title: option.title, isSelected: item.state == .on, isEnabled: item.isEnabled, action: action
            ), action: action)
            return item
        }
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        MenuRowView.highlight(item, in: menu)
    }

    @objc private func selectOption(_ sender: NSMenuItem) {
        if let select = sender.representedObject as? @MainActor () -> Void {
            DispatchQueue.main.async { select() }
        }
    }
}
