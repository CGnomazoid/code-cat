import AppKit

/// Yarn to throw and treats to give, only when you ask for them. She goes back to her spot afterwards.
struct Ball {
    var at: CGPoint            // its middle
    var speed = CGVector.zero  // points per second
    var turn = 0.0             // how far it has rolled, in radians
    let radius: CGFloat
    var bounce = 0.62

    /// Falls, bounces off the floor and the sides, and rolls to a stop.
    mutating func step(_ dt: Double, in area: CGRect) {
        speed.dy -= 1900 * dt
        at.x += speed.dx * dt
        at.y += speed.dy * dt
        if at.x < area.minX + radius { at.x = area.minX + radius; speed.dx = abs(speed.dx) * 0.7 }
        if at.x > area.maxX - radius { at.x = area.maxX - radius; speed.dx = -abs(speed.dx) * 0.7 }
        if at.y > area.maxY - radius { at.y = area.maxY - radius; speed.dy = -abs(speed.dy) * 0.5 }
        if at.y < area.minY + radius {
            at.y = area.minY + radius
            speed.dy = speed.dy < -130 ? -speed.dy * bounce : 0
            speed.dx *= exp(-1.3 * dt)
            if speed.dy == 0, abs(speed.dx) < 14 { speed.dx = 0 }
        }
        turn -= speed.dx * dt / radius
    }
    var isStill: Bool { speed.dx == 0 && speed.dy == 0 }
}

/// Small pixel pictures in the same style as the cat: flat warm colors and a dark brown outline.
enum ToyArt {
    typealias Color = (r: Double, g: Double, b: Double)
    private static let outline: Color = (62, 32, 24)

    /// Squares per unit of the shapes below, so the steps are about as fine as the cat's.
    static let fine = 1.6
    static let yarnSize = CGSize(width: 48, height: 48), fishSize = CGSize(width: 52, height: 33)

    /// Fills each square with the color `fill` gives it, and draws the outline around the shape.
    static func draw(_ w: Int, _ h: Int, _ fill: (Double, Double) -> Color?) -> CGImage? {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let colors = (0..<w * h).map { i in fill(Double(i % w) + 0.5, Double(i / w) + 0.5) }
        for y in 0..<h {
            for x in 0..<w {
                let near = [(1, 0), (-1, 0), (0, 1), (0, -1), (2, 0), (-2, 0), (0, 2), (0, -2), (1, 1), (1, -1), (-1, 1), (-1, -1)].contains { dx, dy in
                    (0..<w).contains(x + dx) && (0..<h).contains(y + dy) && colors[(y + dy) * w + x + dx] != nil
                }
                guard let c = colors[y * w + x] ?? (near ? outline : nil) else { continue }
                let i = (y * w + x) * 4
                for (k, v) in [c.r, c.g, c.b].enumerated() { px[i + k] = UInt8(min(max(v, 0), 255)) }
                px[i + 3] = 255
            }
        }
        return px.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }

    static let turns = 24
    /// A ball of yarn, once for each step of a full turn. The light stays at the upper left while the strands go round.
    static let yarn: [CGImage] = (0..<turns).compactMap { n in
        let a = Double(n) / Double(turns) * 2 * .pi
        return draw(48, 48) { x, y in
            let dx = x / fine - 15, dy = y / fine - 15, r = 13.5, d = hypot(dx, dy)
            guard d < r else { return nil }
            let u = dx * cos(a) - dy * sin(a), v = dx * sin(a) + dy * cos(a)
            // Three bundles of strands, wound in different directions.
            let along = v > 3 ? u + v * v * 0.045 : u + v < -3 ? v - u * 0.55 : u * 0.35 + v * 1.05 + u * u * 0.03
            let strand = (along / 3.4 + 40).truncatingRemainder(dividingBy: 1)
            let seam = abs(v - 3) < 0.6 || (v <= 3 && abs(u + v + 3) < 0.7)
            let light = (-dx - dy) / r // from the upper left
            let shade = (seam ? 0.72 : strand < 0.3 ? 0.8 : 1) * (light > 0.75 ? 1.13 : light < -0.7 ? 0.8 : 1)
            return (238 * shade, 104 * shade, 92 * shade)
        }
    }

