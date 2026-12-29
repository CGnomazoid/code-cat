import AppKit

/// A small cat in the menu bar, so it's always clear Code Cat is running. Opens the same menu as right-clicking her.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let fill: (NSMenu) -> Void

    init(fill: @escaping (NSMenu) -> Void) { self.fill = fill }

    /// The logo, Aster leaping after the cursor, in one color so macOS can tint it. Drawn by tools/brand/make-menubar.py.
    private static let icon: NSImage? = {
        guard let i = Bundle.main.url(forResource: "menubar", withExtension: "png").flatMap({ NSImage(contentsOf: $0) }) else {
            return NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "Code Cat")
        }
        i.size = NSSize(width: 21, height: 18)
        i.isTemplate = true
        i.accessibilityDescription = "Code Cat"
        return i
    }()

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
            i.button?.image = Self.icon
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
