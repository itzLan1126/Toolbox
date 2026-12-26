import SwiftUI

/// Hosts a SwiftUI row in an `NSMenuItem` and handles clicks and Return/Space, which menus leave to custom views.
final class MenuRowView: NSView {
    private let highlight = MenuHighlight()
    /// `nil` for rows with a submenu, which the menu itself opens.
    private let action: (() -> Void)?

    var isHighlighted: Bool {
        get { highlight.isOn }
        set {
            highlight.isOn = newValue
            if newValue { window?.makeFirstResponder(self) }
        }
    }

    init(_ row: some View, action: (() -> Void)? = nil) {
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

    /// The whole row is one target, including the switch.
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

/// A neutral highlight, as in Control Center, keeps the switch's accent color readable; the standard one is the same color.
private struct MenuRowStyle: ViewModifier {
    let highlight: MenuHighlight

    func body(content: Content) -> some View {
        content
            .font(Font(NSFont.menuFont(ofSize: 0)))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minWidth: 230, maxWidth: .infinity)
            .frame(height: 26)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(highlight.isOn ? Color(nsColor: .secondarySystemFill) : .clear)
                    .padding(.horizontal, 5)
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

    var body: some View {
        HStack(spacing: 8) {
            FeatureMenuLabel(feature: feature, shortcut: ShortcutManager.shared.label(for: feature.id))
            // Clicks land on the whole row; only VoiceOver presses the switch itself.
            Toggle(feature.title, isOn: Binding(get: { feature.isOn }, set: { _ in action() }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }
}

struct SelectionMenuRow: View {
    let feature: any SelectionFeature

    var body: some View {
        HStack(spacing: 8) {
            FeatureMenuLabel(feature: feature, shortcut: ShortcutManager.shared.label(for: feature.id))
            Group {
                Text(feature.current.title)
                // Matches the size and weight of the arrow AppKit draws for standard submenu items.
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(feature.title)
        .accessibilityValue(feature.current.title)
    }
}

private struct FeatureMenuLabel: View {
    let feature: any Feature
    let shortcut: String?

    var body: some View {
        Image(systemName: feature.systemImage)
            .foregroundStyle(feature.tint)
            .frame(width: 18)
            .accessibilityHidden(true)
        Text(feature.title)
            .accessibilityHidden(true)
        Spacer(minLength: 16)
        if let shortcut {
            Text(shortcut).foregroundStyle(.secondary)
        }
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
