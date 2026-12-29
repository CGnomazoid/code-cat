import AppKit

/// Settling on top of a window: the app you picked in Where Should I Sit?, the app you're using, or one that hasn't moved in a while.
struct Perch {
    let window: Int
    var frame: CGRect
    var x: CGFloat               // from the window's left edge
    var since: Double
    var asleep = false
    var nextCheck = 0.0, nextLook = 0.0
    var app = ""
    var pinned = false           // you put her here: she stays until you move her or the window goes
}

/// While you carry her: rest over a window for a moment and its top lights up. Let go and she sits there.
struct DropTarget {
    var window: Space.Window
    var since: Double
    var armed = false
}

/// The line along the top of the window she'll sit on. It ignores the mouse and never takes focus.
@MainActor
final class DropGlow {
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .floating; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.ignoresMouseEvents = true; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor
        v.layer?.cornerRadius = 2.5
        p.contentView = v
        return p
    }()
    private(set) var isShown = false

    func show(over f: CGRect) {
        panel.setFrame(CGRect(x: f.minX + 6, y: f.maxY - 2.5, width: max(f.width - 12, 10), height: 5), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        isShown = true
    }
    func hide() {
        guard isShown else { return }
        panel.orderOut(nil)
        isShown = false
    }
}

/// Which app is in front, and since when. Only bundle IDs, from NSWorkspace: no permission needed.
struct Focus {
    var app = "", since = 0.0
}

extension Pet {
    /// How long you stay in an app before she goes and sits on it.
    static let focusTime = 90.0
    /// A window that's being dragged or resized isn't a seat yet.
    static let settle = 3.0

    var stayPut: Bool { store.bool(forKey: "stayPut") }
    var perches: Bool { store.bool(forKey: "perch") }
    /// The app picked in Where Should I Sit?, or "". She heads for it before any other, whenever it has a window she fits on.
    var pinnedApp: String { store.string(forKey: "pinnedApp") ?? "" }

    func noteFocus(_ t: Double) {
        let app = frontApp()
        guard !app.isEmpty, app != Bundle.main.bundleIdentifier else { return } // her own Settings don't count
        if app != roaming.focus.app { roaming.focus.app = app; roaming.focus.since = t }
    }

    /// The app you've stayed in for a while, if any.
    func perchTarget(_ t: Double) -> String? {
        let f = roaming.focus
        return !f.app.isEmpty && t - f.since >= Self.focusTime ? f.app : nil
    }

    /// Up onto the app you picked, or else the app you're using, or over to it from another window.
    func perchOnFocus(_ windows: [Space.Window], _ t: Double, mouse: CGPoint) -> Bool {
        guard waiting.isEmpty, !musicOn, t - roaming.placed > 120, // you put her somewhere: leave it a while
              reasonToStay(t, mouse: mouse) == nil else { return false }
        let pin = pinnedApp
        if !pin.isEmpty {
            if roaming.perch?.app == pin { return false }
            if let spot = napSpot(windows, t, mouse: mouse, app: pin) { hop(spot); return true }
        }
        guard let app = perchTarget(t), roaming.perch?.app != app, let spot = napSpot(windows, t, mouse: mouse, app: app) else { return false }
        hop(spot)
        return true
    }

    private func hop(_ spot: (window: Space.Window, feet: CGPoint), pinned: Bool = false) {
        if roaming.perch != nil { getDown() }
        climb(spot, pinned: pinned)
    }

