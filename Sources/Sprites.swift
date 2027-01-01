import Accelerate
import AppKit

/// Rows of a pet sheet, top to bottom. The sheet is 8 columns of 192x208 cells.
/// Rows 9 and 10, when present, are sixteen gaze directions clockwise from straight up.
/// Full sheets add four rows of turns, three rows for grooming, yawning and sleep, and one for being carried.
/// Sheets with 12 rows are the first 11 and the carried one. The five pets that come with the app are like that.
/// ChatGPT's version 3 sheets have 17 rows: four frames per animation, a neutral gaze pose in row 0
/// column 6, and six more running directions at the end, which aren't used here.
enum Anim: Int, CaseIterable {
    case idle, runRight, runLeft, wave, jump, sad, waiting, paw, curious
    var frameTime: Double { [0.11, 0.08, 0.08, 0.15, 0.10, 0.15, 0.16, 0.16, 0.17][rawValue] }
}

struct PetProblem: LocalizedError { let errorDescription: String? }

/// One pet's artwork: Astra's, or any ChatGPT-style pet sheet.
final class Sprites {
    static let cell = CGSize(width: 192, height: 208)
    var name: String
    private var frames: [[CGImage]] = []
    private var counts: [Int] = []
    private var petting: [[CGImage]] = []
    private var turns: [[CGImage?]] = []
    private var moments: [[CGImage]] = []   // rows: licking a paw, yawning, going to sleep, chin and back strokes

    /// Hanging by the scruff, without the hand: lifted, six that loop, reaching for the floor. Empty for pets made before this row.
    private(set) var carried: [CGImage] = []
    /// The hand that holds her there, on a cell of its own, pinching at `scruff`.
    private(set) lazy var grip = Self.grip(hand)
    /// The back of the neck in every carried frame, from the cell's top left.
    static let scruff = CGPoint(x: 96, y: 90)

    private var neutral: CGImage?   // facing you, drawn to match the gaze poses

    private(set) var hasGaze = false
    private var isVersion3: Bool { frames.count == 17 }
    /// Seconds per frame. Version 3 has half the frames, so each stays up longer.
    func pace(_ a: Anim) -> Double { a.frameTime * (isVersion3 ? 1.6 : 1) }
    var hasPettingArt: Bool { !petting.isEmpty }
    private(set) var hand = Hand.drawn
    /// Every picture with the hand in it, in the order of hand-mask.png.
    var handFrames: [CGImage] { petting.flatMap { $0 } + (hasMorePetting ? moments[3] : []) }
    var hasMorePetting: Bool { moments.count == 4 }

    static func astra() throws -> Sprites {
        guard let main = Bundle.main.url(forResource: "spritesheet", withExtension: "png"),
              let pets = Bundle.main.url(forResource: "petting", withExtension: "png") else {
            throw PetProblem(errorDescription: "Astra's artwork is missing from the app")
        }
        let s = try Sprites(sheet: main, name: PetShelf.firstName)
        s.petting = try Self.cut(pets, rows: [4]).cells
        if let t = Bundle.main.url(forResource: "turns", withExtension: "png") {
            let (cells, filled) = try Self.cut(t, rows: [4])
            s.turns = zip(cells, filled).map { row, has in zip(row, has).map { $1 ? $0 : nil } }
        }
        if let m = Bundle.main.url(forResource: "moments", withExtension: "png") { s.moments = try Self.cut(m, rows: [4]).cells }
        if let c = Bundle.main.url(forResource: "carried", withExtension: "png") { s.carried = try Self.cut(c, rows: [1]).cells[0] }
        return s
    }

    /// Changes the hand's skin tone. Done from the files each time, so it never builds up.
    func paint(_ h: Hand) {
        guard h != hand else { return }
        guard hasPettingArt else { hand = h; grip = Self.grip(h); return } // any pet can be picked up
        guard let pets = Bundle.main.url(forResource: "petting", withExtension: "png"), let p = try? Self.cut(pets, rows: [4], paint: { h.paint($0) }).cells else { return }
        if hasMorePetting { // only its last row has the hand
            guard let u = Bundle.main.url(forResource: "moments", withExtension: "png"), let m = try? Self.cut(u, rows: [4], paint: { h.paint($0, shift: 208) }).cells else { return }
            moments[3] = m[3]
        }
        petting = p; hand = h; grip = Self.grip(h)
    }

    private static func grip(_ h: Hand) -> CGImage? {
        guard let u = Bundle.main.url(forResource: "scruff-hand", withExtension: "png"), let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let i = CGImageSourceCreateImageAtIndex(s, 0, nil),
              let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        h.paint(c, handOnly: true)
        round(c)
        return c.makeImage()
    }

    /// The same pet with only the original animations and gaze poses.
    func plain() -> Sprites {
        let s = Sprites(name: name)
        s.frames = frames
        s.counts = counts
        s.hasGaze = hasGaze
        return s
    }
    private init(name: String) { self.name = name }

