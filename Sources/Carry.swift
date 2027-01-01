import AppKit

/// Being moved by hand: a hand holds her gently by the scruff, and she hangs from it and swings a little as it goes.
struct Carry {
    var frame = 0
    var nextFrame: Double
    var last: (x: Double, t: Double)
    var speed = 0.0     // sideways, in points a second, smoothed
    var angle = 0.0     // how far she swings, in radians. Positive swings her feet to the right
    var spin = 0.0

    static let most = 0.3

    /// A pendulum that trails behind the hand, then settles.
    mutating func swing(to x: Double, at t: Double) {
        let dt = min(max(t - last.t, 0), 0.1)
        guard dt > 0 else { return }
        speed += ((x - last.x) / dt - speed) * min(1, dt * 12)
        last = (x, t)
        let rest = -min(max(speed / 2600, -Self.most), Self.most)
        for _ in 0..<4 { // small steps, so a slow tick can't throw her
            spin += ((rest - angle) * 90 - spin * 9) * dt / 4
            angle += spin * dt / 4
        }
        angle = min(max(angle, -Self.most), Self.most)
    }

    /// The frame after this one: lifted once, then the six that loop.
    static func next(_ i: Int) -> Int { i % 6 + 1 }
}

extension Sprites {
    /// The picture for one carried frame, where the hand holds it, as shares of the picture from its bottom left, and how much lower to draw it.
    /// Pets made before the carried row hang in the highest part of their jump, held behind the head.
    func held(_ i: Int) -> (image: CGImage, at: CGPoint, drop: Double, behind: Bool) {
        if !carried.isEmpty { return (carried[i % carried.count], CGPoint(x: Self.scruff.x / 192, y: 1 - Self.scruff.y / 208), 0, false) }
        return hanging
    }
}

extension Pet {
    /// The hand takes hold of her.
    func pickUp() {
        sit()
        carry = Carry(nextFrame: now + 0.14, last: (panel.frame.midX, now))
        if sprites.held(0).behind { cat.layer?.insertSublayer(grip, below: sprite) } else { cat.layer?.insertSublayer(grip, above: sprite) }
        if grip.shadowOpacity == 0 {
            grip.minificationFilter = .trilinear
            grip.shadowColor = .black
            grip.shadowOpacity = 0.35
        }
        grip.removeAllAnimations()
        showCarried()
        guard !isCalm else { return }
        moveGrip(from: reach, to: .zero, fade: (0, 1), for: 0.14)
    }

    func updateCarry(_ t: Double) {
        if carry == nil { pickUp() }
        guard var c = carry else { return }
        if t >= c.nextFrame { c.frame = Carry.next(c.frame); c.nextFrame = t + 0.16 }
        if isCalm { c.angle = 0 } else { c.swing(to: panel.frame.midX, at: t) }
        carry = c
        showCarried()
    }

    private func showCarried() {
        guard let c = carry else { return }
        let held = sprites.held(c.frame), s = catSize
        show(held.image)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let at = CGPoint(x: held.at.x * s.width, y: (held.at.y - held.drop) * s.height)
        sprite.anchorPoint = held.at
        sprite.position = at
        sprite.transform = CATransform3DMakeRotation(c.angle, 0, 0, 1)
        // The hand stays upright while she swings under it.
        let pinch = CGPoint(x: Sprites.scruff.x / 192, y: 1 - Sprites.scruff.y / 208)
        grip.contents = sprites.grip
        grip.opacity = 1
        grip.isHidden = false
        grip.bounds = CGRect(origin: .zero, size: s)
        grip.anchorPoint = pinch
        grip.position = at
        grip.shadowRadius = sprite.shadowRadius
        grip.shadowOffset = sprite.shadowOffset
        CATransaction.commit()
    }

    /// Set down: she reaches for the floor and lands while the hand lets go and leaves.
    func putDown() {
        letGo()
        guard !isCalm else { return sit() }
        let jump = sprites.count(.jump), land = (max(0, jump - 2)..<jump).map { (image: sprites.frame(.jump, $0), time: 0.11) }
        act("landing", (sprites.carried.last.map { [(image: $0, time: 0.12)] } ?? []) + land)
    }

    func letGo() {
        carry = nil
        guard !isCalm else { grip.isHidden = true; return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        grip.opacity = 0
        CATransaction.commit()
        moveGrip(from: .zero, to: reach, fade: (1, 0), for: 0.3)
    }

    /// Where the hand comes from and goes back to, up and to the left.
    private var reach: CGSize { CGSize(width: -catSize.width * 0.09, height: catSize.height * 0.06) }

    private func moveGrip(from a: CGSize, to b: CGSize, fade: (Float, Float), for seconds: Double) {
        let move = CABasicAnimation(keyPath: "transform.translation"), show = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
        move.fromValue = a; move.toValue = b
        show.fromValue = fade.0; show.toValue = fade.1
        both.animations = [move, show]
        both.duration = seconds
        both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        grip.add(both, forKey: "reach")
    }
}
