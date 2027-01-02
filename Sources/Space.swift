import AppKit
import ScreenCaptureKit

/// How crowded each part of one display is, from its windows and, if there is one, a small picture of the screen.
/// Everything is in AppKit's coordinates, with the origin at the bottom left.
struct Space {
    struct Window: Equatable { var frame: CGRect; var front = false; var id = 0; var app = ""; var isNormal = true }

    /// A few hundred pixels across. Only kept while it's being scored.
    struct Picture {
        let width: Int, height: Int
        let bytes: [UInt8]           // four per pixel, top row first
        let frame: CGRect            // the display it shows

        init?(_ i: CGImage, frame: CGRect) {
            let w = i.width, h = i.height
            guard w > 8, h > 8 else { return nil }
            var b = [UInt8](repeating: 0, count: w * h * 4)
            let drawn = b.withUnsafeMutableBytes { p -> Bool in
                guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { return nil }
            width = w; height = h; bytes = b; self.frame = frame
        }
    }

    static let cell: CGFloat = 16
    let area: CGRect
    /// Above `crowded`, she's in the way. A new spot has to be better by at least `gain`.
    let crowded: Double, gain: Double
    private let cols: Int, rows: Int
    private var sums: [Double]       // running totals, so any rectangle takes four lookups

    init(area: CGRect, windows: [Window], picture: Picture?, her: CGSize) {
        self.area = area
        cols = max(1, Int(area.width / Self.cell)); rows = max(1, Int(area.height / Self.cell))
        (crowded, gain) = picture == nil ? (0.12, 0.2) : (0.1, 0.12)
        let edges = picture.map(Self.edges)
        sums = [Double](repeating: 0, count: (cols + 1) * (rows + 1))
        for r in 0..<rows {
            var line = 0.0
            for c in 0..<cols {
                let box = CGRect(x: area.minX + CGFloat(c) * Self.cell, y: area.minY + CGFloat(r) * Self.cell, width: Self.cell, height: Self.cell)
                let top = windows.first { $0.frame.contains(CGPoint(x: box.midX, y: box.midY)) }
                if let picture, let edges {
                    // A busy wallpaper hardly matters. The desktop is best, then a plain part of a window.
                    let busy = Self.busy(box, picture, edges)
                    line += top == nil ? busy * 0.1 : 0.15 + busy * 0.85
                } else {
                    line += top.map { Self.guess(box, in: $0, her) } ?? 0
                }
                sums[(r + 1) * (cols + 1) + c + 1] = sums[r * (cols + 1) + c + 1] + line
            }
        }
    }

    /// With no picture to go by: the sides and bottom of a window matter less than its middle and its toolbar.
    private static func guess(_ box: CGRect, in w: Window, _ her: CGSize) -> Double {
        guard w.front else { return 0.4 }
        let f = w.frame, side = min(box.midX - f.minX, f.maxX - box.midX), top = f.maxY - box.midY
        if top < 90 { return 2 } // buttons and tabs: worth keeping even a paw off
        return side < her.width + 24 || box.midY - f.minY < her.height + 24 ? 0.5 : 1
    }

    /// Which pixels differ from the one beside or below them. Text, icons and photos are full of these.
    private static func edges(_ p: Picture) -> [Bool] {
        var out = [Bool](repeating: false, count: p.width * p.height)
        p.bytes.withUnsafeBufferPointer { b in
            for y in 0..<p.height - 1 {
                for x in 0..<p.width - 1 {
                    let i = (y * p.width + x) * 4, right = i + 4, below = i + p.width * 4
                    for k in 0..<3 where abs(Int(b[i + k]) - Int(b[right + k])) > 9 || abs(Int(b[i + k]) - Int(b[below + k])) > 9 {
                        out[y * p.width + x] = true
                        break
                    }
                }
            }
        }
        return out
    }

