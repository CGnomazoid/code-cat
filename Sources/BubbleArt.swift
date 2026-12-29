import AppKit
import SwiftUI

/// Draws her thought and speech bubbles in the cat's own style: warm cream, a dark brown outline and small pixel steps.
/// Everything is worked out on one coarse grid and scaled up without smoothing, so a bubble of any size keeps the same pixels.
enum BubbleArt {
    /// Points per square. A whole number, so squares line up with the screen's pixels on any display.
    static let cell = 2.0

    enum Kind: Equatable {
        /// A cloud with two dots that lead to her head, which is on `side` of it. `at` is how far along that side.
        case thought(CGRect, side: Edge, at: CGFloat)
        /// A box with a tail that points at her.
        case speech(CGRect, side: Edge, at: CGFloat)
    }

    struct Look: Equatable {
        let line: UInt32
        /// One color, or several from the top left corner to the bottom right.
        let fill: [UInt32]
        let shade, shine: Tone
        /// Colors for what's written inside. Each has a contrast of at least 4.5 to 1 with the fill, everywhere.
        let ink, softInk, warning: UInt32
        /// A color of its own, or the fill mixed with a little of another one.
        enum Tone: Equatable { case flat(UInt32), mix(UInt32, Double) }

        /// The original cream.
        static let light = Look(line: 0x3E2018, fill: [0xFBF0E3], shade: .flat(0xEFD9C5), shine: .flat(0xFBF0E3), ink: 0x3E2018, softInk: 0x7A5546, warning: 0xA62F1C)
        static let dark = Look(line: 0x24110C, fill: [0x55372C], shade: .flat(0x432A21), shine: .flat(0x6E4A3B), ink: 0xFBF0E3, softInk: 0xD9BFAE, warning: 0xFFBCA8)
    }

