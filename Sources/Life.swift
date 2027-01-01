import AppKit
import AVFoundation
import Carbon.HIToolbox

/// A session that needs an answer: when it asked, whether it's in the Claude app (and which tab), and the app it runs in.
typealias WaitingSession = (since: Double, inApp: Bool, tab: String?, app: String?)

/// Running, noticing things, and reacting to coding agents.
extension Pet {
    struct Run {
        var to: () -> CGPoint
        var speed: CGFloat           // points per second
        var until: Double
        var then: (_ arrived: Bool) -> Void
    }

    // MARK: Running

    func stopRunning() {
        guard run != nil else { return }
        run = nil
        sit()
    }

    func updateRunning(_ t: Double) {
        let dt = min(max(t - lastTick, 0), 0.1)
        lastTick = t
        guard let r = run else { return }
        if bar.mode == .compose { return stopRunning() }
        let to = r.to(), dx = to.x - feet.x, dy = to.y - feet.y, left = hypot(dx, dy), step = r.speed * dt
        if left <= max(step, 1) || t > r.until {
            if left <= max(step, 1) { move(feet: to) }
            run = nil
            sit()
            r.then(left <= max(step, 1))
            return
        }
        move(feet: CGPoint(x: feet.x + dx / left * step, y: feet.y + dy / left * step))
        let want: Anim = abs(dx) < 3 ? (anim == .runLeft ? .runLeft : .runRight) : dx > 0 ? .runRight : .runLeft
        if anim != want { play(want, loop: true) }
    }

    // MARK: Coding agents and notifications

    /// code-cat://done?id=SESSION&from=claude-desktop&app=com.apple.Terminal, sent by the Claude Code plugin
    /// or the Codex, OpenCode, Pi and Hermes hooks in agents/.
    /// She shows one thing at a time, most urgent first: needs you, failed, done, working.
    func hear(_ url: URL) {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let id = String((q.first { $0.name == "id" }?.value ?? "").prefix(64))
        let inApp = q.first { $0.name == "from" }?.value?.contains("desktop") ?? false
        let tab = q.first { $0.name == "tab" }?.value.flatMap { v in
            v.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil ? v : nil
        }
        let app = q.first { $0.name == "app" }?.value.flatMap { v in
            v.range(of: "^[A-Za-z0-9][A-Za-z0-9.-]{0,99}$", options: .regularExpression) != nil && v != Bundle.main.bundleIdentifier ? v : nil
        }
        guard ["done", "needs", "failed", "prompt"].contains(url.host()) else { return }
        waiting[id] = nil
        working[id] = nil
        var reaction: (Anim, Int)?
        switch url.host() {
        case "needs": if waiting.count < 50 { waiting[id] = (now, inApp, tab, app) }; reaction = (.waiting, 4)
        case "failed": reaction = (.sad, 1)
        case "done": reaction = (.jump, 1)
        default: if working.count < 50 { working[id] = now }
        }
        bar.alert = !waiting.isEmpty
        guard let (a, times) = reaction, a == .waiting || waiting.isEmpty,
              !dozing || a == .waiting, !hidden, !dragging, pose == nil, run == nil, bar.mode != .compose, !(anim != nil && loops),
              lastReaction?.what != a || now - lastReaction!.at > 1.5 else { return } // several sessions at once
        lastReaction = (a, now)
        play(a, times: times)
    }

    /// Clicking her goes to the session that has waited longest. Ones with nowhere to go just clear.
    func openWaitingSession() -> Bool {
        guard !waiting.isEmpty else { return false }
        let link = nextWaitingLink()
        bar.alert = !waiting.isEmpty
        return link.map(NSWorkspace.shared.open) ?? false
    }

    func nextWaitingLink() -> URL? {
        let ready: [(key: String, since: Double, link: URL)] = waiting.compactMap { key, w in Self.place(of: w).map { (key: key, since: w.since, link: $0) } }
        guard let next = ready.min(by: { $0.since < $1.since }) else {
            waiting = [:]
            return nil
        }
        waiting[next.key] = nil
        return next.link
    }

