import AppKit

/// A small cat in the menu bar, so it's always clear Code Cat is running. Opens the same menu as right-clicking her.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let fill: (NSMenu) -> Void

    init(fill: @escaping (NSMenu) -> Void) { self.fill = fill }

    var isShown: Bool { item != nil }
    /// Where the cat icon is on screen, for her to hop into.
    var iconCenter: CGPoint? {
        guard let w = item?.button?.window, w.frame.width > 0 else { return nil }
        return CGPoint(x: w.frame.midX, y: w.frame.midY)
    }

    func show(_ want: Bool) {
        guard want != isShown else { return }
        if want {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            i.button?.image = NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "Code Cat")
            i.button?.toolTip = "Code Cat is running"
            let m = NSMenu()
            m.delegate = self
            i.menu = m
            item = i
        } else if let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    /// Rebuilt each time it opens, so it's always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fill(menu)
    }
}