    convenience init(sheet: URL, name: String) throws {
        guard let d = try? Data(contentsOf: sheet) else { throw PetProblem(errorDescription: "That file isn't an image") }
        try self.init(picture: d, name: name)
    }

    init(picture: Data, name: String) throws {
        self.name = name
        let (cells, filled) = try Self.cut(CGImageSourceCreateWithData(picture as CFData, nil), rows: [19, 18, 17, 12, 11, 9])
        frames = cells
        hasGaze = cells.count >= 11 && filled[9...10].joined().allSatisfy { $0 }
        // Rows can be shorter than eight frames; the rest of the row is empty.
        counts = filled.map { ($0.lastIndex(of: true) ?? -1) + 1 }
        if frames.count >= 18 {
            turns = (11...14).map { row in
                zip(cells[row], filled[row]).map { $1 ? $0 : nil }
            }
            if filled[15...17].joined().allSatisfy({ $0 }) {
                moments = Array(cells[15...17])
            }
        }
        if [12, 19].contains(frames.count), filled[frames.count - 1].allSatisfy({ $0 }) { carried = cells[frames.count - 1] }
        if isVersion3 {
            counts = filled.map { ($0.prefix(4).lastIndex(of: true) ?? -1) + 1 }
            if filled[0][6] { neutral = cells[0][6] }
        }
        guard counts[0] > 0 else { throw PetProblem(errorDescription: "The first row, sitting idle, is empty") }
    }

