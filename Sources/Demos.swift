import SwiftUI

/// Little looping scenes on a make-believe Mac, like the ones in Apple's Trackpad settings.
/// They're drawn live, so they show the person's own pet in the guide's colors.
struct Demo: View {
    enum Kind: Hashable {
        case outOfTheWay        // your pet covers a window, and it trots to an empty spot
        case ask(Brain)         // you type to your pet, and the answer shows up in an app or a bubble
        case photo              // a photo is dragged into ChatGPT and sent
    }
    let kind: Kind
    let sprites: Sprites
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var still

    init(_ kind: Kind, sprites: Sprites) { self.kind = kind; self.sprites = sprites }

    var body: some View {
        Group {
            if still { DemoScene(kind: kind, sprites: sprites, time: kind.clearest, still: true) }
            else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { now in
                    DemoScene(kind: kind, sprites: sprites, time: max(0, now.date.timeIntervalSince(start)).truncatingRemainder(dividingBy: kind.length))
                }
            }
        }
        .id(kind)
        .onChange(of: kind) { start = Date() }
        .accessibilityElement().accessibilityLabel(kind.words(sprites.name)).accessibilityAddTraits(.isImage)
    }
}

extension Demo.Kind {
    var length: Double {
        switch self {
        case .outOfTheWay: 6.6
        case .ask: 7.6
        case .photo: 6.6
        }
    }
    /// The one moment that says it all, for people who turn motion off.
    var clearest: Double {
        switch self {
        case .outOfTheWay: 4.3
        case .ask: 6.6
        case .photo: 1.95
        }
    }
    func words(_ pet: String) -> String {
        switch self {
        case .outOfTheWay: "Demo: \(pet) is covering a window, then trots to an empty spot."
        case .ask(let b) where b.app != nil: "Demo: you type a message under \(pet), and it opens in \(b.name)."
        case .ask: "Demo: you type a message under \(pet), and the answer appears in a speech bubble."
        case .photo: "Demo: a photo is dragged into the message box in ChatGPT, then sent."
        }
    }
}

/// One moment of a demo. Everything is placed on a 300 by 170 screen and scaled to fit.
struct DemoScene: View {
    let kind: Demo.Kind
    let sprites: Sprites
    let time: Double
    var still = false
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    static let size = CGSize(width: 300, height: 170)

    var body: some View {
        Canvas { c, room in
            c.scaleBy(x: room.width / Self.size.width, y: room.height / Self.size.height)
            var d = Drawing(c: c, sprites: sprites, palette: palette, dark: scheme == .dark, t: time, still: still)
            d.wallpaper()
            // Everything but the screen fades at the ends, so the loop has no jump.
            d.c.opacity = min(ramp(time, 0, 0.3), 1 - ramp(time, kind.length - 0.35, kind.length - 0.05))
            switch kind {
            case .outOfTheWay: d.outOfTheWay()
            case .ask(let b): d.ask(b)
            case .photo: d.photo()
            }
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(scheme == .dark ? .white.opacity(0.18) : .black.opacity(0.14)) }
    }
}