    static func ns(_ c: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: 1)
    }

    /// How far a tail reaches out of its box.
    static let tail = 12.0

    /// The picture for a window of this size, one pixel for each square.
    static func draw(_ kind: Kind, size: CGSize, look: Look) -> CGImage? {
        let w = Int((size.width / cell).rounded(.up)), h = Int((size.height / cell).rounded(.up))
        guard w > 0, h > 0 else { return nil }
        let inside: (Double, Double) -> Bool
        switch kind {
        case .thought(let r, let side, let at): inside = cloud(grid(r), side, Double(at / cell).rounded())
        case .speech(let r, let side, let at): inside = box(grid(r), side, Double(at / cell).rounded())
        }
        // Two empty squares all round, so nothing below has to check for the edge.
        let row = w + 4
        var full = [Bool](repeating: false, count: row * (h + 4))
        for y in 0..<h { for x in 0..<w { full[(y + 2) * row + x + 2] = inside(Double(x) + 0.5, Double(y) + 0.5) } }
        func isInner(_ i: Int) -> Bool { full[i] && full[i - 1] && full[i + 1] && full[i - row] && full[i + row] }

        var px = [UInt32](repeating: 0, count: w * h)
        func opaque(_ c: UInt32) -> UInt32 { (c << 8 | 255).bigEndian }
        let line = opaque(look.line)
        // One set of colors for each diagonal, worked out once.
        let last = look.fill.count == 1 ? 0 : w + h - 2
        let bands = (0...max(0, last)).map { i -> (fill: UInt32, shade: UInt32, shine: UInt32) in
            let c = BubbleStyle.color(look.fill, at: last == 0 ? 0 : Double(i) / Double(last))
            func tone(_ t: Look.Tone) -> UInt32 { switch t { case .flat(let f): f; case .mix(let other, let much): BubbleStyle.mix(c, other, much) } }
            return (opaque(c), opaque(tone(look.shade)), opaque(tone(look.shine)))
        }
        for y in 0..<h {
            for x in 0..<w {
                let i = (y + 2) * row + x + 2
                guard full[i] else { continue }
                // The outline, a soft shade along the bottom, some light along the top, and the fill.
                let band = bands[last == 0 ? 0 : x + y]
                px[y * w + x] = !isInner(i) ? line : !isInner(i + row) || !isInner(i + 2 * row) ? band.shade : !isInner(i - row) ? band.shine : band.fill
            }
        }
        return px.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }

    private static func grid(_ r: CGRect) -> CGRect {
        let x = (r.minX / cell).rounded(), y = (r.minY / cell).rounded()
        return CGRect(x: x, y: y, width: (r.maxX / cell).rounded() - x, height: (r.maxY / cell).rounded() - y)
    }

    private static func rounded(_ r: CGRect, _ radius: Double, _ x: Double, _ y: Double) -> Bool {
        guard x > r.minX, x < r.maxX, y > r.minY, y < r.maxY else { return false }
        let dx = max(r.minX + radius - x, x - r.maxX + radius, 0), dy = max(r.minY + radius - y, y - r.maxY + radius, 0)
        return hypot(dx, dy) <= radius
    }

    /// Puffs sit along the edge of a rounded box; `r` is the space they reach to.
    private static func cloud(_ r: CGRect, _ side: Edge, _ at: Double) -> (Double, Double) -> Bool {
        let rise = 4.0, body = r.insetBy(dx: rise, dy: rise)
        // Each puff is half an oval over its share of an edge, in whole squares, with a little notch between it and the next.
        struct Puff { let from, to: Double }
        func puffs(from: Double, to: Double, wide: Double) -> [Puff] {
            let n = max(1, Int(((to - from) / wide).rounded())), edge = (0...n).map { (from + (to - from) * Double($0) / Double(n)).rounded() }
            return (0..<n).map { Puff(from: edge[$0], to: edge[$0 + 1]) }
        }
        /// `along` runs along the edge and `out` away from it.
        func covers(_ all: [Puff], _ along: Double, _ out: Double) -> Bool {
            out > -4 && all.contains { p in
                let u = (2 * along - p.from - p.to) / (p.to - p.from)
                return abs(u) < 1 && out < rise * sqrt(1 - u * u)
            }
        }
        let top = puffs(from: body.minX, to: body.maxX, wide: 17), bottom = puffs(from: body.minX, to: body.maxX, wide: 21)
        let ends = puffs(from: body.minY, to: body.maxY, wide: 13)
        // A larger dot, then a smaller one nearer her head.
        let dots: [(x: Double, y: Double, r: Double)] = switch side {
        case .bottom: [(at + 0.5, r.maxY + 4.5, 3.6), (at + 0.5, r.maxY + 11.5, 2.3)]
        case .top: [(at + 0.5, r.minY - 4.5, 3.6), (at + 0.5, r.minY - 11.5, 2.3)]
        case .leading: [(r.minX - 4.5, at - 1.5, 3.6), (r.minX - 11.5, at + 0.5, 2.3)]
        case .trailing: [(r.maxX + 4.5, at - 1.5, 3.6), (r.maxX + 11.5, at + 0.5, 2.3)]
        }
        return { x, y in
            rounded(body, 3, x, y) || dots.contains { hypot(x - $0.x, y - $0.y) <= $0.r }
                || covers(top, x, body.minY - y) || covers(bottom, x, y - body.maxY) || covers(ends, y, body.minX - x) || covers(ends, y, x - body.maxX)
        }
    }

    private static func box(_ r: CGRect, _ side: Edge, _ at: Double) -> (Double, Double) -> Bool {
        let long = tail / cell
        return { x, y in
            if rounded(r, 7, x, y) { return true }
            // `out` is how far from the box, `off` how far from the tail's middle. It narrows to a blunt tip.
            let (out, off) = switch side {
            case .bottom: (y - r.maxY, x - at)
            case .top: (r.minY - y, x - at)
            case .leading: (r.minX - x, y - at)
            case .trailing: (x - r.maxX, y - at)
            }
            return out > -2 && out < long && abs(off) <= (long - out) * 0.85 + 0.6
        }
    }
}

/// The art for one bubble, filling its window behind the words.
struct BubbleArtView: View {
    let kind: BubbleArt.Kind
    /// The one picked in Settings, unless it's a sample of another.
    var style: BubbleStyle?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let look = (style ?? BubblePaint.shared.style).look(dark: scheme == .dark)
        Canvas { c, size in
            guard let i = BubbleArt.draw(kind, size: size, look: look) else { return }
            c.draw(Image(decorative: i, scale: 1).interpolation(.none), in: CGRect(x: 0, y: 0, width: CGFloat(i.width) * BubbleArt.cell, height: CGFloat(i.height) * BubbleArt.cell))
        }
        .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
        .accessibilityHidden(true)
    }
}

/// Three square dots that hop in turn while she's waiting for an answer.
struct PixelDots: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = Palette.color(BubblePaint.shared.style.look(dark: scheme == .dark).softInk)
        TimelineView(.periodic(from: .now, by: 0.16)) { time in
            let step = Int(time.date.timeIntervalSinceReferenceDate / 0.16) % 6
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in
                    Rectangle().fill(ink).frame(width: 6, height: 6)
                        .opacity(still ? (step / 2 == i ? 1 : 0.4) : 1)
                        .offset(y: still || step != i ? 0 : -4)
                }
            }
        }
        .accessibilityElement(children: .ignore)
    }
}
