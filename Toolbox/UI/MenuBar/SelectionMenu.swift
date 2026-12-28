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
            let isSelected = option == feature.current
            let action: (() -> Void)? = feature.isApplying ? nil : { [weak self] in
                self?.cancelTracking()
                DispatchQueue.main.async { feature.select(option) }
            }
            let row = OptionMenuRow(title: option.title, isSelected: isSelected, action: action)
            let item = MenuRowView.item(option.title, row: row, action: action)
            item.state = isSelected ? .on : .off
            item.isEnabled = action != nil
            return item
        }
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        MenuRowView.highlight(item, in: menu)
    }
}