/// From 0 to 1 between two moments, starting and stopping gently.
private func ramp(_ t: Double, _ from: Double, _ to: Double) -> Double {
    let x = min(1, max(0, (t - from) / (to - from)))
    return x * x * (3 - 2 * x)
}
private func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func mix(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint { CGPoint(x: mix(a.x, b.x, k), y: mix(a.y, b.y, k)) }

private struct Drawing {
    var c: GraphicsContext
    let sprites: Sprites
    let palette: Palette
    let dark: Bool
    let t: Double
    let still: Bool

    private var ink: Color { dark ? .white : .black }
    private var paper: Color { dark ? Color(white: 0.17) : .white }
    private var accent: GraphicsContext.Shading { .linearGradient(Gradient(colors: [Palette.color(palette.fill), Palette.color(palette.deep)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 170)) }

    // MARK: The three scenes

    mutating func outOfTheWay() {
        let grown = ramp(t, 1.2, 2.3)
        let w = CGRect(x: 16, y: 28, width: mix(104, 196, grown), height: mix(74, 122, grown))
        window(w)
        // Writing that fills the window as it grows, and a button that ends up right behind the pet.
        inside(w) { d in
            d.lines(CGRect(x: 28, y: 50, width: w.width - 24, height: w.height - 34), widths: [0.5, 1, 0.94, 0.98, 0.7, 1, 0.9, 0.55])
        }
        let shown = ramp(t, 1.9, 2.3), press = tap(at: 5.1)
        let button = CGRect(x: 150, y: 126, width: 50, height: 16).insetBy(dx: press, dy: press / 2)
        faded(shown) { d in
            d.c.fill(Path(roundedRect: button, cornerRadius: 8), with: d.accent)
            d.write("Done", at: CGPoint(x: button.midX, y: button.midY), size: 9.5, weight: .semibold, .white)
        }
        // Your pet notices, trots over, and waves once it's settled.
        let from = 172.0, to = 254.0, go = ramp(t, 2.95, 3.95), x = mix(from, to, go)
        if still { faded(0.28) { $0.pet(.idle, since: 0, x: from) }; arrow(from: 196, to: 226, y: 92) }
        if still { pet(.idle, since: 0, x: to) }
        else if go > 0, go < 1 { pet(.runRight, since: 2.95, x: x) }
        else if t > 2.45, go == 0 { pet(.curious, since: 2.45, x: x) }
        else if t > 4.15, t < 4.15 + length(.wave) { pet(.wave, since: 4.15, x: x) }
        else { pet(.idle, since: nil, x: x) }

        let corner = CGPoint(x: w.maxX - 2, y: w.maxY - 2)
        let hand = t < 1.2 ? mix(CGPoint(x: 78, y: 142), corner, ramp(t, 0.35, 1.05)) : t < 2.5 ? corner : mix(corner, CGPoint(x: 178, y: 136), ramp(t, 4.3, 4.95))
        cursor(hand, down: (t > 1.1 && t < 2.4) || press > 0.2)
    }

    mutating func ask(_ b: Brain) {
        let inApp = b.app != nil
        let x = 66.0, feet = 112.0, question = inApp ? "Plan my week" : "What's 15% of 80?"
        let open = ramp(t, 1.05, 1.35) - ramp(t, 3.1, 3.35), sent = 2.95

        // The answer: in the app's own window, or right beside your pet.
        if inApp {
            let up = ramp(t, 3.3, 3.7)
            if up > 0 {
                let w = CGRect(x: 134, y: 24, width: 154, height: 132)
                faded(up) { d in
                    d.c.translateBy(x: w.midX * (1 - up) * 0.12, y: w.midY * (1 - up) * 0.12); d.c.scaleBy(x: mix(0.88, 1, up), y: mix(0.88, 1, up))
                    d.window(w)
                    d.tile(b.icon, CGRect(x: 142, y: 42, width: 16, height: 16))
                    d.write(b.name, at: CGPoint(x: 163, y: 50), size: 11, weight: .semibold, d.ink, anchor: .leading)
                    d.said(question, right: 280, y: 74, shown: ramp(d.t, 3.75, 4.0))
                    d.lines(CGRect(x: 144, y: 94, width: 128, height: 52), widths: [0.9, 1, 0.82, 0.95, 0.5], grow: (d.t - 4.4) / 1.3)
                }
            }
        } else {
            let up = ramp(t, 3.3, 3.6)
            if up > 0 {
                faded(up) { d in
                    let r = CGRect(x: 112, y: 38 + 6 * (1 - up), width: 172, height: 56)
                    var tail = Path()
                    tail.addLines([CGPoint(x: r.minX + 3, y: r.maxY - 28), CGPoint(x: r.minX - 8, y: r.maxY - 17), CGPoint(x: r.minX + 3, y: r.maxY - 13)]); tail.closeSubpath()
                    let p = Path(roundedRect: r, cornerRadius: 14).union(tail)
                    d.lifted { $0.fill(p, with: .color(Color(white: 0.19))) }
                    if d.t < 4.4 { d.dots(CGPoint(x: r.minX + 26, y: r.midY), .white) }
                    else {
                        let answer = "That's 12. Easy one!"
                        d.write(String(answer.prefix(Int((d.t - 4.4) * 22))), at: CGPoint(x: r.minX + 14, y: r.midY), size: 14, weight: .medium, .white, anchor: .leading)
                    }
                }
            }
        }

        let happy = 5.7
        if !still, t > happy, t < happy + length(.wave) { pet(.wave, since: happy, x: x, feet: feet) }
        else if !still, t > sent, t < 4.4 { pet(.curious, since: sent, x: x, feet: feet) }
        else { pet(.idle, since: nil, x: x, feet: feet) }

        // Under your pet: the message box, with the assistant's button below it. That button sends to the app; the arrow sends to your pet.
        let bar = CGRect(x: x - mix(12, 56, open), y: 124 - mix(3, 2, open), width: mix(24, 112, open), height: mix(6, 42, open))
        c.fill(Path(roundedRect: bar, cornerRadius: min(12, bar.height / 2)), with: .color(Color(white: mix(0.42, 0.19, open)).opacity(0.95)))
        let arrow = CGPoint(x: x + 44, y: 133), button = CGPoint(x: x - 44, y: 153)
        if open > 0.9 {
            let typed = String(question.prefix(Int(max(0, t - 1.45) * 14))), press = tap(at: sent)
            c.fill(Path(roundedRect: CGRect(x: bar.minX + 4, y: 125, width: bar.width - 8, height: 17), cornerRadius: 8.5), with: .color(.black.opacity(0.28)))
            write(typed, at: CGPoint(x: bar.minX + 11, y: arrow.y), size: 9.5, weight: .medium, .white, anchor: .leading)
            let up = CGRect(x: arrow.x - 6.5, y: arrow.y - 6.5, width: 13, height: 13).insetBy(dx: inApp ? 0 : press, dy: inApp ? 0 : press)
            c.fill(Path(ellipseIn: up), with: .color(Color(white: typed.isEmpty ? 0.34 : 0.95)))
            symbol("arrow.up", arrow, size: 7, Color(white: 0.12))
            let to = CGRect(x: button.x - 7.5, y: button.y - 7.5, width: 15, height: 15).insetBy(dx: inApp ? press : 0, dy: inApp ? press : 0)
            c.fill(Path(ellipseIn: to), with: accent)
            symbol(b.icon, button, size: 7.5, .white)
        }
        let handle = CGPoint(x: x + 2, y: 124), send = inApp ? CGPoint(x: button.x + 2, y: button.y + 1) : CGPoint(x: arrow.x + 2, y: arrow.y + 1)
        let aside = CGPoint(x: 104, y: 153) // clear of the typing
        let hand = t < 1.15 ? mix(CGPoint(x: 112, y: 156), handle, ramp(t, 0.35, 0.95)) : t < 2.4 ? mix(handle, aside, ramp(t, 1.15, 1.5)) : mix(aside, send, ramp(t, 2.45, 2.85))
        faded(1 - ramp(t, 3.3, 3.6)) { $0.cursor(hand, down: $0.tap(at: 1.05) > 0.2 || $0.tap(at: sent) > 0.2) }
    }

    mutating func photo() {
        let w = CGRect(x: 104, y: 22, width: 184, height: 138), sent = 3.35, gone = ramp(t, sent, sent + 0.3)
        window(w)
        tile(Brain.chatGPT.icon, CGRect(x: 112, y: 40, width: 16, height: 16))
        write("ChatGPT", at: CGPoint(x: 133, y: 48), size: 11, weight: .semibold, ink, anchor: .leading)

        // What was sent, then ChatGPT getting to work.
        if gone > 0 {
            faded(gone) { d in
                let y = mix(8, 0, gone), r = CGRect(x: 200, y: 40 + y, width: 80, height: 54)
                d.c.fill(Path(roundedRect: r, cornerRadius: 10), with: .color(d.palette.accent.opacity(0.18)))
                d.picture(CGRect(x: 205, y: 45 + y, width: 34, height: 44), corner: 5)
                d.lines(CGRect(x: 245, y: 50 + y, width: 29, height: 40), widths: [1, 0.85, 1, 0.6])
            }
            if t > 4.1 { faded(ramp(t, 4.1, 4.3)) { $0.dots(CGPoint(x: 128, y: 107), $0.ink) } }
        }

        // The message box, with the prompt already in it. It makes room when the photo lands.
        let over = ramp(t, 1.55, 1.8), landed = ramp(t, 2.2, 2.45) - gone
        let tall = mix(34, 60, landed), box = CGRect(x: 112, y: 152 - tall, width: 168, height: tall)
        c.fill(Path(roundedRect: box, cornerRadius: 10), with: .color(dark ? Color(white: 0.25) : Color(white: 0.95)))
        let glow = still ? 1 : over - ramp(t, 2.3, 2.6)
        c.stroke(Path(roundedRect: box, cornerRadius: 10), with: .color(ink.opacity(0.14)), lineWidth: 1)
        if glow > 0 { faded(glow) { $0.c.stroke(Path(roundedRect: box, cornerRadius: 10), with: .color($0.palette.accent), lineWidth: 2) } }
        faded(1 - gone) { $0.lines(CGRect(x: 121, y: 127, width: 126, height: 22), widths: [1, 0.72]) }
        let press = tap(at: sent), dot = CGRect(x: 257, y: 129, width: 18, height: 18).insetBy(dx: press, dy: press)
        c.fill(Path(ellipseIn: dot), with: accent)
        symbol("arrow.up", CGPoint(x: dot.midX, y: dot.midY), size: 9, .white)

        // The photo: on the desktop, in the hand, then in the message.
        let home = CGPoint(x: 52, y: 72), target = CGPoint(x: 160, y: 132), carry = ramp(t, 1.0, 2.0), at = mix(home, target, carry)
        faded(t < 1 ? 1 : 0.35) { d in
            d.picture(CGRect(x: home.x - 23, y: home.y - 30, width: 46, height: 60), corner: 4, framed: true)
            d.write("Your photo", at: CGPoint(x: home.x, y: home.y + 40), size: 9.5, weight: .semibold, d.ink.opacity(0.85))
        }
        if landed > 0 { faded(landed) { $0.picture(CGRect(x: 120, y: 97, width: 22, height: 27), corner: 4) } }
        if t > 1, t < 2.3 {
            faded(1 - ramp(t, 2.1, 2.3)) { $0.picture(CGRect(x: at.x - 21, y: at.y - 27, width: 42, height: 54), corner: 4, framed: true) }
        }
        let grip = CGPoint(x: 8, y: 10)
        let hand = t < 1 ? mix(CGPoint(x: 84, y: 146), home, ramp(t, 0.35, 0.85)) : t < 2.4 ? at : mix(target, CGPoint(x: 260, y: 130), ramp(t, 2.6, 3.15))
        cursor(CGPoint(x: hand.x + grip.x, y: hand.y + grip.y), down: (t > 0.9 && t < 2.1) || press > 0.2)
    }

    // MARK: Pieces

    func wallpaper() {
        let all = CGRect(origin: .zero, size: DemoScene.size)
        c.fill(Path(all), with: .color(dark ? Color(white: 0.13) : Color(white: 0.97)))
        c.fill(Path(all), with: .linearGradient(Gradient(colors: [Palette.color(palette.second).opacity(dark ? 0.2 : 0.55), Palette.color(palette.glow).opacity(dark ? 0.4 : 0.6)]),
                                               startPoint: CGPoint(x: 220, y: 0), endPoint: CGPoint(x: 80, y: 170)))
        c.fill(Path(CGRect(x: 0, y: 0, width: 300, height: 11)), with: .color((dark ? Color.black : .white).opacity(0.4)))
        for (x, w) in [(8.0, 6.0), (20, 18), (43, 12), (60, 14), (252, 8), (265, 8), (278, 14)] {
            c.fill(Path(roundedRect: CGRect(x: x, y: 4, width: w, height: 3), cornerRadius: 1.5), with: .color(ink.opacity(0.4)))
        }
    }

    func window(_ r: CGRect) {
        let p = Path(roundedRect: r, cornerRadius: 9)
        lifted { $0.fill(p, with: .color(paper)) }
        c.stroke(p, with: .color(ink.opacity(0.14)), lineWidth: 0.75)
        for (i, color) in [Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)].enumerated() {
            c.fill(Path(ellipseIn: CGRect(x: r.minX + 8 + Double(i) * 8, y: r.minY + 7, width: 5, height: 5)), with: .color(color))
        }
    }

    /// Stand-ins for writing. `grow` fills them in from the top, like an answer arriving.
    func lines(_ r: CGRect, widths: [Double], grow: Double = 1) {
        for (i, w) in widths.enumerated() {
            let y = r.minY + Double(i) * 11, part = min(1, max(0, grow * Double(widths.count) - Double(i)))
            guard part > 0, y + 5 <= r.maxY else { continue }
            c.fill(Path(roundedRect: CGRect(x: r.minX, y: y, width: max(5, r.width * w * part), height: 5), cornerRadius: 2.5), with: .color(ink.opacity(dark ? 0.28 : 0.17)))
        }
    }

    func said(_ s: String, right: Double, y: Double, shown: Double) {
        faded(shown) { d in
            let text = d.c.resolve(Text(s).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white)), size = text.measure(in: DemoScene.size)
            let r = CGRect(x: right - size.width - 16, y: y - 9, width: size.width + 16, height: 18)
            d.c.fill(Path(roundedRect: r, cornerRadius: 9), with: d.accent)
            d.c.draw(text, at: CGPoint(x: r.midX, y: r.midY))
        }
    }

    func dots(_ p: CGPoint, _ color: Color) {
        for i in 0..<3 {
            let beat = still ? 0.6 : 0.5 + 0.5 * sin(t * 7 - Double(i) * 0.9)
            c.fill(Path(ellipseIn: CGRect(x: p.x + Double(i) * 9 - 11, y: p.y - 2.5, width: 5, height: 5)), with: .color(color.opacity(0.3 + 0.55 * beat)))
        }
    }

    /// A snapshot of the pet, sitting on grass.
    func picture(_ r: CGRect, corner: Double, framed: Bool = false) {
        let p = Path(roundedRect: r, cornerRadius: corner)
        if framed { lifted { $0.fill(Path(roundedRect: r.insetBy(dx: -3, dy: -3), cornerRadius: corner + 2), with: .color(.white)) } }
        var inner = c
        inner.clip(to: p)
        inner.fill(Path(r), with: .color(Color(red: 0.72, green: 0.87, blue: 0.96)))
        inner.fill(Path(CGRect(x: r.minX, y: r.midY + r.height * 0.18, width: r.width, height: r.height)), with: .color(Color(red: 0.55, green: 0.74, blue: 0.45)))
        let h = r.height * 0.86, w = h * 192 / 208
        inner.draw(art(sprites.frame(.idle, 0)), in: CGRect(x: r.midX - w / 2, y: r.maxY - h - r.height * 0.04, width: w, height: h))
    }

    func tile(_ icon: String, _ r: CGRect) {
        c.fill(Path(roundedRect: r, cornerRadius: r.width * 0.3), with: accent)
        symbol(icon, CGPoint(x: r.midX, y: r.midY), size: r.width * 0.46, .white)
    }

    func symbol(_ name: String, _ p: CGPoint, size: Double, _ color: Color) {
        c.draw(Text(Image(systemName: name)).font(.system(size: size, weight: .bold)).foregroundStyle(color), at: p)
    }

    func write(_ s: String, at p: CGPoint, size: Double, weight: Font.Weight, _ color: Color, anchor: UnitPoint = .center) {
        c.draw(Text(s).font(.system(size: size, weight: weight)).foregroundStyle(color), at: p, anchor: anchor)
    }

    private func art(_ i: CGImage) -> Image { Image(decorative: i, scale: 1).interpolation(.high) }
    func length(_ a: Anim) -> Double { Double(sprites.count(a)) * sprites.pace(a) }

    /// Your pet, standing on the spot. Without a start it just sits, blinking now and then.
    func pet(_ a: Anim, since: Double?, x: Double, feet: Double = 148) {
        let h = 60.0, w = h * 192 / 208
        let i = since.map { Int((t - $0) / sprites.pace(a)) } ?? { let k = Int((t.truncatingRemainder(dividingBy: 2.4) - 1.2) / sprites.pace(.idle)); return still || k < 0 || k >= sprites.count(.idle) ? 0 : k }()
        var soft = c
        soft.addFilter(.blur(radius: 1.5))
        soft.fill(Path(ellipseIn: CGRect(x: x - 15, y: feet - 2.5, width: 30, height: 5)), with: .color(.black.opacity(0.28)))
        c.draw(art(sprites.frame(a, max(0, i))), in: CGRect(x: x - w / 2, y: feet - h * 0.97, width: w, height: h))
    }

    func arrow(from: Double, to: Double, y: Double) {
        var p = Path()
        p.move(to: CGPoint(x: from, y: y)); p.addQuadCurve(to: CGPoint(x: to, y: y), control: CGPoint(x: (from + to) / 2, y: y - 14))
        p.move(to: CGPoint(x: to - 8, y: y - 1)); p.addLine(to: CGPoint(x: to, y: y)); p.addLine(to: CGPoint(x: to - 1, y: y - 8))
        c.stroke(p, with: .color(palette.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }

    /// How far a click at that moment pushes a button in.
    func tap(at when: Double) -> Double { still ? 0 : ramp(t, when - 0.12, when) * (1 - ramp(t, when + 0.05, when + 0.2)) }

    func cursor(_ p: CGPoint, down: Bool) {
        if still { return }
        if down { c.fill(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)), with: .color(palette.accent.opacity(0.3))) }
        var a = Path()
        let k = down ? 0.92 : 1.0
        for (i, q) in [(0.0, 0.0), (0, 15), (3.5, 11.8), (6, 17.5), (8.6, 16.3), (6.2, 10.9), (11, 10.6)].enumerated() {
            let at = CGPoint(x: p.x + q.0 * k, y: p.y + q.1 * k)
            if i == 0 { a.move(to: at) } else { a.addLine(to: at) }
        }
        a.closeSubpath()
        lifted { $0.stroke(a, with: .color(.white), style: StrokeStyle(lineWidth: 2.4, lineJoin: .round)) }
        c.fill(a, with: .color(.black))
    }

    func lifted(_ draw: (inout GraphicsContext) -> Void) {
        var up = c
        up.addFilter(.shadow(color: .black.opacity(dark ? 0.45 : 0.22), radius: 4, y: 2))
        draw(&up)
    }
    func faded(_ k: Double, _ draw: (inout Drawing) -> Void) {
        guard k > 0 else { return }
        c.drawLayer { layer in
            var d = self
            layer.opacity = min(1, k)
            d.c = layer
            draw(&d)
        }
    }
    func inside(_ r: CGRect, _ draw: (Drawing) -> Void) {
        var d = self
        d.c.clip(to: Path(roundedRect: r, cornerRadius: 9))
        draw(d)
    }
}