    /// The session itself in the Claude app, or else the app it runs in (Terminal, iTerm, an editor) if that's open.
    /// Opening a running app's bundle just brings it forward, and needs no permission.
    static func place(of w: WaitingSession) -> URL? {
        if w.inApp { return URL(string: "claude://code/needs-input" + (w.tab.map { "?session=\($0)" } ?? "")) }
        return w.app.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.bundleURL }
    }

    /// Every couple of seconds: is the app she goes with open, and has the Mac asked for less motion?
    func checkClaude(_ t: Double) {
        guard t > nextClaudeCheck else { return }
        nextClaudeCheck = t + 2
        isCalm = calm()
        if testClock == nil { Advanced.tidy(store, busy: AccessGuide.isOpen) }
        followHides = store.bool(forKey: "follow") && brain.companionIsClosed && !welcome.isOpen && testClock == nil && bar.mode != .compose && !bubble.isOpen
        updateHidden()
    }

    /// Hide in Menu Bar: she hops up into the menu bar cat and waits there, even after a restart, until you pick Show from it.
    var tucked: Bool { store.bool(forKey: "tucked") }

    @objc func tuckAway() {
        guard !tucked else { return }
        closeBubble(); thought.close(); setBar(.handle); stopRunning(); leaveGuide()
        if roaming.perch != nil { getDown() }
        savePosition()
        store.set(true, forKey: "tucked")
        updateMenuBar()
        let start = panel.frame.origin
        guard testClock == nil, !isCalm, let icon = menuBar.iconCenter ?? NSScreen.main.map({ CGPoint(x: $0.frame.midX, y: $0.frame.maxY) }) else { return updateHidden() }
        tucking = true
        play(.jump)
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.45
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrameOrigin(CGPoint(x: icon.x - windowWidth / 2, y: icon.y - barSpace - catSize.height * 0.3))
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self else { return }
            self.tucking = false
            self.updateHidden()
            self.panel.setFrameOrigin(start) // so she comes back where she was
            self.panel.alphaValue = 1
        })
    }

    func untuck() {
        guard tucked else { return }
        store.set(false, forKey: "tucked")
        updateMenuBar()
    }

    @objc func showFromMenuBar() {
        untuck()
        updateHidden()
    }

    func setHidden(_ h: Bool) {
        guard h != hidden else { return }
        hidden = h
        if h { stopRunning(); purr.set(false); panel.orderOut(nil); return }
        panel.alphaValue = 0; panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.35; panel.animator().alphaValue = 1 }
        play(.wave)
    }

    func updateReactions(_ t: Double) {
        if waiting.contains(where: { t - $0.value.since > 600 }) {
            waiting = waiting.filter { t - $0.value.since <= 600 }
            bar.alert = !waiting.isEmpty
        }
        if working.contains(where: { t - $0.value > 1800 }) { working = working.filter { t - $0.value <= 1800 } }
        guard testClock == nil, t > nextBannerCheck, store.bool(forKey: "notice") else { return }
        nextBannerCheck = t + 0.25
        let window = Self.bannerWindow()
        if let window, !bannerUp { noticeBanner(in: window, t) }
        bannerUp = window != nil
    }

    /// Banners slide in at the top right. She looks over; what they say is never read.
    func noticeBanner(in w: CGRect, _ t: Double) {
        watch = (CGPoint(x: w.maxX - 180, y: w.maxY - 60), t + 3)
        guard !dozing else { return } // she sleeps through these
        if scene != nil || (anim != nil && !loops && pose == nil) { sit() }
    }

    /// Notification Center's window is only on screen while it's showing something.
    static func bannerWindow() -> CGRect? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier,
              let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let mine = all.first(where: { $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowLayer as String] as? Int ?? 0) > 0 }),
              let box = mine[kCGWindowBounds as String], var r = CGRect(dictionaryRepresentation: box as! CFDictionary) else { return nil }
        r.origin.y = (NSScreen.screens.first?.frame.height ?? 0) - r.maxY // flip to AppKit's bottom-left origin
        return r
    }
}

/// A quiet purr that fades in and out.
@MainActor
final class Purr {
    private var on = false
    private lazy var player: AVAudioPlayer? = {
        guard let u = Bundle.main.url(forResource: "purr", withExtension: "wav"), let p = try? AVAudioPlayer(contentsOf: u) else { return nil }
        p.numberOfLoops = -1
        p.volume = 0
        return p
    }()

    func set(_ want: Bool) {
        guard want != on else { return }
        on = want
        if want, !Backstage.isOn { player?.play() } // no purring out loud while a check runs
        player?.setVolume(want ? 0.45 : 0, fadeDuration: want ? 0.6 : 0.9)
        if !want { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in if self?.on == false { self?.player?.pause() } } }
    }
}
