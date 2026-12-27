import AppKit

/// Rows of a pet sheet, top to bottom. The sheet is 8 columns of 192x208 cells.
/// Rows 9 and 10, when present, are sixteen gaze directions clockwise from straight up.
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
    let name: String
    private var frames: [[CGImage]] = []
    private var counts: [Int] = []
    private var petting: [[CGImage]] = []
    private var turns: [[CGImage?]] = []

    private var neutral: CGImage?   // facing you, drawn to match the gaze poses

    var hasGaze: Bool { frames.count >= 11 }
    private var isVersion3: Bool { frames.count == 17 }
    /// Seconds per frame. Version 3 has half the frames, so each stays up longer.
    func pace(_ a: Anim) -> Double { a.frameTime * (isVersion3 ? 1.6 : 1) }
    var hasPettingArt: Bool { !petting.isEmpty }

    static func astra() throws -> Sprites {
        guard let main = Bundle.main.url(forResource: "spritesheet", withExtension: "png"),
              let pets = Bundle.main.url(forResource: "petting", withExtension: "png") else {
            throw PetProblem(errorDescription: "Astra's artwork is missing from the app")
        }
        let s = try Sprites(sheet: main, name: "Astra")
        s.petting = try Self.cut(pets, rows: [4]).cells
        if let t = Bundle.main.url(forResource: "turns", withExtension: "png") {
            let (cells, filled) = try Self.cut(t, rows: [4])
            s.turns = zip(cells, filled).map { row, has in zip(row, has).map { $1 ? $0 : nil } }
        }
        return s
    }

    init(sheet: URL, name: String) throws {
        self.name = name
        let (cells, filled) = try Self.cut(sheet, rows: [17, 11, 9])
        frames = cells
        // Rows can be shorter than eight frames; the rest of the row is empty.
        counts = filled.map { ($0.lastIndex(of: true) ?? -1) + 1 }
        if isVersion3 {
            counts = filled.map { ($0.prefix(4).lastIndex(of: true) ?? -1) + 1 }
            if filled[0][6] { neutral = cells[0][6] }
        }
        guard counts[0] > 0 else { throw PetProblem(errorDescription: "The first row, sitting idle, is empty") }
    }

    /// Cuts a sheet into cells, resizing it first if it was saved at another size.
    private static func cut(_ url: URL, rows options: [Int]) throws -> (cells: [[CGImage]], filled: [[Bool]]) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw PetProblem(errorDescription: "That file isn't an image") }
        let shape = Double(raw.height) / Double(raw.width)
        guard raw.width >= 768, raw.width <= 8192,
              let rows = options.first(where: { abs(shape / (Double($0) * 208 / 1536) - 1) < 0.01 }) else {
            throw PetProblem(errorDescription: "This picture is the wrong shape. A pet sheet is 1536 × 2288 pixels, and this is \(raw.width) × \(raw.height).")
        }
        let w = 1536, h = rows * 208
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PetProblem(errorDescription: "Not enough memory to open that image")
        }
        c.interpolationQuality = .high
        c.draw(raw, in: CGRect(x: 0, y: 0, width: w, height: h))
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
    func pet(_ p: Petting.Pose, eyesClosed closed: Bool) -> CGImage {
        guard hasPettingArt else { return closed ? eyesClosed : frame(.idle, 0) }
        return petting[p.angle.rawValue / 2][(p.angle.rawValue % 2) * 4 + (p.onHead ? 0 : 2) + (closed ? 1 : 0)]
    }
}
