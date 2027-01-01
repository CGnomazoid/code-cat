import AppKit

/// The parts of `--check`, so a small change only runs what it touches: `--check DIR --only bar,toys`. See check.sh.
enum CheckPart: String, CaseIterable {
    case bar      // her buttons, the text box, switching assistants
    case pet      // idling, petting, sleeping, looking around
    case toys
    case alerts   // agent sessions that need you, notification banners
    case calls    // the phone, music, the beat
    case chats    // talking to her
    case sending  // what happens after a message is sent
    case menu     // menu bar icon, hiding
    case space    // moving out of the way, full screen
    case pets     // pet files in the folder next to DIR
    case updates

    /// What to run: everything, unless `--only` names some. A name it doesn't know stops the check, so a typo can't pass.
    static func chosen(_ args: [String]) -> Set<CheckPart> {
        guard let i = args.firstIndex(of: "--only") else { return Set(allCases) }
        let names = i + 1 < args.count ? args[i + 1].split(separator: ",").map(String.init) : []
        let parts = names.compactMap(CheckPart.init)
        guard !parts.isEmpty, parts.count == names.count else {
            print("FAIL --only takes some of:", allCases.map(\.rawValue).joined(separator: ","))
            exit(2)
        }
        return Set(parts)
    }
}

/// Keeps a check out of your way: its windows open behind the desktop picture, and it never takes the keyboard or comes to the front.
/// To the code being checked they're still open and where they should be. `--in-front` turns this off, to watch.
@MainActor
enum Backstage {
    private(set) static var isOn = false
    nonisolated private static let level = Int(CGWindowLevelForKey(.desktopWindow)) - 1

    static func enter(_ args: [String]) {
        guard args.contains(where: { $0.hasPrefix("--check") }), !args.contains("--in-front"), !isOn else { return }
        isOn = true
        typealias Level = @convention(c) (NSWindow, Selector, Int) -> Void
        typealias Order = @convention(c) (NSWindow, Selector, Int, Int) -> Void
        let setLevel = #selector(setter: NSWindow.level), order = #selector(NSWindow.order(_:relativeTo:))
        let front = #selector(NSWindow.orderFrontRegardless)
        guard let levels = method(NSWindow.self, setLevel), let orders = method(NSWindow.self, order), let fronts = method(NSWindow.self, front) else { return }
        let lower = unsafeBitCast(method_getImplementation(levels), to: Level.self)
        let place = unsafeBitCast(method_getImplementation(orders), to: Order.self)
        let show = unsafeBitCast(method_getImplementation(fronts), to: (@convention(c) (NSWindow, Selector) -> Void).self)
        let low = level
        let down: @convention(block) (NSWindow, Int) -> Void = { w, _ in lower(w, setLevel, low) }
        let placed: @convention(block) (NSWindow, Int, Int) -> Void = { w, how, other in lower(w, setLevel, low); place(w, order, how, other) }
        let shown: @convention(block) (NSWindow) -> Void = { w in lower(w, setLevel, low); show(w, front) }
        let nothing: @convention(block) (AnyObject) -> Void = { _ in }
        let notForced: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        method_setImplementation(levels, imp_implementationWithBlock(down))
        method_setImplementation(orders, imp_implementationWithBlock(placed))
        method_setImplementation(fronts, imp_implementationWithBlock(shown))
        // Opening with the keyboard becomes just opening.
        if let m = method(NSWindow.self, #selector(NSWindow.makeKeyAndOrderFront(_:))) {
            let open: @convention(block) (NSWindow, AnyObject?) -> Void = { w, _ in w.orderFrontRegardless() }
            method_setImplementation(m, imp_implementationWithBlock(open))
        }
        if let m = method(NSWindow.self, #selector(NSWindow.makeKey)) { method_setImplementation(m, imp_implementationWithBlock(nothing)) }
        if let m = method(NSApplication.self, Selector(("activate"))) { method_setImplementation(m, imp_implementationWithBlock(nothing)) }
        if let m = method(NSApplication.self, Selector(("activateIgnoringOtherApps:"))) { method_setImplementation(m, imp_implementationWithBlock(notForced)) }
    }

    private static func method(_ c: AnyClass, _ s: Selector) -> Method? { class_getInstanceMethod(c, s) }
}