    private static func busy(_ box: CGRect, _ p: Picture, _ edges: [Bool]) -> Double {
        let sx = CGFloat(p.width) / p.frame.width, sy = CGFloat(p.height) / p.frame.height
        let x0 = max(0, Int((box.minX - p.frame.minX) * sx)), x1 = min(p.width, Int(((box.maxX - p.frame.minX) * sx).rounded(.up)))
        let y0 = max(0, Int((p.frame.maxY - box.maxY) * sy)), y1 = min(p.height, Int(((p.frame.maxY - box.minY) * sy).rounded(.up)))
        guard x1 > x0, y1 > y0 else { return 0 }
        var n = 0
        for y in y0..<y1 { for x in x0..<x1 where edges[y * p.width + x] { n += 1 } }
        return min(1, Double(n) / Double((x1 - x0) * (y1 - y0)) * 2)
    }

    /// 0 is empty, 1 is full, and more than that is on a toolbar.
    func score(_ r: CGRect) -> Double {
        let c0 = min(max(Int(((r.minX - area.minX) / Self.cell).rounded(.down)), 0), cols - 1), c1 = min(max(Int(((r.maxX - area.minX) / Self.cell).rounded(.up)), c0 + 1), cols)
        let r0 = min(max(Int(((r.minY - area.minY) / Self.cell).rounded(.down)), 0), rows - 1), r1 = min(max(Int(((r.maxY - area.minY) / Self.cell).rounded(.up)), r0 + 1), rows)
        let w = cols + 1
        return (sums[r1 * w + c1] - sums[r0 * w + c1] - sums[r1 * w + c0] + sums[r0 * w + c0]) / Double((r1 - r0) * (c1 - c0))
    }

    /// The nearest clear spot for a rectangle like `her`, leaning toward the emptiest. Nil if she's fine or there's nowhere better.
    func better(than her: CGRect, avoiding: [CGRect]) -> CGRect? {
        let here = score(her)
        guard here > crowded, area.width > her.width, area.height > her.height else { return nil }
        var best: (CGRect, Double)?
        for y in stride(from: area.minY, through: area.maxY - her.height, by: Self.cell) {
            for x in stride(from: area.minX, through: area.maxX - her.width, by: Self.cell) {
                let r = CGRect(x: x, y: y, width: her.width, height: her.height)
                let s = score(r)
                guard s < here - gain, !avoiding.contains(where: r.intersects) else { continue }
                let cost = hypot(x - her.minX, y - her.minY) + s * 2000
                if cost < best?.1 ?? .infinity { best = (r, cost) }
            }
        }
        return best?.0
    }

    // MARK: Looking at the real screen

    /// Where other windows are, front to back. Needs no permission.
    @MainActor static func windows(ignoring mine: [Int]) -> [Window] {
        guard let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let top = NSScreen.screens.first?.frame.height ?? 0
        var out: [Window] = [], front = false
        for w in all {
            guard let layer = w[kCGWindowLayer as String] as? Int, (0...3).contains(layer), (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let n = w[kCGWindowNumber as String] as? Int, !mine.contains(n),
                  let box = w[kCGWindowBounds as String], var r = CGRect(dictionaryRepresentation: box as! CFDictionary), r.width > 60, r.height > 40 else { continue }
            r.origin.y = top - r.maxY
            let pid = w[kCGWindowOwnerPID as String] as? pid_t ?? 0
            out.append(Window(frame: r, front: !front && layer == 0, id: n, app: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "", isNormal: layer == 0))
            if layer == 0 { front = true }
        }
        return out
    }

    /// One small picture of a display without her in it. It's never written to disk. Nil without Screen Recording.
    @MainActor static func picture(of screen: NSScreen, without mine: [Int]) async -> Picture? {
        guard Screenshot.isAllowed, let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let now = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = now.displays.first(where: { $0.displayID == id }) else { return nil }
        let c = SCStreamConfiguration()
        c.width = Int(screen.frame.width / 4); c.height = Int(screen.frame.height / 4) // too small to read
        c.showsCursor = false
        let filter = SCContentFilter(display: display, excludingWindows: now.windows.filter { mine.contains(Int($0.windowID)) })
        guard let i = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c) else { return nil }
        return Picture(i, frame: screen.frame)
    }
}

/// Moving out of the way.
extension Pet {
    struct Roaming {
        static let rest = 25.0               // at least this long between moves
        static let respect = 45.0           // how long a spot you picked is left alone
        var moved = -1e9, placed = -1e9
        var nextGlance = 0.0                 // at the windows
        var nextLook = 0.0                   // at what's under her
        var windows: [Space.Window] = []
        var suspicious = false               // she was in the way the last time she looked
        var looking = false
        var click: (at: CGPoint, time: Double)?
        var still: [Int: (frame: CGRect, since: Double)] = [:]
        var perch: Perch?
        var focus = Focus()
    }

