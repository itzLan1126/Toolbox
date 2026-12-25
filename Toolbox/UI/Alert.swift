import SwiftUI

/// Native alert showing the app icon with a status badge. Returns the button the user clicked.
@MainActor @discardableResult
func showAlert(badge: (symbol: String, color: NSColor), title: String, message: String, buttons: [String] = []) -> NSApplication.ModalResponse {
    NSApp.activate()
    let alert = NSAlert()
    alert.icon = badgedAppIcon(badge)
    alert.messageText = title
    alert.informativeText = message
    buttons.forEach { alert.addButton(withTitle: $0) }
    return alert.runModal()
}

/// A spinner in its own window, for work the user can't cancel. The caller closes it.
@MainActor
func makeProgressPanel(_ title: String) -> NSPanel {
    let content = NSHostingController(rootView: HStack(spacing: 10) {
        ProgressView().controlSize(.small)
        Text(title)
    }
    .padding(.horizontal, 28)
    .padding(.vertical, 20)
    .fixedSize())
    content.safeAreaRegions = []
    let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.contentViewController = content
    panel.setContentSize(content.view.fittingSize)
    panel.title = title
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.level = .modalPanel
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.center()
    panel.orderFrontRegardless()
    return panel
}

@MainActor
private func badgedAppIcon(_ badge: (symbol: String, color: NSColor)) -> NSImage {
    NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
        NSApp.applicationIconImage.draw(in: rect)
        let circle = NSRect(x: 38, y: 0, width: 26, height: 26)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: circle).fill()
        badge.color.setFill()
        NSBezierPath(ovalIn: circle.insetBy(dx: 2, dy: 2)).fill()
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold).applying(.init(paletteColors: [.white]))
        if let glyph = NSImage(systemSymbolName: badge.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            glyph.draw(in: NSRect(x: circle.midX - glyph.size.width / 2, y: circle.midY - glyph.size.height / 2, width: glyph.size.width, height: glyph.size.height))
        }
        return true
    }
}
