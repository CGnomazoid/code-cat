import AppKit

/// An iPhone widget of the pet, made by Claude from a prompt that holds the whole widget.
/// Widgets can only load pictures from public web addresses, so people's own pets are drawn
/// with colored dots inside the widget instead, and nothing has to be uploaded.
@MainActor
struct PocketPet {
    let name: String
    let picture: CGImage        // what the guide shows
    let code: String            // widget.js
    let isPixels: Bool

    private static let most = 1900      // a widget draws up to 2,000 dots at once
    private static let colors = 24

    init?(_ s: Sprites) {
        guard let file = Bundle.main.url(forResource: "widget", withExtension: "js"),
              let template = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let short = String(s.name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(24))
        name = short.isEmpty ? "My pet" : short
        let art: String
        if s.hasPettingArt {
            // Astra's real pictures are public already.
            art = """
            const ART = "https://raw.githubusercontent.com/CGnomazoid/code-cat/main/widget/astra-";
            const SHAPE = 216 / 208;
            const picture = (shut, w, h, label) => Image(ART + (shut ? "content" : "day") + ".png", { mode: "fit", media: true, width: w, height: h, label });
            """
            picture = s.frame(.idle, 0)
            isPixels = false
        } else {
            guard let p = Self.pixels([s.frame(.idle, 0), s.eyesClosed]) else { return nil }
            art = """
            // \(p.columns) x \(p.rows) dots. Each letter is a color in INKS, a point is empty.
            const INKS = "\(p.inks.joined(separator: " "))".split(" ");
            const OPEN = "\(p.poses[0])";
            const SHUT = "\(p.poses[1])";
            const SHAPE = \(p.columns) / \(p.rows);
            const dots = rows => rows.split("/").flatMap(r => [...r].map(c => c === "." ? null : INKS[c.charCodeAt(0) - 97]));
            const picture = (shut, w, h, label) => Dots({ data: dots(shut ? SHUT : OPEN), columns: \(p.columns), gap: 0, shape: "square", width: w, height: h, label });
            """
            picture = p.preview
            isPixels = true
        }
        let quoted = (try? JSONEncoder().encode(name)).map { String(decoding: $0, as: UTF8.self) } ?? "\"My pet\""
        code = template.replacingOccurrences(of: "__ART__", with: art).replacingOccurrences(of: "\"__NAME__\"", with: quoted)
    }

    var prompt: String {
        """
        Make an iPhone Home Screen widget of my pet, \(name). Tapping it pets it, its mood and the sky change with the time of day, and a button opens a new Claude chat.

        The widget is already written. Use the widget.js below exactly as it is\(isPixels ? ", with every letter of OPEN and SHUT, because they are \(name)'s picture" : ""). Only change something if your checks ask for it. \(isPixels ? "It loads nothing from the web, so hosts is empty." : "Its only host is raw.githubusercontent.com.") Keep it private, then tell me how to add it to my Home Screen.

        ```js
        \(code)
        ```
        """
    }

    // MARK: Turning frames into dots

    private struct Pixels { var columns: Int, rows: Int, inks: [String], poses: [String], preview: CGImage }

    private static func draw(_ i: CGImage, _ w: Int, _ h: Int) -> [UInt8]? {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? px : nil
    }

    private static func pixels(_ frames: [CGImage]) -> Pixels? {
        // Both poses share one crop, so the pet doesn't jump when its eyes close.
        var box = CGRect.null
        for f in frames {
            guard let px = draw(f, f.width, f.height) else { return nil }
            for y in 0..<f.height { for x in 0..<f.width where px[(y * f.width + x) * 4 + 3] > 60 { box = box.union(CGRect(x: x, y: y, width: 1, height: 1)) } }
        }
        guard box.width > 8, box.height > 8 else { return nil }
        let rows = min(64, max(20, Int((Double(most) * box.height / box.width).squareRoot()))), columns = min(most / rows, max(12, Int(Double(rows) * box.width / box.height)))
        var small: [[UInt8]] = []
        for f in frames { guard let c = f.cropping(to: box), let px = draw(c, columns, rows) else { return nil }; small.append(px) }

        func color(_ px: [UInt8], _ i: Int) -> SIMD3<Double>? {
            let a = Double(px[i * 4 + 3])
            guard a > 110 else { return nil }
            return SIMD3(Double(px[i * 4]), Double(px[i * 4 + 1]), Double(px[i * 4 + 2])) * (255 / a)
        }
        let all = small.flatMap { px in (0..<columns * rows).compactMap { color(px, $0) } }
        guard !all.isEmpty else { return nil }
        func far(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { let d = a - b; return (d * d).sum() }
        // Start from colors that are far apart, so small bright parts such as eyes keep theirs.
        var palette = [all[0]], gaps = all.map { far($0, all[0]) }
        while palette.count < colors, let i = gaps.indices.max(by: { gaps[$0] < gaps[$1] }), gaps[i] > 30 {
            palette.append(all[i])
            for k in all.indices { gaps[k] = min(gaps[k], far(all[k], all[i])) }
        }
        func nearest(_ c: SIMD3<Double>) -> Int { palette.indices.min { far(palette[$0], c) < far(palette[$1], c) }! }
        for _ in 0..<8 {
            var sum = [SIMD3<Double>](repeating: .zero, count: palette.count), n = [Double](repeating: 0, count: palette.count)
            for c in all { let k = nearest(c); sum[k] += c; n[k] += 1 }
            for k in palette.indices where n[k] > 0 { palette[k] = sum[k] / n[k] }
        }
        let whole = palette.map { c in (0..<3).map { UInt8(min(255, max(0, c[$0].rounded()))) } }
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        let grids = small.map { px in (0..<columns * rows).map { i in color(px, i).map(nearest) } }
        let poses = grids.map { g in
            (0..<rows).map { y in String((0..<columns).map { x in g[y * columns + x].map { letters[$0] } ?? "." }) }.joined(separator: "/")
        }
        var shown = [UInt8](repeating: 0, count: columns * rows * 4)
        for (i, k) in grids[0].enumerated() { if let k { for j in 0..<3 { shown[i * 4 + j] = whole[k][j] }; shown[i * 4 + 3] = 255 } }
        guard let data = CGDataProvider(data: Data(shown) as CFData),
              let preview = CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return Pixels(columns: columns, rows: rows, inks: whole.map { String(format: "#%02X%02X%02X", $0[0], $0[1], $0[2]) }, poses: poses, preview: preview)
    }
}
