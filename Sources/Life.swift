import AppKit
import AVFoundation
import Carbon.HIToolbox

/// Running, noticing things, and reacting to Claude Code.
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

    /// The global shortcut: she runs to the cursor and opens her text box. Again to close it.
    func summon() {
        if bar.mode == .compose { return setBar(.handle) }
        guard !dragging else { return }
        setHidden(false)
        leaveGuide()
        stopRunning()
        roaming.moved = now // called over: she stays a while
        let m = NSEvent.mouseLocation
        let to = fit(CGPoint(x: m.x, y: m.y + 24), in: screenArea(at: m))
        let far = hypot(to.x - feet.x, to.y - feet.y)
        sit()
        if isCalm { move(feet: to); savePosition(); return compose() } // no running
        run = Run(to: { to }, speed: max(900, far / 0.4), until: now + 1) { [weak self] _ in
            guard let self else { return }
            self.move(feet: to)
            self.savePosition()
            self.compose()
        }
    }

    func updateShortcut() {
        shortcut = nil
        guard store.bool(forKey: "summon") else { return }
        shortcut = Shortcut { [weak self] in self?.summon() }
        if shortcut == nil { NSLog("Code Cat: another app already uses control-option-A") }
    }

    // MARK: Claude Code and notifications

    /// code-cat://done?id=SESSION&from=claude-desktop, sent by the Claude Code plugin.
    /// She shows one thing at a time, most urgent first: needs you, failed, done, working.
    func hear(_ url: URL) {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let id = String((q.first { $0.name == "id" }?.value ?? "").prefix(64))
        let inApp = q.first { $0.name == "from" }?.value?.contains("desktop") ?? false
        let tab = q.first { $0.name == "tab" }?.value.flatMap { v in
            v.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil ? v : nil
        }
        guard ["done", "needs", "failed", "prompt"].contains(url.host()) else { return }
        waiting[id] = nil
        working[id] = nil
        var reaction: (Anim, Int)?
        switch url.host() {
        case "needs": if waiting.count < 50 { waiting[id] = (now, inApp, tab) }; reaction = (.waiting, 4)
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

    /// Clicking her opens the session that has waited longest. Terminal ones have no link, so those just clear.
    func openWaitingSession() -> Bool {
        guard !waiting.isEmpty else { return false }
        let link = nextWaitingLink()
        bar.alert = !waiting.isEmpty
        return link.map(NSWorkspace.shared.open) ?? false
    }

    func nextWaitingLink() -> URL? {
        guard let next = waiting.filter({ $0.value.inApp }).min(by: { $0.value.since < $1.value.since }) else {
            waiting = [:]
            return nil
        }
        waiting[next.key] = nil
        return URL(string: "claude://code/needs-input" + (next.value.tab.map { "?session=\($0)" } ?? ""))
    }

    /// Every couple of seconds: is the app she goes with open, and has the Mac asked for less motion?
    func checkClaude(_ t: Double) {
        guard t > nextClaudeCheck else { return }
        nextClaudeCheck = t + 2
        isCalm = calm()
        if testClock == nil { Advanced.tidy(store, busy: AccessGuide.isOpen) }
        setHidden(store.bool(forKey: "follow") && brain.companionIsClosed && !welcome.isOpen && testClock == nil && bar.mode != .compose && !bubble.isOpen)
    }

    func setHidden(_ h: Bool) {
        guard h != hidden else { return }
        hidden = h
        if h { stopRunning(); purr.set(false); panel.orderOut(nil) } else { panel.orderFrontRegardless(); play(.wave) }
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
        if want { player?.play() }
        player?.setVolume(want ? 0.45 : 0, fadeDuration: want ? 0.6 : 0.9)
        if !want { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in if self?.on == false { self?.player?.pause() } } }
    }
}

/// Control-Option-A from any app. Needs no permission.
@MainActor
final class Shortcut {
    private static var action: () -> Void = {}
    private static var installed = false
    nonisolated(unsafe) private var ref: EventHotKeyRef?

    init?(_ action: @escaping () -> Void) {
        Self.action = action
        if !Self.installed {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { Shortcut.action() }
                return noErr
            }, 1, &kind, nil, nil)
            Self.installed = true
        }
        let id = EventHotKeyID(signature: OSType(0x43434154), id: 1)
        guard RegisterEventHotKey(UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
    }
    deinit { if let ref { UnregisterEventHotKey(ref) } }
}
