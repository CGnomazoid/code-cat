import AppKit

/// Settling on top of a window that hasn't moved in a while. Claude and ChatGPT are her favorites.
struct Perch {
    let window: Int
    var frame: CGRect
    var x: CGFloat               // from the window's left edge
    var since: Double
    var asleep = false
    var nextCheck = 0.0, nextLook = 0.0
}

extension Pet {
    static let favorites = [DesktopApp.claude.bundleID, DesktopApp.chatGPT.bundleID]

    var isNapping: Bool { roaming.perch?.asleep == true && dozing }

    /// How long each window has been where it is.
    func noteStillness(_ windows: [Space.Window], _ t: Double) {
        var now: [Int: (frame: CGRect, since: Double)] = [:]
        for w in windows where w.isNormal {
            if let old = roaming.still[w.id], old.frame == w.frame { now[w.id] = old } else { now[w.id] = (w.frame, t) }
        }
        roaming.still = now
    }

    /// The best window top to sit on: a favorite first, then whichever has been still the longest. The point is where her feet go.
    func napSpot(_ windows: [Space.Window], _ t: Double, mouse: CGPoint, anyAge: Bool = false) -> (window: Space.Window, feet: CGPoint)? {
        let area = screenArea, wide = catSize.width * 0.9, tall = catSize.height * 0.95
        func age(_ w: Space.Window) -> Double { roaming.still[w.id].map { t - $0.since } ?? 0 }
        func isFavorite(_ w: Space.Window) -> Bool { Self.favorites.contains(w.app) }
        let ready = windows.enumerated().filter { _, w in
            w.isNormal && w.frame.width > wide * 1.6 && w.frame.maxY - sink > area.minY + barSpace && w.frame.maxY + tall <= area.maxY && (anyAge || age(w) >= (isFavorite(w) ? 60 : 300))
        }.sorted { a, b in isFavorite(a.element) != isFavorite(b.element) ? isFavorite(a.element) : age(a.element) > age(b.element) }
        for (i, w) in ready {
            let above = windows[..<i], top = w.frame.maxY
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

    func climb(_ spot: (window: Space.Window, feet: CGPoint)) {
        let w = spot.window
        stepAside(to: spot.feet) { [weak self] in
            guard let self, abs(self.feet.y - spot.feet.y) < 1 else { return }
            self.roaming.perch = Perch(window: w.id, frame: w.frame, x: spot.feet.x - w.frame.minX, since: self.now)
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
        if !p.asleep, t - p.since > 15, !dozing, !onHer, anim == nil, scene == nil, pose == nil, bar.mode == .handle, !bubble.isOpen, !thought.isOpen, !musicOn, waiting.isEmpty {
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
