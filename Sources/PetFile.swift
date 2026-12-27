import AppKit
import Compression
import SwiftUI
import UniformTypeIdentifiers
import zlib

extension UTType {
    /// A pet to give to someone: one file, with a zip inside.
    static let codePet = UTType(exportedAs: "io.github.cgnomazoid.codepet", conformingTo: .data)
}

/// Reads and writes the zip inside a .codepet file. Everything stays in memory and only the entries asked for are
/// opened, so a file from a stranger can't put anything on the disk, point outside itself or unpack into something huge.
enum PetFile {
    static let ending = "codepet"
    static let biggest = 60_000_000          // a whole file, or one picture
    static let biggestCard = 100_000         // pet.json

    struct Entry { let method: Int, packed: Int, size: Int, crc: UInt32, at: Int }

    struct Archive {
        private let data: [UInt8]
        private(set) var entries: [String: Entry] = [:]

        init?(_ d: Data) {
            data = [UInt8](d)
            // The list of contents is at the end, behind a comment of up to 65,535 bytes.
            guard data.count >= 22, let end = stride(from: data.count - 22, through: max(0, data.count - 22 - 65_535), by: -1).first(where: { number(at: $0, 4) == 0x0605_4B50 }),
                  let count = number(at: end + 10, 2), count <= 2000, var at = number(at: end + 16, 4) else { return nil }
            for _ in 0..<count {
                guard number(at: at, 4) == 0x0201_4B50, let flags = number(at: at + 8, 2), let method = number(at: at + 10, 2), let crc = number(at: at + 16, 4),
                      let packed = number(at: at + 20, 4), let size = number(at: at + 24, 4), let n = number(at: at + 28, 2), let extra = number(at: at + 30, 2),
                      let note = number(at: at + 32, 2), let start = number(at: at + 42, 4), at + 46 + n <= data.count else { return nil }
                let name = String(decoding: data[(at + 46)..<(at + 46 + n)], as: UTF8.self)
                at += 46 + n + extra + note
                // Folders, locked entries, the Mac's own notes and anything that points elsewhere are left out.
                guard flags & 1 == 0, PetFile.isInside(name), !name.hasPrefix("__MACOSX/"), entries[name] == nil else { continue }
                entries[name] = Entry(method: method, packed: packed, size: size, crc: UInt32(crc), at: start)
            }
        }

        private func number(at i: Int, _ bytes: Int) -> Int? {
            guard i >= 0, i + bytes <= data.count else { return nil }
            return (0..<bytes).reduce(0) { $0 | Int(data[i + $1]) << (8 * $1) }
        }

        /// Nothing if it's missing, damaged or over the limit.
        func read(_ name: String, limit: Int) -> Data? {
            guard let e = entries[name], e.size > 0, e.size <= limit, number(at: e.at, 4) == 0x0403_4B50,
                  let n = number(at: e.at + 26, 2), let extra = number(at: e.at + 28, 2) else { return nil }
            let from = e.at + 30 + n + extra
            guard from + e.packed <= data.count else { return nil }
            var out: Data
            switch e.method {
            case 0:
                guard e.packed == e.size else { return nil }
                out = Data(data[from..<(from + e.size)])
            case 8:
                // The room is set beforehand, so it can't grow past what it said.
                out = Data(count: e.size)
                let got = out.withUnsafeMutableBytes { to in
                    data.withUnsafeBufferPointer { compression_decode_buffer(to.bindMemory(to: UInt8.self).baseAddress!, e.size, $0.baseAddress! + from, e.packed, nil, COMPRESSION_ZLIB) }
                }
                guard got == e.size else { return nil }
            default: return nil
            }
            return PetFile.sum(out) == e.crc ? out : nil
        }
    }

    /// A plain path that stays where it is.
    static func isInside(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.hasSuffix("/") && !path.contains("\\") && !path.contains("\0") && !path.split(separator: "/").contains("..")
    }