    /// Cuts a sheet into cells, resizing it first if it was saved at another size.
    private static func cut(_ url: URL, rows: [Int], paint: (CGContext) -> Void = { _ in }) throws -> (cells: [[CGImage]], filled: [[Bool]]) {
        try cut(CGImageSourceCreateWithURL(url as CFURL, nil), rows: rows, paint: paint)
    }
    private static func cut(_ source: CGImageSource?, rows options: [Int], paint: (CGContext) -> Void = { _ in }) throws -> (cells: [[CGImage]], filled: [[Bool]]) {
        guard let src = source,
              let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw PetProblem(errorDescription: "That file isn't an image") }
        let shape = Double(raw.height) / Double(raw.width)
        guard raw.width >= 768, raw.width <= 8192,
              let rows = options.first(where: { abs(shape / (Double($0) * 208 / 1536) - 1) < 0.01 }) else {
            throw PetProblem(errorDescription: "This picture is the wrong shape. A full pet sheet is 1536 × 3952 pixels, and this is \(raw.width) × \(raw.height).")
        }
        let w = 1536, h = rows * 208
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PetProblem(errorDescription: "Not enough memory to open that image")
        }
        c.interpolationQuality = .high
        c.draw(raw, in: CGRect(x: 0, y: 0, width: w, height: h))
        paint(c)
        round(c)
        guard let sheet = c.makeImage(), let px = c.data?.assumingMemoryBound(to: UInt8.self) else {
            throw PetProblem(errorDescription: "Couldn't read that image")
        }
        var cells: [[CGImage]] = [], filled: [[Bool]] = [], solid = 0
        for r in 0..<rows {
            var line: [CGImage] = [], has: [Bool] = []
            for col in 0..<8 {
                var n = 0
                for y in stride(from: r * 208, to: (r + 1) * 208, by: 4) {
                    for x in stride(from: col * 192, to: (col + 1) * 192, by: 4) where px[(y * w + x) * 4 + 3] > 20 { n += 1 }
                }
                solid += n
                has.append(n > 20)
                line.append(sheet.cropping(to: CGRect(x: col * 192, y: r * 208, width: 192, height: 208))!)
            }
            cells.append(line); filled.append(has)
        }
        guard Double(solid) < 0.8 * Double(rows * 8 * 48 * 52) else { throw PetProblem(errorDescription: "The background needs to be transparent") }
        return (cells, filled)
    }

    /// Darkens each pose slightly along its edges, more at the lower right, so it looks rounded.
    /// Done once here, so it costs nothing while she moves.
    private static func round(_ c: CGContext) {
        guard let px = c.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let w = c.width, h = c.height, row = c.bytesPerRow
        var alpha = [UInt8](repeating: 0, count: w * h), soft = alpha
        for y in 0..<h { for x in 0..<w { alpha[y * w + x] = px[y * row + x * 4 + 3] } }
        let ok = alpha.withUnsafeMutableBytes { a in
            soft.withUnsafeMutableBytes { s in
                var from = vImage_Buffer(data: a.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w)
                var to = vImage_Buffer(data: s.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w)
                return vImageTentConvolve_Planar8(&from, &to, nil, 0, 0, 19, 19, 0, vImage_Flags(kvImageEdgeExtend))
            }
        }
        guard ok == kvImageNoError else { return }
        for y in 0..<h {
            for x in 0..<w where alpha[y * w + x] > 0 {
                let near = 255 - Int(soft[min(y + 3, h - 1) * w + min(x + 2, w - 1)])
                let i = y * row + x * 4, keep = 255 - near * 45 / 100
                for k in 0..<3 { px[i + k] = UInt8(Int(px[i + k]) * keep / 255) }
            }
        }
    }

    /// Where the head is while sitting, as shares of the picture's width and height from its bottom left. The rest is empty.
    lazy var head: CGRect = Self.head(in: frame(.idle, 0))

    static func head(in picture: CGImage) -> CGRect {
        let w = 96, h = 104, usual = CGRect(x: 0.2, y: 0.5, width: 0.6, height: 0.4)
        var a = [UInt8](repeating: 0, count: w * h)
        let drawn = a.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            c.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        let rows = (0..<h).filter { y in (0..<w).contains { a[y * w + $0] > 100 } } // from the top
        guard drawn, let top = rows.first, let last = rows.last, last - top > 10 else { return usual }
        let chin = top + (last - top) * 45 / 100
        let columns = (0..<w).filter { x in (top...chin).contains { a[$0 * w + x] > 100 } }
        guard let l = columns.first, let r = columns.last else { return usual }
        return CGRect(x: Double(l) / Double(w), y: Double(h - chin) / Double(h), width: Double(r - l + 1) / Double(w), height: Double(chin - top) / Double(h))
    }

    /// How a pet without the carried row is held: the top of its jump, a little lower, with the hand behind its head.
    private(set) lazy var hanging: (image: CGImage, at: CGPoint, drop: Double, behind: Bool) = {
        let i = frame(.jump, count(.jump) / 2), h = Self.head(in: i)
        return (i, CGPoint(x: h.minX + h.width * 0.4, y: min(h.minY + h.height * 0.55, 0.72)), 0.12, true) // low enough for the whole hand to fit in the window
    }()

    // MARK: Extra moments, each frame with how long it stays

    typealias Strip = [(image: CGImage, time: Double)]

    private func strip(_ row: Int, _ frames: [(Int, Double)]) -> Strip? {
        moments.isEmpty ? nil : frames.map { (moments[row][$0.0], $0.1) }
    }
    func lick(times: Int) -> Strip? {
        strip(0, [(1, 0.16), (2, 0.2)] + Array(repeating: [(3, 0.2), (4, 0.26), (5, 0.2)], count: times).joined() + [(2, 0.16), (6, 0.2)])
    }
    var yawn: Strip? { strip(1, [(1, 0.2), (2, 0.2), (3, 0.5), (4, 0.55), (5, 0.28), (6, 0.4)]) }
    var lieDown: Strip? { strip(2, [(0, 0.6), (1, 0.35), (2, 0.6), (3, 0.6)]) }
    var asleep: Strip? { strip(2, [(4, 0.9), (5, 0.5), (6, 0.8), (7, 0.5)]) }
    var pat: Strip? { hasMorePetting ? strip(3, [(4, 0.3), (5, 0.3), (6, 0.35), (7, 0.7), (6, 0.25)]) : nil }
    var getUp: Strip? { strip(2, [(3, 0.18), (2, 0.2), (1, 0.16)]) }

    /// A pet missing a row falls back to sitting.
    private func row(_ a: Anim) -> Int { counts[a.rawValue] > 0 ? a.rawValue : 0 }
    func count(_ a: Anim) -> Int { counts[row(a)] }
    func frame(_ a: Anim, _ i: Int) -> CGImage { frames[row(a)][i % count(a)] }
    func gaze(_ direction: Int) -> CGImage { frames[9 + direction / 8][direction % 8] }
    /// Frames between facing you and looking in a direction, in that order. Empty where there's no art yet.
    /// turns.png rows: a third then two thirds of the way for directions 0-7, then the same for 8-15.
    func turn(to direction: Int) -> [CGImage] {
        guard !turns.isEmpty else { return neutral.map { [$0] } ?? [] }
        let r = direction / 8 * 2
        return [turns[r][direction % 8], turns[r + 1][direction % 8]].compactMap { $0 }
    }
    var eyesClosed: CGImage { frame(.idle, min(2, count(.idle) - 1)) }

    /// Eight head angles, each with a head rub and a cheek scratch, eyes open or closed.
    func pet(_ p: Petting.Pose, eyesClosed closed: Bool, beat: Int = 0) -> CGImage {
        if p.angle.isExtra, hasMorePetting {
            let frames: [Int] = switch p.angle {
            case .chin: closed ? [1, 2, 1, 2, 3, 3] : [0]
            case .backTop: [4]
            case .backMiddle: [5]
            default: [6, 6, 7, 7]
            }
            return moments[3][frames[beat % frames.count]]
        }
        guard hasPettingArt else { return closed ? eyesClosed : frame(.idle, 0) }
        return petting[p.angle.rawValue / 2][(p.angle.rawValue % 2) * 4 + (p.onHead ? 0 : 2) + (closed ? 1 : 0)]
    }
}