    /// A fish biscuit, whole and after each bite.
    static let fish: [CGImage] = (0..<3).compactMap { bites in
        draw(52, 33) { px, py in
            let x = px / fine, y = py / fine
            let body = pow((x - 12.5) / 10.5, 2) + pow((y - 10) / 7, 2) < 1
            let tail = x > 20 && x < 30 && abs(y - 10) < 1.6 + (x - 20) * 0.68 && !(x > 27 && abs(y - 10) < (x - 27) * 1.3)
            guard body || tail else { return nil }
            let edge = 32 - Double(bites) * 10.5
            if bites > 0, x > edge - 1.4 * abs(sin(y * 0.9)) - 0.6 { return nil }
            if hypot(x - 6.8, y - 8) < 1.25 { return outline }
            let score = [12.0, 16.0].contains { abs(x - $0 - abs(y - 10) * 0.35) < 0.7 && abs(y - 10) < 4 }
            let shade = score ? 0.78 : y > 13.4 ? 0.85 : y < 6 ? 1.1 : 1
            return (232 * shade, 170 * shade, 98 * shade)
        }
    }

    static let heart: CGImage? = draw(24, 23) { px, py in
        let x = px / fine, y = py / fine
        let u = (x - 7.5) / 5.1, v = (6.9 - y) / 5.1
        guard pow(u * u + v * v - 1, 3) - u * u * v * v * v <= 0 else { return nil }
        return u < -0.2 && v > 0.35 ? (255, 176, 170) : (238, 92, 92)
    }
}

/// One toy on the screen, in a window its own size. You can pick it up and throw it.
@MainActor
final class Toy: NSView {
    enum Kind { case yarn, treat }
    let kind: Kind
    var ball: Ball
    var area: CGRect
    private(set) var held = false
    var bites = 0 { didSet { draw() } }
    var mirrored = false { didSet { draw() } } // tail to the left
    var touched: () -> Void = {}
    var shown: CGImage? { picture.contents.map { $0 as! CGImage } }
    let panel: NSPanel
    private let picture = CALayer()
    private var link: CADisplayLink?
    private var last = 0.0
    private var trail: [(at: CGPoint, time: Double)] = []
    private var grip = CGSize.zero

    init(_ kind: Kind, at p: CGPoint, scale: Double, in area: CGRect, live: Bool) {
        self.kind = kind
        self.area = area
        let art = kind == .yarn ? ToyArt.yarnSize : ToyArt.fishSize, dot = scale * 1.15 / ToyArt.fine
        ball = Ball(at: p, radius: art.height * dot / 2)
        if kind == .treat { ball.bounce = 0.35 }
        let size = CGSize(width: (art.width * dot).rounded(), height: (art.height * dot).rounded())
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init(frame: CGRect(origin: .zero, size: size))
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = kind == .treat
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.title = kind == .yarn ? "Code Cat yarn" : "Code Cat treat"
        panel.contentView = self
        wantsLayer = true
        picture.frame = bounds
        picture.magnificationFilter = .nearest
        picture.minificationFilter = .nearest
        layer?.addSublayer(picture)
        setAccessibilityLabel(kind == .yarn ? "Ball of yarn" : "Treat")
        draw()
        panel.orderFrontRegardless()
        if live {
            link = displayLink(target: self, selector: #selector(frame(_:)))
            link?.add(to: .main, forMode: .common)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func frame(_ l: CADisplayLink) {
        let dt = last == 0 ? 0 : min(l.timestamp - last, 0.05)
        last = l.timestamp
        advance(dt)
    }

    func advance(_ dt: Double) {
        guard !held, !ball.isStill || ball.at.y > area.minY + ball.radius + 0.5 else { return }
        ball.step(dt, in: area)
        draw()
    }

    private func draw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if kind == .yarn {
            let n = Int((ball.turn / (2 * .pi) * Double(ToyArt.turns)).rounded()) % ToyArt.turns
            picture.contents = ToyArt.yarn[(n + ToyArt.turns) % ToyArt.turns]
        } else { picture.contents = bites < ToyArt.fish.count ? ToyArt.fish[bites] : nil }
        picture.transform = mirrored ? CATransform3DMakeScale(-1, 1, 1) : CATransform3DIdentity
        CATransaction.commit()
        let s = panel.frame.size
        panel.setFrameOrigin(CGPoint(x: (ball.at.x - s.width / 2).rounded(), y: (ball.at.y - s.height / 2).rounded()))
    }

    func remove() {
        link?.invalidate(); link = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 }) { [panel] in MainActor.assumeIsolated { panel.orderOut(nil) } }
    }

