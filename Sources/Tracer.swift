import CoreGraphics
import Foundation

/// Redraws a pet as a few hundred smooth filled shapes that fit in a short text, for the iPhone widget.
/// 1. Neighboring pixels of similar color grow into regions, each with a flat color or a gradient.
/// 2. Regions are stacked, the largest at the back, each reaching a little under the ones in front, so no gaps show.
/// 3. Their edges become smooth curves, and the points that matter least are dropped until the text is short enough.
struct Tracer {
    typealias V = SIMD2<Float>
    typealias RGB = SIMD3<Float>

    let open: String, shut: String      // shut is painted over open, or replaces it
    let shutCovers: Bool
    let error: Float                    // average squared distance from the real picture
    let width: Int, height: Int         // in units, of which there are 4 to a pixel

    static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-~")
    static let unit: Float = 4
    private static let most = 280       // shapes; a widget holds 400 parts in all
    /// An iPhone holds 400,000 letters of drawing instructions, and the widget lines up five pictures at a time.
    private static let drawn = 73_000


    // MARK: Pictures

    struct Picture {
        var w: Int, h: Int, rgb: [RGB], a: [Float]

        init?(_ i: CGImage, _ w: Int, _ h: Int) {
            var px = [UInt8](repeating: 0, count: w * h * 4)
            guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.interpolationQuality = .high
            c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            c.flush()
            self.w = w; self.h = h
            a = (0..<w * h).map { Float(px[$0 * 4 + 3]) / 255 }
            rgb = (0..<w * h).map { k in
                let a = max(Float(px[k * 4 + 3]), 1)
                return simd_min(RGB(Float(px[k * 4]), Float(px[k * 4 + 1]), Float(px[k * 4 + 2])) * (255 / a), RGB(repeating: 255))
            }
        }

        /// The picture moved by whole pixels.
        func moved(_ dx: Int, _ dy: Int) -> Picture {
            var p = self
            for y in 0..<h { for x in 0..<w {
                let sx = x - dx, sy = y - dy, k = y * w + x
                if sx >= 0, sy >= 0, sx < w, sy < h { p.rgb[k] = rgb[sy * w + sx]; p.a[k] = a[sy * w + sx] } else { p.a[k] = 0 }
            } }
            return p
        }
    }

    private static func simd_min(_ a: RGB, _ b: RGB) -> RGB { a.replacing(with: b, where: a .> b) }
    private static func far(_ a: RGB, _ b: RGB) -> Float { let d = a - b; return (d * d).sum() }

    // MARK: Regions

    /// Sums over a region's pixels, enough to fit a color that changes evenly across it.
    private struct Sums {
        var n: Float = 0, x: Float = 0, y: Float = 0, xx: Float = 0, xy: Float = 0, yy: Float = 0
        var c = RGB.zero, cx = RGB.zero, cy = RGB.zero, cc: Float = 0
        init() {}
        init(_ p: RGB, _ x: Float, _ y: Float, _ w: Float) {
            n = w; self.x = w * x; self.y = w * y; xx = w * x * x; xy = w * x * y; yy = w * y * y
            c = p * w; cx = p * (w * x); cy = p * (w * y); cc = (p * p).sum() * w
        }
        static func + (a: Sums, b: Sums) -> Sums {
            var s = a
            s.n += b.n; s.x += b.x; s.y += b.y; s.xx += b.xx; s.xy += b.xy; s.yy += b.yy
            s.c += b.c; s.cx += b.cx; s.cy += b.cy; s.cc += b.cc
            return s
        }
        /// Color at the middle, and how it changes per pixel across and down. Small regions stay flat.
        var fit: (mid: V, color: RGB, dx: RGB, dy: RGB, error: Float) {
            let m = V(x, y) / n, mean = c / n
            let k: Float = 400, a = xx - n * m.x * m.x + k, b = xy - n * m.x * m.y, d = yy - n * m.y * m.y + k
            let u = cx - c * m.x, v = cy - c * m.y, det = max(a * d - b * b, 1e-3)
            let dx = (u * d - v * b) / det, dy = (v * a - u * b) / det
            return (m, mean, dx, dy, max(0, cc - (c * mean).sum() - (dx * u).sum() - (dy * v).sum()))
        }
    }

    /// Blurred edge pixels take the color of the side they are nearer to, so they don't become regions.
    private static func crisp(_ p: Picture, _ mask: [Bool]) -> [RGB] {
        var now = p.rgb
        for _ in 0..<2 {
            let old = now
            for y in 1..<p.h - 1 { for x in 1..<p.w - 1 where mask[y * p.w + x] {
                let k = y * p.w + x, c = old[k]
                var widest: Float = 500, pick = c
                for d in [1, p.w, p.w + 1, p.w - 1] where mask[k - d] && mask[k + d] {
                    let a = old[k - d], b = old[k + d], ab = far(a, b)
                    guard ab > widest else { continue }
                    let t = ((c - a) * (b - a)).sum() / ab
                    guard t > 0.08, t < 0.92, far(c, a + (b - a) * t) < 0.06 * ab else { continue }
                    widest = ab; pick = t < 0.5 ? a : b
                }
                now[k] = pick
            } }
        }
        return now
    }

    private struct Regions { var label: [Int32]; var sums: [Sums] }     // -1 is empty

    /// Joins the two neighbors that lose least for each bit of edge saved, again and again.
    /// Returns the picture as it was at each of the given limits.
    private static func regions(_ p: Picture, _ mask: [Bool], _ weight: [Float], limits: [Float]) -> [Regions] {
        let w = p.w, h = p.h, c = crisp(p, mask)
        var up = [Int32](repeating: -1, count: w * h), sums = [Sums](repeating: Sums(), count: w * h), errors = [Float](repeating: 0, count: w * h)
        var near = [[Int32: Float]](repeating: [:], count: w * h), age = [Int32](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w where mask[y * w + x] {
            let k = y * w + x
            up[k] = Int32(k); sums[k] = Sums(c[k], Float(x), Float(y), weight[k])
            if x + 1 < w, mask[k + 1] { near[k][Int32(k + 1)] = 1; near[k + 1][Int32(k)] = 1 }
            if y + 1 < h, mask[k + w] { near[k][Int32(k + w)] = 1; near[k + w][Int32(k)] = 1 }
        } }
        struct Pair { var cost: Float, a: Int32, b: Int32, ageA: Int32, ageB: Int32 }
        var heap = Heap<Pair> { $0.cost < $1.cost }
        func add(_ a: Int32, _ b: Int32, _ edge: Float) {
            let i = Int(a), j = Int(b)
            heap.push(Pair(cost: ((sums[i] + sums[j]).fit.error - errors[i] - errors[j]) / edge, a: a, b: b, ageA: age[i], ageB: age[j]))
        }
        for k in 0..<w * h { for (j, e) in near[k] where j > k { add(Int32(k), j, e) } }
        func root(_ k: Int32) -> Int32 { var k = k; while up[Int(k)] != k { up[Int(k)] = up[Int(up[Int(k)])]; k = up[Int(k)] }; return k }
        func snapshot() -> Regions {
            var ids: [Int32: Int32] = [:], out: [Sums] = [], label = [Int32](repeating: -1, count: w * h)
            for k in 0..<w * h where mask[k] {
                let r = root(Int32(k))
                if ids[r] == nil { ids[r] = Int32(out.count); out.append(sums[Int(r)]) }
                label[k] = ids[r]!
            }
            return Regions(label: label, sums: out)
        }
        var done: [Regions] = []
        for limit in limits {
            while let top = heap.first, top.cost < limit {
                _ = heap.pop()
                let a = Int(top.a), b = Int(top.b)
                guard up[a] == top.a, up[b] == top.b, age[a] == top.ageA, age[b] == top.ageB else { continue }
                let (i, j) = near[a].count >= near[b].count ? (a, b) : (b, a)       // j joins i
                up[j] = Int32(i); sums[i] = sums[i] + sums[j]; errors[i] = sums[i].fit.error; age[i] += 1
                near[i][Int32(j)] = nil
                for (o, e) in near[j] where Int(o) != i { near[i][o, default: 0] += e; near[Int(o)][Int32(j)] = nil; near[Int(o)][Int32(i), default: 0] += e }
                near[j] = [:]
                for (o, e) in near[i] { add(Int32(i), o, e) }
            }
            done.append(snapshot())
        }
        return done
    }