    var ownPanels: [Int] { [panel, bubble.panel, thought.panel].map(\.windowNumber) }

    /// The part of the screen she really covers, with her handle.
    func covered(at p: CGPoint) -> CGRect {
        CGRect(x: p.x - catSize.width * 0.45, y: p.y - 20, width: catSize.width * 0.9, height: catSize.height * 0.95 + 20)
    }

    /// Why she shouldn't move right now, or nil if she may.
    func reasonToStay(_ t: Double, mouse: CGPoint, asked: Bool = false) -> String? {
        if !asked, !store.bool(forKey: "roam"), !perches { return "off" }
        if stayPut { return "staying put" }
        if hidden { return "hidden" }
        if home != nil || welcome.isOpen { return "guide" }
        if playing != nil || goingHome != nil { return "playing" }
        if dragging || carried { return "carried" }
        if pose != nil || strokes.active { return "petted" }
        if bar.mode != .handle { return "in use" }
        if bubble.isOpen || thought.isOpen { return "talking" }
        if run != nil || (anim != nil && loops && !isNapping) { return "busy" }
        if (dozing && !isNapping) || secondsAway() > 180 { return "nobody here" } // asleep on a window is fine if you're here

        if NSEvent.pressedMouseButtons != 0 { return "mouse down" }
        if covered(at: feet).insetBy(dx: -12, dy: -12).contains(mouse) { return "mouse on her" }
        if asked { return nil }
        if t - roaming.placed < Roaming.respect { return "placed by hand" }
        if t - roaming.moved < Roaming.rest { return "just moved" }
        return nil
    }

    /// Every second she checks whether the windows changed. She looks properly once they've settled, or every 20 seconds.
    /// With Stay Put on she goes nowhere by herself; if she's on a window then, she stays on it.
    func updateRoaming(_ t: Double, mouse: CGPoint) {
        if onTask { return } // working for you, right where the work is
        let roams = store.bool(forKey: "roam") && !watchers.isFocusing, pinned = roaming.perch?.pinned == true
        if roaming.perch != nil, !perches, !pinned { getDown() }
        if stayPut || pinned { if roaming.perch != nil { updatePerch(t, mouse: mouse) }; return }
        guard roams || perches else { return }
        if NSEvent.pressedMouseButtons & 1 != 0, !dragging { roaming.click = (mouse, t) } // most likely where they'll type
        if perches { noteFocus(t) }
        if roaming.perch != nil {
            if t >= roaming.nextGlance, !roaming.looking {
                roaming.nextGlance = t + 1
                let windows = windowsNow()
                noteStillness(windows, t)
                if perchOnFocus(windows, t, mouse: mouse) { return }
            }
            guard roaming.perch != nil else { return }
            return updatePerch(t, mouse: mouse)
        }
        guard t >= roaming.nextGlance, !roaming.looking else { return }
        roaming.nextGlance = t + 1
        let why = reasonToStay(t, mouse: mouse), alone = why == "nobody here" // the best time for a nap
        guard why == nil || alone else { roaming.suspicious = false; return }
        let windows = windowsNow()
        noteStillness(windows, t)
        if perches, !alone, perchOnFocus(windows, t, mouse: mouse) { return }
        if windows != roaming.windows {
            roaming.windows = windows
            roaming.nextLook = t + 1
            roaming.suspicious = false
            return
        }
        guard t >= roaming.nextLook else { return }
        roaming.nextLook = t + 20
        if (perches && napIfReady(windows, t, mouse: mouse)) || alone || !roams { return }
        let her = covered(at: feet), size = her.width * her.height
        // On the bare desktop she can't be in the way, so there's no need for a picture.
        guard windows.contains(where: { let o = $0.frame.intersection(her); return !o.isNull && o.width * o.height > size * 0.15 }) else { roaming.suspicious = false; return }
        roaming.looking = true
        look { [weak self] picture in
            guard let self else { return }
            self.roaming.looking = false
            self.decide(windows, picture)
        }
    }

