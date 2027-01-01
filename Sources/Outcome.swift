import AppKit
import ApplicationServices

/// Did that do anything? A look at the app before a step and after it, so she doesn't say a click worked when nothing happened.
/// Only whether something changed is kept, never the words themselves.
@MainActor
struct Look {
    private let quick: Int?     // windows, what has the keyboard, and the thing she pressed; nil when the app was too busy to say
    private let whole: Int?     // everything in the front window; nil when it was too big or slow to compare

    init(_ a: NSRunningApplication, _ el: AXUIElement?) {
        quick = Self.quick(a, el)
        whole = Self.whole(a)
    }

    private static func quick(_ a: NSRunningApplication, _ el: AXUIElement?) -> Int? {
        var h = Hasher()
        h.combine(NSWorkspace.shared.frontmostApplication?.processIdentifier)
        h.combine(a.isTerminated)
        guard !a.isTerminated else { return h.finalize() }
        let app = AX.app(a)
        // No answers would look like everything vanished.
        guard AX.answers(app) else { return nil }
        h.combine(AX.elements(app, "AXWindows").count)
        if let w = AX.frontWindow(of: a) {
            h.combine(CFHash(w)); h.combine(AX.string(w, "AXTitle"))
            if let f = AX.frame(w) { h.combine(f.minX); h.combine(f.minY); h.combine(f.width); h.combine(f.height) }
        }
        if let f = AX.focused(in: a) { h.combine(CFHash(f)); add(f, &h) }
        if let el { add(el, &h); h.combine(AX.bool(el, "AXExpanded")); h.combine(AX.children(el).count) }
        return h.finalize()
    }

    private static func add(_ e: AXUIElement, _ h: inout Hasher) {
        h.combine(AX.role(e)); h.combine(AX.string(e, "AXTitle")); h.combine(AX.bool(e, "AXEnabled")); h.combine(AX.bool(e, "AXSelected"))
        guard !AX.isSecure(e), let v = AX.value(e, "AXValue") else { return }
        if let s = v as? String { h.combine(s) } else if let n = v as? NSNumber { h.combine(n) }
    }

    private static func whole(_ a: NSRunningApplication) -> Int? {
        guard let w = AX.frontWindow(of: a) else { return nil }
        var h = Hasher(), queue = [w], i = 0
        let deadline = ProcessInfo.processInfo.systemUptime + 0.35
        while i < queue.count, i < 700 {
            // Cut off by the clock, two looks would stop at different places and always seem different.
            if ProcessInfo.processInfo.systemUptime > deadline { return nil }
            let e = queue[i]; i += 1
            add(e, &h)
            queue += AX.children(e)
        }
        // More than fits: a change further down wouldn't show, so "nothing changed" can't be said for sure.
        return i < queue.count ? nil : h.finalize()
    }

    /// Waits for the app to answer a step and come to rest. True if something changed, false if nothing did, nil if she can't tell.
    func changed(in a: NSRunningApplication, _ el: AXUIElement? = nil) async -> Bool? {
        let start = ProcessInfo.processInfo.systemUptime
        guard let quick else { return nil }
        var sure = whole != nil
        while ProcessInfo.processInfo.systemUptime - start < 1.5 {
            try? await Task.sleep(for: .milliseconds(120))
            if Reach.stopped || Task.isCancelled { return nil }
            guard var now = Self.quick(a, el) else { sure = false; continue }
            if now == quick {
                guard let before = whole else { continue }
                guard let after = Self.whole(a) else { sure = false; continue }
                sure = true
                if after == before { continue }
            }
            // Something moved. A moment for the rest of it, so the next step sees the finished window.
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(120))
                if Reach.stopped { break }
                guard let next = Self.quick(a, el) else { continue }
                if next == now { break }
                now = next
            }
            return true
        }
        return sure ? false : nil
    }

    /// What the model hears after a step, so it doesn't claim more than she saw.
    nonisolated static func note(_ changed: Bool?) -> String {
        switch changed {
        case true?: ""
        case false?: " But nothing on screen changed. That's normal for copying or saving; for anything else, say you're not sure it worked."
        case nil: " You couldn't check what it did, so don't promise it worked."
        }
    }
}