    // MARK: Curves

    /// A closed edge. Its curve starts midway between two points, bends toward the next point, and so on.
    /// Two points in one place make a sharp corner.
    private final class Loop {
        var edge: [V], weight: [Float]
        var at: [V], spot: [Int]                // each point, and the edge sample it stands for
        var next: [Int], prev: [Int], alive: [Bool], count: Int, age: [Int32]

        init(_ e: [V], _ w: [Float]) {
            edge = e; weight = w
            let n = max(4, e.count / 2)
            spot = (0..<n).map { $0 * e.count / n }
            at = spot.map { e[$0] }
            next = (0..<n).map { ($0 + 1) % n }; prev = (0..<n).map { ($0 + n - 1) % n }
            alive = Array(repeating: true, count: n); age = Array(repeating: 0, count: n); count = n
        }

        /// How far the edge between two samples is from the curve through these points.
        func error(_ c: UnsafeBufferPointer<V>, from: Int, to: Int) -> Float {
            withUnsafeTemporaryAllocation(of: V.self, capacity: (c.count - 2) * 4 + 1) { line in
                var n = 0
                line[0] = (c[0] + c[1]) * 0.5; n = 1
                for i in 1..<c.count - 1 {
                    let a = (c[i - 1] + c[i]) * 0.5, b = (c[i] + c[i + 1]) * 0.5
                    for t in [Float(0.25), 0.5, 0.75] { let s = 1 - t; line[n] = a * (s * s) + c[i] * (2 * s * t) + b * (t * t); n += 1 }
                    line[n] = b; n += 1
                }
                var total: Float = 0, k = from, left = to - from
                if left < 0 { left += edge.count }
                while left >= 0 {
                    let p = edge[k]
                    var best = Float.infinity
                    for i in 1..<n {
                        let a = line[i - 1], d = line[i] - a, q = p - a, dd = (d * d).sum()
                        let t = dd > 0 ? min(1, max(0, (q * d).sum() / dd)) : 0, r = q - d * t
                        best = min(best, (r * r).sum())
                    }
                    total += best * weight[k]
                    k += 1; if k == edge.count { k = 0 }
                    left -= 1
                }
                return total
            }
        }
        func middle(_ a: Int, _ b: Int) -> Int {
            var d = spot[b] - spot[a]
            if d < 0 { d += edge.count }
            return (spot[a] + d / 2) % edge.count
        }
        /// What dropping point j costs, and where its neighbors should go then.
        func without(_ j: Int, reach: Float) -> (cost: Float, a: V, b: V)? {
            guard count > 5 else { return nil }
            let a = prev[j], b = next[j], a2 = prev[a], b2 = next[b], a3 = prev[a2], b3 = next[b2]
            let from = middle(a3, a2), to = middle(b2, b3)
            let before = [at[a3], at[a2], at[a], at[j], at[b], at[b2], at[b3]].withUnsafeBufferPointer { error($0, from: from, to: to) }
            var c = [at[a3], at[a2], at[a] + (at[j] - at[a]) * 0.25, at[b] + (at[j] - at[b]) * 0.25, at[b2], at[b3]]
            func fits() -> Bool { for i in 1..<4 { let d = c[i + 1] - c[i]; if abs(d.x) > reach || abs(d.y) > reach { return false } }; return true }
            func score() -> Float { fits() ? c.withUnsafeBufferPointer { error($0, from: from, to: to) } : .infinity }
            var best = score()
            for step in [Float(1), 0.4] {
                for _ in 0..<2 {
                    var better = false
                    for i in 2...3 {
                        for d in Self.around {
                            let was = c[i]
                            c[i] = was + d * step
                            let e = score()
                            if e < best { best = e; better = true } else { c[i] = was }
                        }
                    }
                    if !better { break }
                }
            }
            return best.isFinite ? (max(0, best - before), c[2], c[3]) : nil
        }
        static let around: [V] = [V(1, 0), V(-1, 0), V(0, 1), V(0, -1), V(0.7, 0.7), V(-0.7, 0.7), V(0.7, -0.7), V(-0.7, -0.7)]

        func drop(_ j: Int, _ a: V, _ b: V) {
            let p = prev[j], n = next[j]
            at[p] = a; at[n] = b
            next[p] = n; prev[n] = p; alive[j] = false; count -= 1
            var k = prev[prev[p]]
            for _ in 0..<6 { age[k] += 1; k = next[k] }
        }
        var order: [Int] {
            var out: [Int] = [], k = alive.firstIndex(of: true)!
            for _ in 0..<count { out.append(k); k = next[k] }
            return out
        }
    }

    private struct Shape {
        var loops: [Loop]; var kind: Int, first: RGB, last: RGB
        let seen: (RGB, RGB)        // the colors it started with; it stays near them
        init(loops: [Loop], kind: Int, first: RGB, last: RGB) { self.loops = loops; self.kind = kind; self.first = first; self.last = last; seen = (first, last) }
        var letters: Int { (kind > 0 ? 8 : 5) + loops.reduce(0) { $0 + 3 + 2 * $1.count } }
        /// About how long it is once the widget has turned it into drawing instructions.
        var drawn: Int { (kind > 0 ? 210 : 66) + loops.reduce(0) { $0 + 20 + 30 * $1.count } }
    }

