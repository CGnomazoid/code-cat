import AppKit
import UniformTypeIdentifiers

/// Hiding while an app is full screen where she is: a video made full screen in a browser, or an app in its own Space from the green button.
/// Needs no permission: it only looks at the size and owner of windows, never their titles or what's in them.
enum FullScreen {
    static let key = "fullScreenSkip"   // bundle IDs she stays out over, comma separated
    static let defaultSkip = [DesktopApp.claude.bundleID, "com.openai.chat", DesktopApp.chatGPT.bundleID].joined(separator: ",")

    static func skipped(_ list: String) -> [String] { list.split(separator: ",").map(String.init).filter { !$0.isEmpty } }

    /// The app that fills this display right now, or nil.
    /// Either a window covers all of it, menu bar too (videos and games), or it's a full-screen Space: one window from the top
    /// (or from just under the camera on a MacBook with a notch) to the bottom, and no desktop picture showing.
    @MainActor static func app(on screen: NSScreen, ignoring mine: [Int]) -> String? {
        guard let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let top = NSScreen.screens.first?.frame.height ?? 0, s = screen.frame, notch = screen.safeAreaInsets.top
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)), screenSaver = Int(CGWindowLevelForKey(.screenSaverWindow))
        var desktopShowing = false, found: (pid: pid_t, wholeScreen: Bool)?
        for w in all {
            guard let n = w[kCGWindowNumber as String] as? Int, !mine.contains(n), let layer = w[kCGWindowLayer as String] as? Int,
                  let box = w[kCGWindowBounds as String], var r = CGRect(dictionaryRepresentation: box as! CFDictionary) else { continue }
            r.origin.y = top - r.maxY
            if layer <= desktopLevel { if r.intersects(s.insetBy(dx: s.width / 3, dy: s.height / 3)) { desktopShowing = true }; continue }
            guard found == nil, let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(), (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.5,
                  layer == 0 || (pid == front && layer > 0 && layer < screenSaver) else { continue }
            let sides = abs(r.minX - s.minX) < 2 && abs(r.width - s.width) < 2 && abs(r.minY - s.minY) < 2
            if sides, abs(r.maxY - s.maxY) < 2 { found = (pid, true) }
            else if sides, notch > 0, abs(r.maxY - (s.maxY - notch)) < 2 { found = (pid, false) }
        }
        guard let found, found.wholeScreen || !desktopShowing else { return nil }
        return NSRunningApplication(processIdentifier: found.pid)?.bundleIdentifier ?? "pid \(found.pid)"
    }

    static func name(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
    static func icon(_ id: String) -> NSImage {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
    }
    static func isInstalled(_ id: String) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil }

    /// Picking an app in a Finder window needs no permission.
    @MainActor static func pickApp() -> String? {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        p.prompt = "Add"
        p.message = "She'll stay out when this app is full screen."
        NSApp.activate()
        guard p.runModal() == .OK, let url = p.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}

extension Pet {
    /// Twice a second, when it's on: is an app full screen on her display? Not while you're typing to her or she's on the welcome guide.
    func checkFullScreen(_ t: Double) {
        guard t > nextFullScreenCheck else { return }
        nextFullScreenCheck = t + 0.5
        var covered = false
        if store.bool(forKey: "hideFullScreen"), !welcome.isOpen, bar.mode != .compose, !dragging,
           let screen = NSScreen.screens.first(where: { $0.visibleFrame == screenArea }), let app = fullScreenApp(screen) {
            covered = !FullScreen.skipped(store.string(forKey: FullScreen.key) ?? "").contains(app)
        }
        guard covered != fullScreenHides else { return }
        fullScreenHides = covered
        updateHidden()
    }

    func updateHidden() { setHidden(followHides || fullScreenHides || tucked) }
}