    // MARK: Throwing

    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func resetCursorRects() { if kind == .yarn { addCursorRect(bounds, cursor: .openHand) } }
    override func mouseDown(with e: NSEvent) {
        let m = NSEvent.mouseLocation
        grip = CGSize(width: ball.at.x - m.x, height: ball.at.y - m.y)
        hold(at: m, time: e.timestamp, fresh: true)
    }
    override func mouseDragged(with e: NSEvent) { hold(at: NSEvent.mouseLocation, time: e.timestamp) }
    override func mouseUp(with e: NSEvent) { letGo(time: e.timestamp) }

    func hold(at m: CGPoint, time: Double, fresh: Bool = false) {
        if fresh { trail = []; held = true; ball.speed = .zero; touched() }
        trail.append((m, time))
        trail.removeAll { time - $0.time > 0.09 }
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(m) }), !fresh { onScreen(screen) }
        let to = CGPoint(x: min(max(m.x + grip.width, area.minX + ball.radius), area.maxX - ball.radius),
                         y: min(max(m.y + grip.height, area.minY + ball.radius), area.maxY - ball.radius))
        ball.turn -= (to.x - ball.at.x) / ball.radius
        ball.at = to
        draw()
    }

    /// Keeps the speed your hand had over the last moment.
    func letGo(time: Double) {
        guard held else { return }
        held = false
        guard let a = trail.first, let b = trail.last, b.time - a.time > 0.004, time - b.time < 0.08 else { ball.speed = CGVector(dx: 0, dy: -1); return }
        let dt = b.time - a.time, most = 2600.0
        ball.speed = CGVector(dx: min(max((b.at.x - a.at.x) / dt, -most), most), dy: min(max((b.at.y - a.at.y) / dt, -most), most))
        if ball.speed.dy == 0 { ball.speed.dy = -1 }
    }

    private var screenChanged: (NSScreen) -> Void = { _ in }
    func onScreenChange(_ f: @escaping (NSScreen) -> Void) { screenChanged = f }
    private func onScreen(_ s: NSScreen) { screenChanged(s) }
}

/// What she's doing with the toy that's out.
struct Playing {
    let toy: Toy
    var home: CGPoint?       // where she was; nil once you've moved her yourself
    var next: Double         // when she makes her next move
    var pats = 0
    var lastTouch: Double
    var bored = false
}

extension Pet {
    var canPlay: Bool { !hidden && home == nil && bar.mode != .compose && !bubble.isOpen }

    @objc func throwYarn() { bringOut(.yarn) }
    @objc func giveTreat() { bringOut(.treat) }
    @objc func putToyAway() { endPlay() }

    /// The floor is where her feet go when she's as low as she can be, so they share it.
    private func floor(of a: CGRect) -> CGRect { CGRect(x: a.minX, y: a.minY + barSpace, width: a.width, height: a.height - barSpace) }