    static func sum(_ d: Data) -> UInt32 {
        d.withUnsafeBytes { UInt32(truncatingIfNeeded: crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count))) }
    }

    /// A plain zip. Every date is 1 January 1980 and there's no user or Mac in it. Pictures are already compressed, so nothing is squeezed again.
    static func zip(_ files: [(name: String, data: Data)]) -> Data {
        func le(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
        var out = Data(), list = Data()
        for (name, d) in files {
            let n = Array(name.utf8)
            // Version 2.0, names in UTF-8, not compressed, date, checksum, sizes, length of the name
            let shared = le(20, 2) + le(0x800, 2) + le(0, 2) + le(0, 2) + le(0x21, 2) + le(Int(sum(d)), 4) + le(d.count, 4) + le(d.count, 4) + le(n.count, 2) + le(0, 2)
            list.append(contentsOf: le(0x0201_4B50, 4) + le(20, 2) + shared + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(out.count, 4) + n)
            out.append(contentsOf: le(0x0403_4B50, 4) + shared + n)
            out.append(d)
        }
        let at = out.count
        out.append(list)
        out.append(contentsOf: le(0x0605_4B50, 4) + le(0, 4) + le(files.count, 2) + le(files.count, 2) + le(list.count, 4) + le(at, 4) + le(0, 2))
        return out
    }

    /// The kinds of picture a pet can be, told from the picture itself, not its name.
    static func kind(_ d: Data) -> String? {
        let b = [UInt8](d.prefix(12))
        if b.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        return b.count == 12 && b[0..<4].elementsEqual("RIFF".utf8) && b[8..<12].elementsEqual("WEBP".utf8) ? "webp" : nil
    }

    /// Draws the picture again as a new PNG, which leaves behind the notes apps hide in pictures, such as who made it and where.
    static func clean(_ picture: Data) throws -> Data {
        let out = NSMutableData()
        guard let src = CGImageSourceCreateWithData(picture as CFData, nil), let i = CGImageSourceCreateImageAtIndex(src, 0, nil), i.width > 0 else { throw PetProblem(errorDescription: "That file isn't an image") }
        let w = min(i.width, 1536), h = Int((Double(i.height) * Double(w) / Double(i.width)).rounded())
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PetProblem(errorDescription: "Not enough memory to open that image")
        }
        c.interpolationQuality = .high
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let again = c.makeImage(), let to = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { throw PetProblem(errorDescription: "Couldn't read that image") }
        CGImageDestinationAddImage(to, again, nil)
        guard CGImageDestinationFinalize(to) else { throw PetProblem(errorDescription: "Couldn't read that image") }
        return out as Data
    }
}

extension Pet {
    /// Someone opened pet files, or dropped them on her. One question at a time.
    func meet(_ files: [URL]) {
        arrivals += files
        guard !meeting else { return }
        meeting = true
        defer { meeting = false }
        while !arrivals.isEmpty {
            let file = arrivals.removeFirst()
            do {
                let found = try PetShelf.look(in: file)
                let card = try meetingCard(found)
                NSApp.activate()
                guard card.runModal() == .alertFirstButtonReturn else { continue }
                welcomeHome(try PetShelf.keep(found))
            } catch { complain("Can't open \(file.lastPathComponent)", error) }
        }
    }

    /// The guide, when it's open, shows new pets its own way.
    func welcomeHome(_ e: PetShelf.Entry) {
        if welcome.isOpen, let m = welcome.model { m.bring(e) } else { usePet(e) }
    }

    /// Shows the pet moving and asks before anything is saved.
    func meetingCard(_ f: PetShelf.Found) throws -> NSAlert {
        let a = NSAlert(), pet = try Sprites(picture: f.picture, name: f.name)
        a.messageText = "Add \(f.name)?"
        let thoughts = f.thoughts.map { OwnThoughts.read($0).thoughts.count } ?? 0
        a.informativeText = "\(f.name) will take \(sprites.name)'s place. You can switch back any time: right-click your pet and choose Pet."
            + (thoughts > 0 ? "\n\n\(f.name) comes with \(thoughts) thoughts of its own." : "")
        a.addButton(withTitle: "Add \(f.name)")
        a.addButton(withTitle: "Cancel")
        let v = NSHostingView(rootView: PetPreview(sprites: pet, height: 170).frame(width: 330, height: 180))
        v.frame = NSRect(x: 0, y: 0, width: 330, height: 180)
        a.accessoryView = v
        return a
    }
}
