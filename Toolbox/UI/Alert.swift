import AppKit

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