    /// The right-click menu's Where Should I Sit?: Stay Put, then the apps that have a window open.
    func sitMenu() -> NSMenu {
        let m = NSMenu()
        let stay = m.addItem(withTitle: "Stay Put", action: #selector(toggleStayPut), keyEquivalent: "")
        stay.target = self; stay.state = stayPut ? .on : .off
        let withWindows = Set(windowsNow().filter(\.isNormal).map(\.app)), pin = pinnedApp
        var apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier.map { withWindows.contains($0) && $0 != Bundle.main.bundleIdentifier } == true
        }.compactMap { a in a.bundleIdentifier.map { (id: $0, name: a.localizedName ?? $0, icon: a.icon) } }
        if !pin.isEmpty, !apps.contains(where: { $0.id == pin }) { apps.append((pin, FullScreen.name(pin), FullScreen.icon(pin))) } // so you can unpick it
        apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if !apps.isEmpty { m.addItem(.separator()) }
        for a in apps {
            let i = m.addItem(withTitle: a.name, action: #selector(sitOnApp(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = a.id; i.state = a.id == pin ? .on : .off
            if let icon = a.icon?.copy() as? NSImage { icon.size = NSSize(width: 16, height: 16); i.image = icon }
        }
        return m
    }

    /// Picks an app: she goes there now and keeps going back. Picking the checked one again lets her roam.
    @objc func sitOnApp(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        if id == pinnedApp { store.removeObject(forKey: "pinnedApp"); roaming.nextGlance = 0; return }
        store.set(id, forKey: "pinnedApp")
        store.set(false, forKey: "stayPut")
        roaming.placed = -1e9; roaming.nextGlance = 0
        if roaming.perch?.app == id { return }
        let name = item.title
        guard let spot = napSpot(windowsNow(), now, mouse: NSEvent.mouseLocation, anyAge: true, app: id) else {
            return say("There's no room on top of \(name) right now. I'll go when there is.")
        }
        closeBubble(); thought.close(); stopRunning()
        hop(spot, pinned: !perches) // with Hang out on your apps off, she still goes because you asked
    }

    static let dropDwell = 0.6

    /// Where her feet go on top of this window, as close to `x` as fits. Nil if there's no room above it.
    func perchSeat(on w: Space.Window, x: CGFloat) -> CGPoint? {
        let f = w.frame, area = screenArea(at: CGPoint(x: f.midX, y: f.maxY)), half = catSize.width * 0.45
        guard w.isNormal, f.width > catSize.width, f.maxY + catSize.height * 0.95 <= area.maxY, f.maxY - sink > area.minY + barSpace else { return nil }
        let lo = max(f.minX + half, area.minX + catSize.width / 2), hi = min(f.maxX - half, area.maxX - catSize.width / 2)
        guard lo <= hi else { return nil }
        return CGPoint(x: min(max(x, lo), hi).rounded(), y: (f.maxY - sink).rounded())
    }

    /// Ten times a second while she's carried: which window is under the cursor, and has it been there a moment?
    /// Not the desktop, the Dock or the menu bar. Works with Hang out on your apps off, since you're asking.
    func updateDropTarget(_ t: Double, mouse: CGPoint) {
        guard carried else { if dropTarget != nil { dropTarget = nil; dropGlow.hide() }; return }
        guard t >= nextDropCheck else { return }
        nextDropCheck = t + 0.1
        let top = screenArea(at: mouse).contains(mouse) ? windowsNow().first(where: { $0.frame.contains(mouse) }) : nil
        guard let w = top, perchSeat(on: w, x: feet.x) != nil else { dropTarget = nil; dropGlow.hide(); return }
        guard var d = dropTarget, d.window.id == w.id else { dropTarget = DropTarget(window: w, since: t); dropGlow.hide(); return }
        d.window = w
        if !d.armed, t - d.since >= Self.dropDwell {
            d.armed = true
            dropGlow.show(over: w.frame)
            if testClock == nil { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } // a tap on a Force Touch trackpad
        } else if d.armed, w.frame != dropTarget?.window.frame {
            dropGlow.show(over: w.frame)
        }
        dropTarget = d
    }

    /// Let go over a lit-up window: she sits on it and stays, even if another app comes to the front.
    func perchWhereDropped() -> Bool {
        defer { dropTarget = nil; dropGlow.hide() }
        guard let d = dropTarget, d.armed, let f = windowFrame(d.window.id) else { return false }
        var w = d.window
        w.frame = f
        guard let seat = perchSeat(on: w, x: feet.x) else { return false }
        move(feet: seat); layoutBar(animated: false); savePosition()
        roaming.placed = now
        roaming.perch = Perch(window: w.id, frame: f, x: seat.x - f.minX, since: now, app: w.app, pinned: true)
        play(.jump)
        return true
    }

    /// When Settings opens she hops up on top of it, and goes back where she was when it closes. It's her own window, so no permission.
    /// Not with Stay Put on, or while she's on the welcome guide.
    func perchOnSettings() {
        guard !stayPut, !hidden, home == nil, !carried, !dragging, let id = settings.windowNumber, var f = settings.frame, roaming.perch?.window != id else { return }
        let area = screenArea(at: CGPoint(x: f.midX, y: f.maxY)), room = catSize.height * 0.95 + 8
        if f.maxY + room > area.maxY { // no space above it: nudge it down, a little shorter if it has to be
            let top = area.maxY - room
            guard top - area.minY >= SettingsView.shortest else { return }
            f = CGRect(x: f.minX, y: max(area.minY, top - f.height), width: f.width, height: min(f.height, top - area.minY))
            settings.setFrame(f)
        }
        let w = Space.Window(frame: f, front: true, id: id, app: Bundle.main.bundleIdentifier ?? "")
        guard let seat = perchSeat(on: w, x: f.maxX - catSize.width) else { return }
        if settingsPerch == nil { settingsPerch = (id, feet) }
        closeBubble(); thought.close(); stopRunning()
        if roaming.perch != nil { getDown() }
        climb((w, seat), pinned: true)
    }

    /// Settings closed: back to where she was, unless you've moved her since. Then her usual spots take over again.
    func leftSettings() {
        let wasBegging = begging
        begging = false
        guard let s = settingsPerch else { return }
        settingsPerch = nil
        guard wasBegging || roaming.perch?.window == s.window || (run != nil && roaming.perch == nil) else { return }
        if wasBegging { closeBubble() }
        getDown()
        stepAside(to: s.back, in: screenArea(at: CGPoint(x: s.back.x, y: s.back.y + catSize.height / 2)))
    }

    @objc func toggleStayPut() {
        let on = !stayPut
        store.set(on, forKey: "stayPut")
        if on { store.removeObject(forKey: "pinnedApp"); stopRunning() } else { roaming.nextGlance = 0 }
    }

    var isNapping: Bool { roaming.perch?.asleep == true && dozing }

    /// How long each window has been where it is.
    func noteStillness(_ windows: [Space.Window], _ t: Double) {
        var now: [Int: (frame: CGRect, since: Double)] = [:]
        for w in windows where w.isNormal {
            if let old = roaming.still[w.id], old.frame == w.frame { now[w.id] = old } else { now[w.id] = (w.frame, t) }
        }
        roaming.still = now
    }

    /// The best window top to sit on: whichever has been still the longest, the front one if it's a tie. The point is where her feet go.
    /// With `app`, only that app's windows, frontmost first, on whichever display they're on.
    func napSpot(_ windows: [Space.Window], _ t: Double, mouse: CGPoint, anyAge: Bool = false, app: String? = nil) -> (window: Space.Window, feet: CGPoint)? {
        let wide = catSize.width * 0.9, tall = catSize.height * 0.95
        func age(_ w: Space.Window) -> Double { roaming.still[w.id].map { t - $0.since } ?? 0 }
        func areaFor(_ w: Space.Window) -> NSRect { app == nil ? screenArea : screenArea(at: CGPoint(x: w.frame.midX, y: w.frame.maxY)) }
        let ready = windows.enumerated().filter { _, w in
            let area = areaFor(w)
            guard w.isNormal, app == nil || w.app == app, w.frame.width > wide * 1.6, w.frame.maxY - sink > area.minY + barSpace, w.frame.maxY + tall <= area.maxY else { return false }
            return anyAge || age(w) >= (app != nil ? Self.settle : 60)
        }.sorted { a, b in app != nil || age(a.element) == age(b.element) ? a.offset < b.offset : age(a.element) > age(b.element) }
        for (i, w) in ready {
            let area = areaFor(w), above = windows[..<i], top = w.frame.maxY
            // From the right, clear of the close button on the left.
            for x in stride(from: min(w.frame.maxX - wide * 0.6, area.maxX - catSize.width / 2), through: max(w.frame.minX + wide * 0.5 + 80, area.minX + catSize.width / 2), by: -24) {
                let body = CGRect(x: x - wide / 2, y: top, width: wide, height: tall), edge = CGRect(x: x - wide / 2, y: top - 14, width: wide, height: 14)
                if !above.contains(where: { $0.frame.intersects(body) || $0.frame.intersects(edge) }), !body.insetBy(dx: -30, dy: -30).contains(mouse) { return (w, CGPoint(x: x, y: (top - sink).rounded())) }
            }
        }
        return nil
    }

    /// Now and then, when nothing else is going on.
    func napIfReady(_ windows: [Space.Window], _ t: Double, mouse: CGPoint) -> Bool {
        guard t - roaming.placed > 240, t - roaming.moved > 60, waiting.isEmpty, !musicOn, let spot = napSpot(windows, t, mouse: mouse) else { return false }
        climb(spot)
        return true
    }

    func climb(_ spot: (window: Space.Window, feet: CGPoint), pinned: Bool = false) {
        let w = spot.window
        stepAside(to: spot.feet, in: screenArea(at: CGPoint(x: spot.feet.x, y: spot.feet.y + catSize.height / 2))) { [weak self] in
            guard let self, abs(self.feet.y - spot.feet.y) < 1 else { return }
            self.roaming.perch = Perch(window: w.id, frame: w.frame, x: spot.feet.x - w.frame.minX, since: self.now, app: w.app, pinned: pinned)
        }
    }

    /// From the Developer page: any window will do, however long it's been there.
    func napNow() {
        closeBubble(); thought.close()
        if let why = reasonToStay(now, mouse: NSEvent.mouseLocation, asked: true) { return say("Not now: \(why).") }
        guard let spot = napSpot(windowsNow(), now, mouse: NSEvent.mouseLocation, anyAge: true) else { return say("There's no window top with room for me on this screen.") }
        climb(spot)
    }

    /// She rides along if the window moves, and gets up if it goes away or something covers it.
    func updatePerch(_ t: Double, mouse: CGPoint) {
        guard var p = roaming.perch else { return }
        let seat = CGPoint(x: p.frame.minX + p.x, y: (p.frame.maxY - sink).rounded())
        guard !carried, home == nil, playing == nil, run == nil, hypot(feet.x - seat.x, feet.y - seat.y) < 2 else { return getDown() }
        if t >= p.nextCheck {
            p.nextCheck = t + 0.2
            guard let f = windowFrame(p.window) else { return getDown(look: true) }
            if f != p.frame {
                p.nextCheck = 0 // it's moving: keep up with it
                p.x = min(max(p.x, catSize.width * 0.45), max(f.width - catSize.width * 0.45, catSize.width * 0.45))
                let to = CGPoint(x: f.minX + p.x, y: (f.maxY - sink).rounded())
                guard fit(to, in: screenArea(at: CGPoint(x: to.x, y: to.y + catSize.height / 2))) == to else { return getDown(look: true) }
                p.frame = f
                move(feet: to)
            }
        }
        if t >= p.nextLook { // is something in front of her window now?
            p.nextLook = t + 1.5
            let all = windowsNow(), body = CGRect(x: feet.x - catSize.width * 0.45, y: feet.y + sink - 14, width: catSize.width * 0.9, height: catSize.height * 0.95)
            if let i = all.firstIndex(where: { $0.id == p.window }), all[..<i].contains(where: { let o = $0.frame.intersection(body); return !o.isNull && o.width * o.height > body.width * body.height * 0.15 }) {
                return getDown(look: true)
            }
        }
        let onHer = covered(at: feet).contains(mouse)
        if dozing { p.asleep = true } // she dozed off because you left
        if p.asleep, !dozing { p.asleep = false; p.since = t + 40 } // something woke her
        if p.asleep, !waiting.isEmpty { // Claude needs an answer
            p.asleep = false; p.since = t + 40
            roaming.perch = p
            return wake()
        }
        if !p.asleep, t - p.since > 15, !dozing, !onHer, anim == nil, scene == nil, pose == nil, bar.mode == .handle, !bubble.isOpen, !thought.isOpen, !musicOn, !browsing.isUp, waiting.isEmpty {
            p.asleep = true
            fallAsleep()
        }
        roaming.perch = p
    }

    func getDown(look: Bool = false) {
        let slept = isNapping
        roaming.perch = nil
        if slept, !carried, run == nil { wake() }
        if look { roaming.moved = -1e9; roaming.placed = -1e9; roaming.nextGlance = 0; roaming.nextLook = 0 }
    }
}

extension Space {
    /// Where one window is now, or nil if it's closed, minimized or on another desktop.
    @MainActor static func frame(of id: Int) -> CGRect? {
        guard let w = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]])?.first,
              w[kCGWindowIsOnscreen as String] as? Bool == true, let box = w[kCGWindowBounds as String],
              var r = CGRect(dictionaryRepresentation: box as! CFDictionary) else { return nil }
        r.origin.y = (NSScreen.screens.first?.frame.height ?? 0) - r.maxY
        return r
    }
}
