import SwiftUI

/// Hosts a SwiftUI row in an `NSMenuItem` and handles clicks and Return/Space, which menus leave to custom views.
final class MenuRowView: NSView {
    private let highlight = MenuHighlight()
    private let action: (() -> Void)?

    var isHighlighted: Bool {
        get { highlight.isOn }
        set {
            highlight.isOn = newValue
            if newValue { window?.makeFirstResponder(self) }
        }
    }

    static func highlight(_ item: NSMenuItem?, in menu: NSMenu) {
        for case let row as MenuRowView in menu.items.map(\.view) {
            row.isHighlighted = row.enclosingMenuItem === item
        }
    }

    /// Makes a menu item that shows `row`. Without an action, the row leaves clicks and Return/Space to the menu.
    static func item(_ title: String, row: some View, action: (() -> Void)?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        // The row has its own accessibility label.
        item.setAccessibilityTitle("")
        item.view = MenuRowView(row, action: action)
        return item
    }

    private init(_ row: some View, action: (() -> Void)?) {
        self.action = action
        super.init(frame: .zero)
        let host = NSHostingView(rootView: row.modifier(MenuRowStyle(highlight: highlight)))
        frame.size = host.fittingSize
        autoresizingMask = .width
        host.frame = bounds
        host.autoresizingMask = .width
        addSubview(host)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    /// Only while highlighted; otherwise the menu opens with its first row already selected.
    override var acceptsFirstResponder: Bool { isHighlighted }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action?() }
    }

    override func keyDown(with event: NSEvent) {
        if let action, ["\r", "\u{3}", " "].contains(event.characters) { action() } else { super.keyDown(with: event) }
    }
}

@MainActor @Observable
private final class MenuHighlight {
    var isOn = false
}

private struct MenuFill<S: Shape>: View {
    let shape: S
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        shape
            .fill(Color(nsColor: .secondarySystemFill))
            .blendMode(colorScheme == .dark ? .plusLighter : .plusDarker)
    }
}

/// A neutral highlight, as in Control Center, keeps the icon's accent color readable; the standard one is the same color.
private struct MenuRowStyle: ViewModifier {
    let highlight: MenuHighlight

    func body(content: Content) -> some View {
        content
            .font(Font(NSFont.menuFont(ofSize: 0)))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            // The height of a standard menu item; icons make their rows taller.
            .frame(minHeight: 24)
            .background {
                if highlight.isOn {
                    MenuFill(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .padding(.horizontal, 5)
                }
            }
    }

    /// Matches the standard menu highlight.
    private var cornerRadius: CGFloat {
        if #available(macOS 26, *) { 7 } else { 4 }
    }
}

struct FeatureMenuRow: View {
    let feature: any ToggleFeature
    let action: () -> Void
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        HStack(spacing: 8) {
            FeatureMenuIcon(feature: feature)
                // Clicks land on the whole row; only VoiceOver presses the switch itself.
                .accessibilityRepresentation {
                    Toggle(feature.title, isOn: Binding(get: { feature.isOn }, set: { _ in action() }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            FeatureMenuLabel(feature: feature)
            // With the graphite accent, on and off are both gray.
            if feature.isOn && (differentiateWithoutColor || NSColor.currentControlTint == .graphiteControlTint) {
                Image(systemName: "checkmark").accessibilityHidden(true)
            }
        }
    }
}

struct SelectionMenuRow: View {
    let feature: any SelectionFeature

    var body: some View {
        HStack(spacing: 8) {
            FeatureMenuIcon(feature: feature)
            FeatureMenuLabel(feature: feature)
            Group {
                Text(feature.current.title)
                // Matches the size and weight of the arrow AppKit draws for standard submenu items.
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.secondary)
        }
        // The menu item's title describes the row.
        .accessibilityHidden(true)
    }
}

struct FeatureMenuIcon: View {
    let feature: any Feature
    @Environment(\.self) private var environment

    var body: some View {
        let isOn = feature.isOn
        Image(systemName: feature.systemImage)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isOn ? Self.symbolColor(on: Color.accentColor.resolve(in: environment)) : .primary)
            .frame(width: 26, height: 26)
            .background {
                if isOn { Circle().fill(Color.accentColor) } else { MenuFill(shape: Circle()) }
            }
            // Makes the row 32 pt tall, as in the system Wi-Fi menu.
            .padding(.vertical, 3)
    }

    /// White, unless its contrast is below the 3:1 that WCAG asks of icons, as on a yellow accent.
    static func symbolColor(on fill: Color.Resolved) -> Color {
        let luminance = 0.2126 * fill.linearRed + 0.7152 * fill.linearGreen + 0.0722 * fill.linearBlue
        return 1.05 / (luminance + 0.05) >= 3 ? .white : .black
    }
}

private struct FeatureMenuLabel: View {
    let feature: any Feature

    var body: some View {
        Text(feature.title)
            .accessibilityHidden(true)
        Spacer(minLength: 16)
        if let shortcut = ShortcutManager.shared.label(for: feature.id) {
            Text(shortcut).foregroundStyle(.secondary)
        }
    }
}

struct OptionMenuRow: View {
    let title: String
    let isSelected: Bool
    /// `nil` disables the option.
    let action: (() -> Void)?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 11)
                .opacity(isSelected ? 1 : 0)
            Text(title)
            Spacer(minLength: 0)
        }
        .foregroundStyle(action == nil ? .tertiary : .primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action?() }
        .disabled(action == nil)
    }
}

struct CommandMenuRow: View {
    let title: String
    let shortcut: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 16)
            Text(shortcut).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}
