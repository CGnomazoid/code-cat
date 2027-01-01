import AppKit

/// While she clicks and types for you she's about as big as the mouse pointer: she shrinks where she sits, runs to each
/// thing she's about to click, and runs home and grows back when the task is over. Small, she doesn't cover the work.
extension Pet {
    /// How tall she is then, in points. The pointer is about 24.
    static let tinyHeight: CGFloat = 32
    private static let shrinkTime = 0.3

    private var tinySize: CGFloat { min(1, Self.tinyHeight / (104 * scale)) }
    /// As small as she's going to be, or as big.
    var isRightSize: Bool { shrunk == (tiny ? tinySize : 1) }

    func goTiny() {
        guard !tiny else { return }
        // Her bubble stays where she was: over there it would cover what she's clicking, and Stop and Do It would keep moving.
        workBubble = workBubble ?? (feet, catSize)
        tiny = true
        if hidden { setShrunk(tinySize) } // nobody sees it happen
    }

    /// Beside it, close enough to touch.
    func spotBeside(_ r: CGRect) -> CGPoint {
        let w = catSize.width, area = screenArea(at: CGPoint(x: r.midX, y: r.midY))
        var x = r.minX - w * 0.58
        if x - w / 2 < area.minX { x = r.maxX + w * 0.58 }
        return fit(CGPoint(x: x, y: r.midY - catSize.height * 0.45), in: area)
    }

    func updateSize(_ dt: Double) {
        // Back to her own size once she's home, or wherever you carried her or started typing to her.
        if tiny, !onTask, run == nil, goingHome == nil || carried || bar.mode == .compose { tiny = false }
        guard !isRightSize else { return }
        let want = tiny ? tinySize : 1, step = (1 - tinySize) * dt / Self.shrinkTime
        setShrunk(isCalm || hidden ? want : want < shrunk ? max(want, shrunk - step) : min(want, shrunk + step))
    }

    private func setShrunk(_ s: CGFloat) {
        let was = shrunk, p = feet
        guard s != was else { return }
        shrunk = s
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let k = s / was, f = sprite.frame
        sprite.frame = CGRect(x: f.minX * k, y: f.minY * k, width: f.width * k, height: f.height * k)
        sprite.shadowRadius = 3 * scale * s
        sprite.shadowOffset = CGSize(width: 0, height: -2 * scale * s)
        // Her phone and the bar under her don't shrink along, so they're put away.
        for l in cat.layer?.sublayers ?? [] where l !== sprite { l.opacity = s < 1 ? 0 : 1 }
        bar.isHidden = s < 1
        place(feet: p)
        CATransaction.commit()
        if s == 1 { workBubble = nil }
    }
}