    /// Edges of a soft mask at one half, with the inside always on the same hand, so holes stay holes.
    private static func edges(_ f: (Int, Int) -> Float, _ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> [[(at: V, inner: (Int, Int), outer: (Int, Int))]] {
        let w = x1 - x0 + 3
        var next: [Int: Int] = [:]
        func isIn(_ x: Int, _ y: Int) -> Bool { f(x, y) >= 0.5 }
        func id(_ x: Int, _ y: Int, _ down: Bool) -> Int { ((y - y0 + 1) * w + (x - x0 + 1)) * 2 + (down ? 1 : 0) }
        for y in y0 - 1...y1 { for x in x0 - 1...x1 {
            let c = [isIn(x, y), isIn(x + 1, y), isIn(x + 1, y + 1), isIn(x, y + 1)]
            if c[0] == c[1], c[1] == c[2], c[2] == c[3] { continue }
            let e = [id(x, y, false), id(x + 1, y, true), id(x, y + 1, false), id(x, y, true)]
            for i in 0..<4 where !c[i] && c[(i + 1) % 4] {
                var j = (i + 1) % 4
                while !(c[j] && !c[(j + 1) % 4]) { j = (j + 1) % 4 }
                next[e[i]] = e[j]
            }
        } }
        var out: [[(at: V, inner: (Int, Int), outer: (Int, Int))]] = []
        for start in next.keys.sorted() {
            guard next[start] != nil else { continue }
            var loop: [(at: V, inner: (Int, Int), outer: (Int, Int))] = [], k = start
            while let n = next.removeValue(forKey: k) {
                let x = (k / 2) % w + x0 - 1, y = (k / 2) / w + y0 - 1
                let q = k % 2 == 1 ? (x, y + 1) : (x + 1, y), a = f(x, y), b = f(q.0, q.1), t = abs(b - a) > 1e-4 ? (0.5 - a) / (b - a) : 0.5
                let p = V(Float(x) + 0.5, Float(y) + 0.5)
                loop.append((p + (k % 2 == 1 ? V(0, t) : V(t, 0)), a >= 0.5 ? (x, y) : q, a >= 0.5 ? q : (x, y)))
                k = n
            }
            out.append(loop)
        }
        return out
    }

    private static func shapes(_ r: Regions, _ p: Picture, _ mask: [Bool], _ weight: [Float], isPatch: Bool) -> [Shape] {
        let w = p.w, h = p.h, n = r.sums.count
        guard n > 0 else { return [] }
        let fits = r.sums.map(\.fit)
        func color(_ l: Int32, _ x: Int, _ y: Int) -> RGB { let f = fits[Int(l)]; return f.color + f.dx * (Float(x) - f.mid.x) + f.dy * (Float(y) - f.mid.y) }
        var box = [(x0: Int, y0: Int, x1: Int, y1: Int)](repeating: (w, h, -1, -1), count: n), pixels = [[Int]](repeating: [], count: n)
        for y in 0..<h { for x in 0..<w {
            let l = Int(r.label[y * w + x])
            guard l >= 0 else { continue }
            box[l] = (min(box[l].x0, x), min(box[l].y0, y), max(box[l].x1, x), max(box[l].y1, y)); pixels[l].append(y * w + x)
        } }
        // Each region's holes, found by flooding its box from outside.
        var filled: [[Int]] = []
        for l in 0..<n {
            let b = box[l], bw = b.x1 - b.x0 + 3, bh = b.y1 - b.y0 + 3
            var seen = [Bool](repeating: false, count: bw * bh)
            for k in pixels[l] { seen[(k / w - b.y0 + 1) * bw + k % w - b.x0 + 1] = true }
            var stack = [0]; seen[0] = true
            while let k = stack.popLast() {
                let x = k % bw, y = k / bw
                for (i, j) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where i >= 0 && j >= 0 && i < bw && j < bh && !seen[j * bw + i] { seen[j * bw + i] = true; stack.append(j * bw + i) }
            }
            filled.append(pixels[l] + seen.indices.filter { !seen[$0] }.map { ($0 / bw + b.y0 - 1) * w + $0 % bw + b.x0 - 1 }.filter { mask[$0] })
        }
        let order = (0..<n).sorted { filled[$0].count > filled[$1].count }
        var rank = [Int](repeating: 0, count: n)
        for (i, l) in order.enumerated() { rank[l] = i }
        var part = [Int8](repeating: 0, count: w * h)       // 1 its own, 2 reaching under others
        var out: [Shape] = []
        for l in order {
            var all = filled[l]
            for k in all { part[k] = Int(r.label[k]) == l ? 1 : 2 }
            func later(_ k: Int) -> Bool { r.label[k] >= 0 && rank[Int(r.label[k])] > rank[l] }
            var rim = all
            for round in 0..<4 {
                var new: [Int] = []
                for k in rim {
                    let x = k % w, y = k / w
                    for (i, j) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where i >= 0 && j >= 0 && i < w && j < h {
                        let q = j * w + i
                        guard part[q] == 0, later(q) else { continue }
                        if round > 0 {
                            guard i > 0, j > 0, i < w - 1, j < h - 1, [q + 1, q - 1, q + w, q - w].allSatisfy({ part[$0] != 0 || later($0) }) else { continue }
                        }
                        part[q] = 2; new.append(q)
                    }
                }
                all += new; rim = new
            }
            var b = (x0: w, y0: h, x1: -1, y1: -1)
            for k in all { b = (min(b.x0, k % w), min(b.y0, k / w), max(b.x1, k % w), max(b.y1, k / w)) }
            /// 1 inside, 0 outside, and the true share for pixels the edge runs through.
            func soft(_ x: Int, _ y: Int) -> Float {
                guard x >= 0, y >= 0, x < w, y < h else { return 0 }
                let k = y * w + x, isIn = part[k] != 0
                guard isIn || (x >= b.x0 - 1 && y >= b.y0 - 1 && x <= b.x1 + 1 && y <= b.y1 + 1) else { return 0 }
                var other: Int32 = -2, clear = false, widest: Float = 0
                for (i, j) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where i >= 0 && j >= 0 && i < w && j < h {
                    let q = j * w + i
                    if !mask[k] ? part[q] != 0 : !mask[q] { clear = true; continue }
                    guard mask[q], (part[q] != 0) != isIn, r.label[q] != r.label[k] else { continue }
                    let d = far(color(r.label[k], x, y), color(r.label[q], x, y))
                    if d > widest { widest = d; other = r.label[q] }
                }
                if !isPatch, clear || !mask[k] { return isIn ? max(0.501, p.a[k]) : min(0.499, mask[k] ? 0 : p.a[k]) }
                guard other >= 0, widest > 200, part[k] != 2, !(isIn && later(k)) else { return isIn ? 1 : 0 }
                let mine = color(r.label[k], x, y), theirs = color(other, x, y)
                let t = min(1, max(0, ((p.rgb[k] - theirs) * (mine - theirs)).sum() / widest))
                return isIn ? max(0.501, t) : min(0.499, 1 - t)
            }
            var loops: [Loop] = []
            for e in edges(soft, b.x0, b.y0, b.x1, b.y1) {
                var twice: Float = 0
                for i in e.indices { let p = e[i].at, q = e[(i + 1) % e.count].at; twice += p.x * q.y - q.x * p.y }
                guard abs(twice) > 3, e.count > 5 else { continue }
                let ws = e.map { s -> Float in
                    let i = s.inner.1 * w + s.inner.0, inside = s.outer.0 >= 0 && s.outer.1 >= 0 && s.outer.0 < w && s.outer.1 < h, o = s.outer.1 * w + s.outer.0
                    if !inside || !mask[o] { return isPatch ? 600 : 14000 * weight[i] }
                    if later(o) { return 200 }
                    if part[i] == 2 { return 1500 }
                    return max(150, far(color(r.label[i], s.inner.0, s.inner.1), color(r.label[o], s.outer.0, s.outer.1))) * weight[i]
                }
                loops.append(Loop(e.map(\.at), ws))
            }
            for k in all { part[k] = 0 }
            if !loops.isEmpty { let c = paint(pixels[l], p, loops); out.append(Shape(loops: loops, kind: c.kind, first: c.first, last: c.last)) }
        }
        return out
    }

    private static func code(_ c: RGB) -> String {
        String((0..<3).map { letters[Int(min(63, max(0, (c[$0] * 63 / 255).rounded())))] })
    }
    /// A flat color, or two for a gradient down, across, or along a diagonal.
    private static func paint(_ px: [Int], _ p: Picture, _ loops: [Loop]) -> (kind: Int, first: RGB, last: RGB) {
        let mean = px.reduce(RGB.zero) { $0 + p.rgb[$1] } / Float(px.count)
        guard px.count > 60 else { return (0, mean, mean) }
        var lo = V(repeating: .infinity), hi = -lo
        for l in loops { for e in l.edge { lo = V(min(lo.x, e.x), min(lo.y, e.y)); hi = V(max(hi.x, e.x), max(hi.y, e.y)) } }
        var best = (error: Float.infinity, kind: 0, first: mean, last: mean), flat: Float = 0
        for k in px { flat += far(p.rgb[k], mean) }
        for kind in 1...4 {
            let along = slope(kind, lo, hi)
            var s: Float = 0, t: Float = 0, tt: Float = 0, c = RGB.zero, ct = RGB.zero
            for k in px { let u = along(k % p.w, k / p.w), q = p.rgb[k]; s += 1; t += u; tt += u * u; c += q; ct += q * u }
            let rise = (ct - c * (t / s)) / max(tt - t * t / s, 1e-3), base = (c - rise * t) / s
            var e: Float = 0
            for k in px { e += far(p.rgb[k], base + rise * along(k % p.w, k / p.w)) }
            if e < best.error { best = (e, kind, base, base + rise) }
        }
        return best.error < flat * 0.93 && flat - best.error > 4000 ? (best.kind, best.first, best.last) : (0, mean, mean)
    }
    /// How far along a gradient a pixel is, from 0 to 1 within a box.
    private static func slope(_ kind: Int, _ lo: V, _ hi: V) -> (Int, Int) -> Float {
        let a = V(kind == 4 ? hi.x : lo.x, lo.y), b = V(kind == 1 || kind == 4 ? lo.x : hi.x, kind == 2 ? lo.y : hi.y)
        let d = b - a, dd = max((d * d).sum(), 1e-3)
        return { x, y in min(1, max(0, ((V(Float(x) + 0.5, Float(y) + 0.5) - a) * d).sum() / dd)) }
    }

    private static func text(_ shapes: [Shape]) -> String {
        func two(_ v: Int) -> String { String([letters[min(4095, max(0, v)) / 64], letters[min(4095, max(0, v)) % 64]]) }
        return shapes.map { s in
            String(letters[s.kind]) + code(s.first) + (s.kind > 0 ? code(s.last) : "") + s.loops.map { l in
                let p = l.order.map { l.at[$0] * unit }.map { (Int($0.x.rounded()), Int($0.y.rounded())) }
                return two(p[0].0) + two(p[0].1) + zip(p, p.dropFirst()).map { a, b in String([letters[b.0 - a.0 + 32], letters[b.1 - a.1 + 32]]) }.joined()
            }.joined(separator: ".")
        }.joined(separator: " ")
    }

    /// Drops the points that matter least, over all shapes, until the text fits.
    private static func shorten(_ shapes: [Shape], to limit: Int) -> Bool {
        let loops = shapes.flatMap(\.loops), reach = 31 / unit
        var length = shapes.reduce(0) { $0 + $1.letters }
        struct Drop { var cost: Float, loop: Int32, point: Int32, age: Int32, a: V, b: V }
        var heap = Heap<Drop> { $0.cost < $1.cost }
        func add(_ i: Int, _ j: Int) {
            if let d = loops[i].without(j, reach: reach - 0.6) { heap.push(Drop(cost: d.cost, loop: Int32(i), point: Int32(j), age: loops[i].age[j], a: d.a, b: d.b)) }
        }
        for i in loops.indices { for j in loops[i].at.indices { add(i, j) } }
        // A path can have 200 steps, so long edges lose points even when there's room.
        let long = shapes.map { $0.loops.reduce(0) { $0 + $1.count + 1 } }
        var owner: [Int] = [], steps = long
        for (i, s) in shapes.enumerated() { for _ in s.loops { owner.append(i) } }
        var over = steps.filter { $0 > 196 }.count, skipped: [Drop] = []
        while length > limit || over > 0 {
            guard let d = heap.pop() else { return false }
            let i = Int(d.loop), j = Int(d.point), l = loops[i]
            guard l.alive[j] else { continue }
            if d.age != l.age[j] { add(i, j); continue }
            if length <= limit, steps[owner[i]] <= 196 { skipped.append(d); continue }
            l.drop(j, d.a, d.b)
            length -= 2
            steps[owner[i]] -= 1
            if steps[owner[i]] == 196 { over -= 1 }
        }
        return true
    }

    // MARK: Matching the picture

    /// Draws shapes over each other as numbers, so every point and color can be tried against the real picture.
    private final class Fit {
        var shapes: [Shape]
        var under: [RGB], goal: [RGB]
        let w: Int, h: Int, weight: [Float]
        private let sure: [Float]       // how much a pixel says about color: see-through ones say little
        private var drops: [(cost: Float, shape: Int, loop: Int, point: Int, a: V, b: V)] = []     // point -1 is the whole shape
        private var scratch: [Float]

        init(_ s: [Shape], _ w: Int, _ h: Int, _ under: [RGB], _ goal: [RGB], _ weight: [Float], _ alpha: [Float]) {
            sure = zip(weight, alpha).map { $0 * ($1 > 0.95 ? 1 : 0.003) }
            shapes = s; self.w = w; self.h = h; self.under = under; self.goal = goal; self.weight = weight
            scratch = Array(repeating: 0, count: (w + 3) * (h + 2))
            for s in shapes { for l in s.loops { for k in l.order { l.at[k] = tidy(l.at[k]) } } }
        }
        var length: Int { shapes.reduce(0) { $0 + $1.letters } }
        private func tidy(_ p: V) -> V {
            let q = (p * unit).rounded(.toNearestOrAwayFromZero) / unit
            return V(min(Float(w), max(0, q.x)), min(Float(h), max(0, q.y)))
        }

        private struct Box { var x0: Int, y0: Int, x1: Int, y1: Int }       // the last ones are outside
        private func box(_ p: [V]) -> Box {
            var lo = p[0], hi = p[0]
            for q in p { lo = V(min(lo.x, q.x), min(lo.y, q.y)); hi = V(max(hi.x, q.x), max(hi.y, q.y)) }
            return Box(x0: Int(lo.x), y0: Int(lo.y), x1: min(w, Int(hi.x) + 1), y1: min(h, Int(hi.y) + 1))
        }

        /// Adds how much of each pixel lies to the right of a line. Around a closed line that makes its inside.
        private static func line(_ m: UnsafeMutablePointer<Float>, _ row: Int, _ b: Box, _ from: V, _ to: V, _ sign: Float) {
            if from.y == to.y { return }
            let o = V(Float(b.x0), Float(b.y0)), dir: Float = from.y < to.y ? sign : -sign
            let p = (from.y < to.y ? from : to) - o, q = (from.y < to.y ? to : from) - o
            let slope = (q.x - p.x) / (q.y - p.y)
            var x = p.x, y = Int(p.y)
            while Float(y) < q.y {
                let dy = min(Float(y + 1), q.y) - max(Float(y), p.y), next = x + slope * dy, d = dy * dir
                let l = max(0, min(x, next)), r = max(0, max(x, next)), li = Int(l), ri = Int(r.rounded(.up)), i = y * row
                if ri <= li + 1 {
                    let f = 0.5 * (l + r) - Float(li)
                    m[i + li] += d - d * f; m[i + li + 1] += d * f
                } else {
                    let s = 1 / (r - l), lf = l - Float(li), first = 0.5 * s * (1 - lf) * (1 - lf), rf = r - Float(ri) + 1, last = 0.5 * s * rf * rf
                    m[i + li] += d * first
                    if ri == li + 2 { m[i + li + 1] += d * (1 - first - last) } else {
                        let second = s * (1.5 - lf)
                        m[i + li + 1] += d * (second - first)
                        for k in li + 2..<ri - 1 { m[i + k] += d * s }
                        m[i + ri - 1] += d * (1 - second - Float(ri - li - 3) * s - last)
                    }
                    m[i + ri] += d * last
                }
                x = next; y += 1
            }
        }
        /// The curve through these points, from the middle of the first pair to the middle of the last.
        private static func curve(_ m: UnsafeMutablePointer<Float>, _ row: Int, _ b: Box, _ c: [V], _ sign: Float) {
            var was = (c[0] + c[1]) * 0.5
            for i in 1..<c.count - 1 {
                let a = (c[i - 1] + c[i]) * 0.5, e = (c[i] + c[i + 1]) * 0.5
                for t in [Float(0.25), 0.5, 0.75, 1] {
                    let s = 1 - t, p = t == 1 ? e : a * (s * s) + c[i] * (2 * s * t) + e * (t * t)
                    line(m, row, b, was, p, sign); was = p
                }
            }
        }
        /// The inside of a shape: 1, with shares at the edges.
        private func cover(_ s: Shape) -> (Box, [Float], Float) {
            let rings = s.loops.map { l in l.order.map { l.at[$0] } }
            let b = box(rings.flatMap { $0 }), row = b.x1 - b.x0 + 3, tall = b.y1 - b.y0
            var twice: Float = 0
            for i in rings[0].indices { let p = rings[0][i], q = rings[0][(i + 1) % rings[0].count]; twice += p.x * q.y - q.x * p.y }
            var m = [Float](repeating: 0, count: row * (tall + 1))
            let sign: Float = twice > 0 ? -1 : 1
            m.withUnsafeMutableBufferPointer { m in
                for r in rings { Self.curve(m.baseAddress!, row, b, [r[r.count - 1]] + r + [r[0]], sign) }
                for y in 0..<tall { var t: Float = 0; for x in 0..<row { t += m[y * row + x]; m[y * row + x] = t } }
            }
            return (b, m, sign)
        }

        /// One round from back to front: better colors, better places for points, and what each could be dropped for.
        /// Returns the finished picture.
        func sweep() -> [RGB] {
            let n = shapes.count
            drops = []
            var covers = shapes.map(cover)
            // What lies in front of each shape: its color, and how much still shows through.
            var front = [RGB](repeating: .zero, count: w * h), through = [Float](repeating: 1, count: w * h)
            var above: [([RGB], [Float])] = Array(repeating: ([], []), count: n)
            for i in shapes.indices.reversed() {
                let (b, m, _) = covers[i], s = shapes[i], row = b.x1 - b.x0 + 3, u = Tracer.slope(s.kind, V(Float(b.x0), Float(b.y0)), V(Float(b.x1), Float(b.y1)))
                var f: [RGB] = [], t: [Float] = []
                f.reserveCapacity((b.x1 - b.x0) * (b.y1 - b.y0)); t.reserveCapacity(f.capacity)
                for y in b.y0..<b.y1 { for x in b.x0..<b.x1 {
                    let k = y * w + x, a = min(1, max(0, m[(y - b.y0) * row + x - b.x0]))
                    f.append(front[k]); t.append(through[k])
                    if a > 0 { front[k] += (s.kind == 0 ? s.first : s.first + (s.last - s.first) * u(x, y)) * (a * through[k]); through[k] *= 1 - a }
                } }
                above[i] = (f, t)
            }
            var behind = under
            for i in shapes.indices {
                var (b, m, sign) = covers[i]
                let wide = b.x1 - b.x0, row = wide + 3, tall = b.y1 - b.y0, (f, t) = above[i], kind = shapes[i].kind
                let u = Tracer.slope(kind, V(Float(b.x0), Float(b.y0)), V(Float(b.x1), Float(b.y1)))
                let part: [Float] = kind == 0 ? [] : (0..<wide * tall).map { u($0 % wide + b.x0, $0 / wide + b.y0) }
                // Colors: the best ones given everything around, by least squares.
                var gg: Float = 0, gu: Float = 0, uu: Float = 0, c = RGB.zero, cu = RGB.zero, drop: Float = 0
                let pull: Float = 0.5
                for y in 0..<tall { for x in 0..<wide {
                    let j = y * wide + x, a = min(1, max(0, m[y * row + x])), g = a * t[j]
                    guard g > 0.003 else { continue }
                    let k = (y + b.y0) * w + x + b.x0, q = sure[k], v = kind == 0 ? 0 : part[j]
                    let want = goal[k] - f[j] - behind[k] * (t[j] - g)
                    gg += q * g * g * (1 - v) * (1 - v); gu += q * g * g * v * (1 - v); uu += q * g * g * v * v
                    c += want * (q * g * (1 - v)); cu += want * (q * g * v)
                } }
                let old = (shapes[i].first, shapes[i].last)
                if kind == 0 { shapes[i].first = Self.even((c + old.0 * pull) / (gg + pull), near: shapes[i].seen.0); shapes[i].last = shapes[i].first } else {
                    let k = pull + 0.02 * (gg + uu), a = gg + k, d = uu + k, det = max(a * d - gu * gu, 1e-3), p = c + old.0 * k, q = cu + old.1 * k
                    shapes[i].first = Self.even((p * d - q * gu) / det, near: shapes[i].seen.0); shapes[i].last = Self.even((q * a - p * gu) / det, near: shapes[i].seen.1)
                }
                let first = shapes[i].first, rise = shapes[i].last - first
                func color(_ j: Int) -> RGB { kind == 0 ? first : first + rise * part[j] }
                func miss(_ a: Float, _ j: Int, _ k: Int) -> Float {
                    let v = min(1, max(0, a)), e = f[j] + (color(j) * v + behind[k] * (1 - v)) * t[j] - goal[k]
                    let odd = a < 0 ? a : a > 1 ? a - 1 : 0       // folded over itself
                    return (e * e).sum() * weight[k] + odd * odd * 20000
                }
                for y in 0..<tall { for x in 0..<wide {
                    let j = y * wide + x, a = m[y * row + x]
                    if a > 0.003 { let k = (y + b.y0) * w + x + b.x0; drop += miss(0, j, k) - miss(a, j, k) }
                } }
                drops.append((drop / Float(shapes[i].letters), i, 0, -1, .zero, .zero))

                scratch.withUnsafeMutableBufferPointer { sp in
                    let s = sp.baseAddress!
                    /// What changes when one stretch of curve replaces another.
                    func change(_ old: [V], _ new: [V], keep: Bool) -> Float {
                        var z = box(old + new)
                        z.x0 = max(z.x0, b.x0); z.y0 = max(z.y0, b.y0); z.x1 = min(z.x1, b.x1); z.y1 = min(z.y1, b.y1)
                        guard z.x1 > z.x0, z.y1 > z.y0 else { return 0 }
                        let r = z.x1 - z.x0 + 3, high = z.y1 - z.y0
                        (s).update(repeating: 0, count: r * (high + 1))
                        Self.curve(s, r, z, old, -sign); Self.curve(s, r, z, new, sign)
                        var sum: Float = 0
                        for y in 0..<high {
                            var d: Float = 0
                            let at = (y + z.y0 - b.y0) * row + z.x0 - b.x0, j = (y + z.y0 - b.y0) * wide + z.x0 - b.x0, k = (y + z.y0) * w + z.x0
                            for x in 0..<z.x1 - z.x0 {
                                d += s[y * r + x]
                                if abs(d) < 1e-4 { continue }
                                if keep { m[at + x] += d } else { sum += miss(m[at + x] + d, j + x, k + x) - miss(m[at + x], j + x, k + x) }
                            }
                        }
                        return sum
                    }
                    let lo = V(Float(b.x0), Float(b.y0)), hi = V(Float(b.x1), Float(b.y1)), reach = 31 / unit
                    func isNear(_ a: V, _ b: V) -> Bool { abs(a.x - b.x) <= reach && abs(a.y - b.y) <= reach }
                    for (n, l) in shapes[i].loops.enumerated() {
                        for round in 0..<2 {
                            for j in l.order {
                                let a = l.prev[j], e = l.next[j], a2 = l.at[l.prev[a]], e2 = l.at[l.next[e]]
                                var old = [a2, l.at[a], l.at[j], l.at[e], e2], best: Float = -1
                                for step in round == 0 ? [Float(3), 1] : [Float(1)] {
                                    var pick: V?
                                    let spiky = Self.spikes(old)
                                    for d in Self.ways {
                                        let p = l.at[j] + d * (step / unit)
                                        guard p.x >= lo.x, p.y >= lo.y, p.x <= hi.x, p.y <= hi.y, isNear(p, l.at[a]), isNear(p, l.at[e]) else { continue }
                                        var new = old; new[2] = p
                                        let c = change(old, new, keep: false) + Self.spikes(new) - spiky
                                        if c < best { best = c; pick = p }
                                    }
                                    if let pick { var new = old; new[2] = pick; _ = change(old, new, keep: true); l.at[j] = pick; old = new; best = -1 }
                                }
                            }
                        }
                        guard l.count > 4 else { continue }
                        for j in l.order {
                            let a = l.prev[j], e = l.next[j], a2 = l.at[l.prev[a]], e2 = l.at[l.next[e]], a3 = l.at[l.prev[l.prev[a]]], e3 = l.at[l.next[l.next[e]]]
                            let p = l.at[a], q = l.at[j], r = l.at[e], old = [a3, a2, p, q, r, e2, e3]
                            var best = (Float.infinity, p, r)
                            for (x, y) in [(Float(0), Float(0)), (0.25, 0.25), (0.5, 0.5), (0.6, 0.1), (0.1, 0.6)] {
                                let u = tidy(p + (q - p) * x), v = tidy(r + (q - r) * y)
                                guard isNear(u, v), isNear(a2, u), isNear(v, e2) else { continue }
                                let c = change(old, [a3, a2, u, v, e2, e3], keep: false)
                                if c < best.0 { best = (c, u, v) }
                            }
                            if best.0.isFinite { drops.append((best.0 / 2, i, n, j, best.1, best.2)) }
                        }
                    }
                }
                for y in 0..<tall { for x in 0..<wide {
                    let a = min(1, max(0, m[y * row + x]))
                    if a > 0 { let k = (y + b.y0) * w + x + b.x0; behind[k] = color(y * wide + x) * a + behind[k] * (1 - a) }
                } }
                covers[i].1 = []
            }
            return behind
        }
        /// A small price for points that turn back on themselves, which would show as splinters.
        private static func spikes(_ p: [V]) -> Float {
            var sum: Float = 0
            for i in 1..<p.count - 1 {
                let a = p[i] - p[i - 1], b = p[i + 1] - p[i], n = ((a * a).sum() * (b * b).sum()).squareRoot()
                if n > 0 { let c = (a * b).sum() / n; if c < 0.2 { sum += (0.2 - c) * (0.2 - c) * spike } }
            }
            return sum
        }
        private static let spike: Float = 1500
        private static let spare = Float(900)     // what costs less than this per letter goes even when there's room
        static let ways: [V] = [V(1, 0), V(-1, 0), V(0, 1), V(0, -1), V(1, 1), V(-1, 1), V(1, -1), V(-1, -1)]
        /// The nearest color the text can say.
        private static func even(_ c: RGB, near s: RGB) -> RGB {
            RGB((0..<3).map { Float(Int(min(63, max(0, (min(s[$0] + 30, max(s[$0] - 30, c[$0])) * 63 / 255).rounded()))) * 65 >> 4) })
        }

        /// Takes out what is missed least per letter, until the text is short enough and there aren't too many shapes.
        /// `together`: the second picture is painted over the first, so both count at once.
        static func prune(_ fits: [Fit], letters limit: Int, drawn: Int, together: Bool) {
            var left = fits.reduce(0) { $0 + $1.length }, size = fits.map { $0.shapes.reduce(0) { $0 + $1.drawn } }
            let all = fits.enumerated().flatMap { f, fit in fit.drops.map { (f, $0) } }.sorted { $0.1.cost < $1.1.cost }
            var gone = fits.map { Set<Int>(minimumCapacity: $0.shapes.count) }, touched = Set<[Int]>()
            func isShort() -> Bool { left <= limit && (together ? size.reduce(0, +) : size.max()!) <= drawn }
            func count(_ f: Int) -> Int { together ? fits.indices.reduce(0) { $0 + fits[$1].shapes.count - gone[$1].count } : fits[f].shapes.count - gone[f].count }
            // Too many shapes: the least useful go first.
            for (f, d) in all where d.point < 0 && count(f) > most && d.cost.isFinite {
                gone[f].insert(d.shape)
                left -= fits[f].shapes[d.shape].letters; size[f] -= fits[f].shapes[d.shape].drawn
            }
            for (f, d) in all {
                if isShort(), d.cost > spare { break }
                if gone[f].contains(d.shape) { continue }
                let s = fits[f].shapes[d.shape]
                if d.point < 0 {
                    if fits[f].shapes.count - gone[f].count > 1, !touched.contains([f, d.shape]) { gone[f].insert(d.shape); left -= s.letters; size[f] -= s.drawn }
                    continue
                }
                let l = s.loops[d.loop]
                guard l.count > 4 else { continue }
                // Not right beside one that was just dropped: that one was measured with this one in place.
                let near = [l.prev[l.prev[d.point]], l.prev[d.point], d.point, l.next[d.point], l.next[l.next[d.point]]]
                guard l.alive[d.point], near.allSatisfy({ !touched.contains([f, d.shape, d.loop, $0]) }) else { continue }
                for k in [near[1], near[3]] { touched.insert([f, d.shape, d.loop, k]) }
                touched.insert([f, d.shape])
                l.drop(d.point, d.a, d.b)
                left -= 2; size[f] -= 30
            }
            for (f, fit) in fits.enumerated() { fit.shapes = fit.shapes.indices.filter { !gone[f].contains($0) }.map { fit.shapes[$0] } }
        }
    }

    // MARK: All of it

    /// `limit` is how many letters both poses may take together. Nil when they can't fit.
    init?(open: CGImage, shut: CGImage, limit: Int) {
        guard let a = Picture(open, open.width, open.height), var b = Picture(shut, shut.width, shut.height), a.w == b.w, a.h == b.h, a.w < 1000, a.h < 1000 else { return nil }
        let w = a.w, h = a.h
        width = w * Int(Self.unit); height = h * Int(Self.unit)
        let mask = a.a.map { $0 > 0.5 }
        // The head can move a little as the eyes close. Line it up, then see what else is different.
        var best = (score: -1, dx: 0, dy: 0)
        for dy in -6...6 { for dx in -6...6 {
            var same = 0
            for y in stride(from: 6, to: h * 6 / 10, by: 1) { for x in stride(from: 6, to: w - 6, by: 1) where mask[y * w + x] {
                let q = (y - dy) * w + x - dx
                if q >= 0, q < w * h, b.a[q] > 0.5, Self.far(a.rgb[y * w + x], b.rgb[q]) < 900 { same += 1 }
            } }
            if same * 100 > best.score * 101 || (same >= best.score && abs(dx) + abs(dy) < abs(best.dx) + abs(best.dy)) { best = (same, dx, dy) }
        } }
        let still = b
        b = b.moved(best.dx, best.dy)
        let (changed, isWhole) = Self.changes(a, b, mask)
        shutCovers = !isWhole
        if isWhole { b = still }
        // The face matters most, and the eyes are what changes between the poses.
        var weight = [Float](repeating: 1, count: w * h)
        if !isWhole {
            var sum = V.zero, n: Float = 0
            for k in changed.indices where changed[k] { sum += V(Float(k % w), Float(k / w)); n += 1 }
            if n > 0 {
                let mid = sum / n
                var spread: Float = 0
                for k in changed.indices where changed[k] { let d = V(Float(k % w), Float(k / w)) - mid; spread += (d * d).sum() }
                let r = max(100, spread / n * 1.6)
                for k in weight.indices { let d = V(Float(k % w), Float(k / w)) - mid; weight[k] = 1 + 4 * exp(-(d * d).sum() / (2 * r)) }
            }
        }
        let second = isWhole ? b.a.map { $0 > 0.5 } : changed
        let limits: [Float] = [700, 1000, 1500, 2300, 3500]
        let one = Self.regions(a, mask, weight, limits: limits), two = Self.regions(b, second, weight, limits: limits)
        // Fewer shapes or finer curves? Try a few mixes and keep the one nearest to the real picture.
        let (wide, tall) = (width, height), covers = shutCovers
        // Behind the pet goes a white brighter than any shape can be, so none tries to pass for the background.
        let sky = RGB(repeating: 340)
        let real = a.rgb.indices.map { a.rgb[$0] * a.a[$0] + sky * (1 - a.a[$0]) }, asleep = b.rgb.indices.map { b.rgb[$0] * b.a[$0] + sky * (1 - b.a[$0]) }
        let blank = [RGB](repeating: sky, count: w * h)
        var tries = [(error: Float, open: String, shut: String, plain: Float)?](repeating: nil, count: limits.count)
        tries.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: limits.count) { i in
                let s = Self.shapes(one[i], a, mask, weight, isPatch: false), t = Self.shapes(two[i], b, second, weight, isPatch: covers)
                guard !s.isEmpty, Self.shorten(s + t, to: min(limit * 16 / 10, Self.drawn * 16 / 10 / (covers ? 14 : 7))) else { return }
                let front = Fit(s, w, h, blank, real, weight, a.a), back = Fit(t, w, h, blank, asleep, weight, b.a)
                func sweep() {
                    let shown = front.sweep()
                    if covers { back.under = shown; back.goal = (0..<w * h).map { second[$0] ? asleep[$0] : shown[$0] } }
                    _ = back.sweep()
                }
                sweep()
                for more in [140, 128, 118, 110, 105, 102, 100] {
                    Fit.prune([front, back], letters: limit * more / 100, drawn: Self.drawn * more / 100, together: covers)
                    sweep()
                }
                for _ in 0..<3 { sweep() }
                guard front.length + back.length <= limit, max(front.shapes.count + (covers ? back.shapes.count : 0), back.shapes.count) <= Self.most else { return }
                let o = Self.text(front.shapes), c = Self.text(back.shapes)
                guard let i1 = Self.draw([o], wide, tall, w, h), let p1 = Picture(i1, w, h),
                      let i2 = Self.draw(covers ? [o, c] : [c], wide, tall, w, h), let p2 = Picture(i2, w, h) else { return }
                out[i] = (Self.difference(p1, a, weight) + Self.difference(p2, b, weight, only: second), o, c, Self.difference(p1, a))
            }
        }
        guard let pick = tries.compactMap({ $0 }).min(by: { $0.error < $1.error }) else { return nil }
        error = pick.plain; self.open = pick.open; self.shut = pick.shut
    }

    /// Where the eyes are, by comparing both poses. The whole pet when too much else has moved.
    private static func changes(_ a: Picture, _ b: Picture, _ mask: [Bool]) -> ([Bool], Bool) {
        let w = a.w, h = a.h
        var d = [Float](repeating: 0, count: w * h)
        // Compared with the nearest color around the same spot, so lines that only moved a little don't count.
        for y in 2..<h - 2 { for x in 2..<w - 2 where mask[y * w + x] && b.a[y * w + x] > 0.5 {
            let k = y * w + x
            var there = Float.infinity, back = Float.infinity
            for j in -2...2 { for i in -2...2 {
                let q = k + j * w + i
                if b.a[q] > 0.5 { there = min(there, far(a.rgb[k], b.rgb[q])) }
                if a.a[q] > 0.5 { back = min(back, far(b.rgb[k], a.rgb[q])) }
            } }
            d[k] = max(there, back).squareRoot()
        } }
        let on = d.map { $0 > 20 }
        var parts: [(sum: Float, px: [Int])] = [], seen = on.map { !$0 }
        for k in on.indices where !seen[k] {
            var px = [k], i = 0, sum: Float = 0
            seen[k] = true
            while i < px.count {
                let q = px[i]; i += 1; sum += d[q]
                for n in [q + 1, q - 1, q + w, q - w] where !seen[n] { seen[n] = true; px.append(n) }
            }
            if px.count > 8 { parts.append((sum, px)) }
        }
        let top = parts.map(\.sum).max() ?? 0
        var out = [Bool](repeating: false, count: w * h)
        for p in parts where p.sum > top * 0.2 { for k in p.px {
            for j in -4...4 { for i in -4...4 where i * i + j * j < 18 { let q = k + j * w + i; if q >= 0, q < w * h, mask[q], b.a[q] > 0.5 { out[q] = true } } }
        } }
        let all = mask.filter { $0 }.count, n = out.filter { $0 }.count
        let moved = mask.indices.filter { mask[$0] != (b.a[$0] > 0.5) }.count
        return n * 100 > all * 35 || moved * 100 > all * 12 ? (mask, true) : (out, false)
    }

    /// Average squared distance between two pictures, over a light background.
    static func difference(_ a: Picture, _ b: Picture, _ weight: [Float]? = nil, only: [Bool]? = nil) -> Float {
        let sky = RGB(191, 227, 245)
        var sum: Float = 0, n: Float = 0
        for k in a.a.indices where a.a[k] + b.a[k] > 0 && only?[k] != false {
            let w = weight?[k] ?? 1
            sum += w * far(a.rgb[k] * a.a[k] + sky * (1 - a.a[k]), b.rgb[k] * b.a[k] + sky * (1 - b.a[k])); n += w
        }
        return sum / max(n, 1)
    }

    /// Draws the text again the way the widget does.
    static func draw(_ layers: [String], _ wide: Int, _ tall: Int, _ w: Int, _ h: Int) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: CGFloat(w) / CGFloat(wide), y: -CGFloat(h) / CGFloat(tall))
        var value = [Character: Int]()
        for (i, l) in letters.enumerated() { value[l] = i }
        for shape in layers.flatMap({ $0.split(separator: " ") }) {
            var s = shape.compactMap { $0 == "." ? -1 : value[$0] }[...]
            func color() -> CGColor { let v = s.prefix(3).map { CGFloat($0 * 65 >> 4) / 255 }; s = s.dropFirst(3); return CGColor(colorSpace: space, components: v + [1])! }
            let kind = s.removeFirst(), first = color(), last = kind > 0 ? color() : first
            let path = CGMutablePath()
            var lo = CGPoint(x: CGFloat.infinity, y: .infinity), hi = CGPoint(x: -CGFloat.infinity, y: -.infinity)
            for l in s.split(separator: -1) {
                let l = Array(l)
                var p = [CGPoint(x: l[0] * 64 + l[1], y: l[2] * 64 + l[3])]
                for i in stride(from: 4, to: l.count - 1, by: 2) { p.append(CGPoint(x: p.last!.x + CGFloat(l[i] - 32), y: p.last!.y + CGFloat(l[i + 1] - 32))) }
                func mid(_ i: Int) -> CGPoint { let a = p[i], b = p[(i + 1) % p.count]; return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
                path.move(to: mid(p.count - 1))
                for i in p.indices { path.addQuadCurve(to: mid(i), control: p[i]) }
                for q in p { lo = CGPoint(x: min(lo.x, q.x), y: min(lo.y, q.y)); hi = CGPoint(x: max(hi.x, q.x), y: max(hi.y, q.y)) }
            }
            c.addPath(path)
            if kind == 0 { c.setFillColor(first); c.fillPath(); continue }
            c.saveGState(); c.clip()
            let from = CGPoint(x: kind == 4 ? hi.x : lo.x, y: lo.y), to = CGPoint(x: kind == 1 ? lo.x : kind == 4 ? lo.x : hi.x, y: kind == 2 ? lo.y : hi.y)
            c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [first, last] as CFArray, locations: nil)!, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        return c.makeImage()
    }

    /// Pixel art: most of its edges run straight across or straight down, also when looked at a little out of focus.
    static func isPixelArt(_ i: CGImage) -> Bool { straightness(i) > 0.42 }
    static func straightness(_ i: CGImage) -> Float {
        guard let p = Picture(i, i.width, i.height), p.w > 8, p.h > 8 else { return 0 }
        var light = p.a.indices.map { p.a[$0] * (p.rgb[$0] * RGB(0.3, 0.59, 0.11)).sum() + (1 - p.a[$0]) * 255 }
        for step in [1, p.w] {
            let sharp = light
            for k in p.w..<light.count - p.w { light[k] = (sharp[k - step] + 2 * sharp[k] + sharp[k + step]) / 4 }
        }
        var straight: Float = 0, all: Float = 0
        for y in 1..<p.h - 1 { for x in 1..<p.w - 1 {
            let k = y * p.w + x, gx = abs(light[k + 1] - light[k - 1]), gy = abs(light[k + p.w] - light[k - p.w])
            guard max(gx, gy) > 40 else { continue }
            all += 1
            if min(gx, gy) < 0.1 * max(gx, gy) { straight += 1 }
        } }
        return all > 50 ? straight / all : 0
    }
}

/// A plain binary heap.
struct Heap<T> {
    private var items: [T] = []
    private let isBefore: (T, T) -> Bool
    init(_ isBefore: @escaping (T, T) -> Bool) { self.isBefore = isBefore }
    var first: T? { items.first }
    mutating func push(_ t: T) {
        items.append(t)
        var i = items.count - 1
        while i > 0, isBefore(items[i], items[(i - 1) / 2]) { items.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 }
    }
    mutating func pop() -> T? {
        guard let top = items.first else { return nil }
        let last = items.removeLast()
        guard !items.isEmpty else { return top }
        items[0] = last
        var i = 0
        while true {
            var s = i
            for c in [2 * i + 1, 2 * i + 2] where c < items.count && isBefore(items[c], items[s]) { s = c }
            if s == i { return top }
            items.swapAt(i, s); i = s
        }
    }
}