    /// From the Developer page: no waiting and no second look, but the other rules count.
    func findSpotNow() {
        closeBubble()
        thought.close()
        if let why = reasonToStay(now, mouse: NSEvent.mouseLocation, asked: true) { return say("Staying here: \(why).") }
        roaming.looking = true
        let windows = windowsNow()
        look { [weak self] picture in
            guard let self else { return }
            self.roaming.looking = false
            self.roaming.suspicious = true
            self.decide(windows, picture, asked: true)
            if self.run == nil { self.say("Staying here: I'm not in the way, or there's nowhere better.") }
        }
    }

    private func decide(_ windows: [Space.Window], _ picture: Space.Picture?, asked: Bool = false) {
        let t = now, mouse = testClock == nil ? NSEvent.mouseLocation : lastMouse
        guard reasonToStay(t, mouse: mouse, asked: asked) == nil, asked || store.bool(forKey: "roam") else { return }
        let her = covered(at: feet), area = roamingArea
        var avoid = [CGRect(x: mouse.x, y: mouse.y, width: 0, height: 0).insetBy(dx: -90, dy: -90)]
        if let c = roaming.click, t - c.time < 300 { avoid.append(CGRect(x: c.at.x - 60, y: c.at.y - 90, width: 480, height: 150)) }
        let space = Space(area: area, windows: windows, picture: picture, her: her.size)
        guard let spot = space.better(than: her, avoiding: avoid) else { roaming.suspicious = false; return }
        // Something may just be passing by, so she looks twice.
        guard roaming.suspicious else { roaming.suspicious = true; roaming.nextLook = t + 2; return }
        roaming.suspicious = false
        stepAside(to: CGPoint(x: feet.x + spot.minX - her.minX, y: feet.y + spot.minY - her.minY))
    }

    /// Where `covered` may go so that all of her stays on this display.
    private var roamingArea: CGRect {
        let a = screenArea
        return CGRect(x: a.minX + catSize.width * 0.05, y: a.minY + barSpace - 20, width: a.width - catSize.width * 0.1, height: a.height - barSpace + 20 - catSize.height * 0.05)
    }

    /// With Reduce Motion she fades out and in again instead of running.
    func stepAside(to p: CGPoint, in area: NSRect? = nil, then: @escaping () -> Void = {}) {
        let to = fit(p, in: area ?? screenArea), far = hypot(to.x - feet.x, to.y - feet.y)
        roaming.moved = now
        sit()
        if isCalm || calm() {
            panel.alphaValue = 0
            move(feet: to); keepOnScreen(); savePosition()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.5; panel.animator().alphaValue = 1 }
            return then()
        }
        run = Run(to: { to }, speed: max(420, far / 1.6), until: now + 3) { [weak self] _ in
            self?.keepOnScreen()
            self?.savePosition()
            then()
        }
    }

    /// Asks for Screen Recording. macOS only shows its own question once; after that it's System Settings.
    func askForScreen() {
        if !CGRequestScreenCaptureAccess(), store.bool(forKey: "askedForScreen") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        store.set(true, forKey: "askedForScreen")
    }
}