    func bringOut(_ kind: Toy.Kind) {
        guard canPlay else { return }
        let back = playing?.home ?? feet
        playing?.toy.remove()
        playing = nil
        if dozing { wake() }
        thought.close()
        let area = floor(of: screenArea), side: CGFloat = feet.x < area.midX ? 1 : -1
        // Treats land on the ground she's on. Yarn falls all the way down.
        let ground = kind == .treat ? CGRect(x: area.minX, y: feet.y, width: area.width, height: max(area.maxY - feet.y, 200)) : area
        let from = CGPoint(x: feet.x + side * catSize.width * (kind == .treat ? 1.15 : 0.5), y: min(feet.y + catSize.height * 1.05, area.maxY - 40))
        let toy = Toy(kind, at: from, scale: scale, in: ground, live: testClock == nil)
        toy.ball.speed = kind == .yarn ? CGVector(dx: side * .random(in: 320...520), dy: 380) : CGVector(dx: 0, dy: -1)
        toy.touched = { [weak self] in self?.toyTouched() }
        toy.onScreenChange { [weak self, weak toy] s in if let self, let toy { toy.area = self.floor(of: s.visibleFrame) } }
        toy.mirrored = side > 0 // she starts at the tail
        playing = Playing(toy: toy, home: back, next: now + 0.45, lastTouch: now)
        watch = (from, now + 1)
    }

    private func toyTouched() {
        playing?.lastTouch = now
        playing?.bored = false
        playing?.pats = 0
        stopRunning()
        if dozing || scene != nil { sit() }
    }

    func updateToy(_ t: Double) {
        guard var p = playing else { return }
        if testClock != nil { p.toy.advance(1.0 / 30) }
        guard canPlay else { return endPlay(goHome: false) }
        if carried { p.home = nil; p.next = t + 1; playing = p; return }
        watch = (p.toy.ball.at, t + 0.5)
        if p.toy.held { p.next = t + 0.12; playing = p; return }
        playing = p
        guard t >= p.next, run == nil, !dragging, pose == nil, anim == nil || !loops else { return }
        if p.toy.kind == .treat { return updateTreat(t) }
        if p.bored { if t - p.lastTouch > 14 { endPlay() }; return }
        if isBeside(p.toy) { return pat(t) }
        chase()
    }

    private func isBeside(_ toy: Toy) -> Bool {
        abs(toy.ball.at.x - feet.x) < catSize.width * 0.5 + toy.ball.radius && abs(feet.y - toy.area.minY) < 4 && toy.ball.at.y - toy.area.minY < catSize.height * 0.6
    }

    private func besideToy(_ toy: Toy) -> CGPoint {
        let side: CGFloat = feet.x < toy.ball.at.x ? -1 : 1
        let p = CGPoint(x: toy.ball.at.x + side * (catSize.width * 0.3 + toy.ball.radius * 0.6), y: toy.area.minY)
        return CGPoint(x: min(max(p.x, toy.area.minX + catSize.width / 2), toy.area.maxX - catSize.width / 2), y: p.y)
    }

    private func chase() {
        guard let toy = playing?.toy else { return }
        playing?.next = now + 0.1
        if isCalm { move(feet: besideToy(toy)); return } // no running
        if dozing || scene != nil { sit() }
        run = Run(to: { [weak self, weak toy] in
            guard let self, let toy else { return self?.feet ?? .zero }
            return self.besideToy(toy)
        }, speed: 430 * max(scale, 1), until: now + 6) { [weak self] _ in self?.playing?.next = (self?.now ?? 0) + 0.05 }
    }

    /// Bats the ball away. After a few she's had enough, until you throw it again.
    private func pat(_ t: Double) {
        guard let toy = playing?.toy else { return }
        if (playing?.pats ?? 0) >= 4 {
            playing?.bored = true
            playing?.lastTouch = t
            play(.wave)
            return
        }
        playing?.pats += 1
        playing?.next = t + 0.85
        let away: CGFloat = toy.ball.at.x < toy.area.minX + 120 ? 1 : toy.ball.at.x > toy.area.maxX - 120 ? -1 : toy.ball.at.x < feet.x ? -1 : 1
        play(Bool.random() ? .paw : .jump)
        toy.ball.speed = CGVector(dx: away * .random(in: 260...620), dy: .random(in: 260...560))
    }

    private func updateTreat(_ t: Double) {
        guard let toy = playing?.toy, toy.ball.isStill else { return }
        guard isBeside(toy) else { return chase() }
        toy.bites += 1
        playing?.next = t + 0.55
        if toy.bites < ToyArt.fish.count { return play(.paw) }
        treats = treats.filter { t - $0 < 900 } + [t]
        let full = treats.count > 4
        endPlay(after: 1.8)
        if testClock == nil { Hearts.rise(from: headOnScreen, scale: scale) }
        if full, act("yawning", sprites.yawn) {} else { play(.jump) }
        if Thoughts.isOffered, store.bool(forKey: "thoughts") {
            let line = full ? ["I regret nothing.", "I live here now. On the floor.", "One more. Then I'll stop."] : ["Finally. A treat.", "I will allow it.", "We never speak of the diet.", "Yes. This. More of this.", "I knew you were good."]
            thought.open(line.randomElement()!, until: t + 4)
            thought.place(head: headOnScreen, in: screenArea)
        }
    }

    /// Clears the toy, then she trots back to where she was.
    func endPlay(goHome: Bool = true, after wait: Double = 0) {
        guard let p = playing else { return }
        p.toy.remove()
        playing = nil
        guard let back = p.home, hypot(back.x - feet.x, back.y - feet.y) > 2 else { return }
        if !goHome { stopRunning(); return move(feet: back) }
        goingHome = (back, now + wait)
    }

    func updateGoingHome(_ t: Double) {
        guard let g = goingHome else { return }
        if carried || playing != nil || home != nil { goingHome = nil; return }
        guard t >= g.when, run == nil, pose == nil, anim == nil, bar.mode != .compose else { return }
        goingHome = nil
        if isCalm { return move(feet: g.to) }
        run = Run(to: { g.to }, speed: 330 * max(scale, 1), until: t + 8) { [weak self] _ in self?.move(feet: g.to) }
    }
}

/// Three little hearts that float up and fade.
@MainActor
enum Hearts {
    static func rise(from head: CGRect, scale: Double) {
        guard let art = ToyArt.heart else { return }
        let s = CGSize(width: 15 * scale, height: 14 * scale)
        let panel = NSPanel(contentRect: CGRect(x: head.midX - 70 * scale / 1.5, y: head.maxY - 24, width: 140 * scale / 1.5, height: 120), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.ignoresMouseEvents = true; panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = NSView(frame: CGRect(origin: .zero, size: panel.frame.size)); v.wantsLayer = true
        panel.contentView = v
        panel.orderFrontRegardless()
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for i in 0..<3 {
            let l = CALayer(), x = panel.frame.width * (0.28 + 0.22 * CGFloat(i)), y0: CGFloat = 14 + (i == 1 ? 16 : 0)
            l.contents = art; l.magnificationFilter = .nearest
            l.frame = CGRect(x: x - s.width / 2, y: y0, width: s.width, height: s.height)
            l.opacity = 0
            v.layer?.addSublayer(l)
            let up = CABasicAnimation(keyPath: "position.y"); up.byValue = still ? 0 : 56
            let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.15, 0.6, 1]
            let both = CAAnimationGroup(); both.animations = [up, fade]; both.duration = 1.3; both.beginTime = CACurrentMediaTime() + Double(i) * 0.16
            l.add(both, forKey: "rise")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) { panel.orderOut(nil) }
    }
}
