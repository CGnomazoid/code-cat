import AppKit

/// Finds people's own pets: ones added here, and ones ChatGPT already saved on this Mac.
enum PetShelf {
    struct Entry { let name: String; let sheet: URL }

    static var folder = URL.applicationSupportDirectory.appending(path: "Code Cat/Pets", directoryHint: .isDirectory)
    static let chatGPT = URL.homeDirectory.appending(path: ".codex/pets", directoryHint: .isDirectory)

    static let firstName = "Astra"   // the cat that comes with the app

    /// The other pets that come with the app, unpacked from pets/*.codepet into the app's Resources/Pets by build.sh.
    static var builtInFolder: URL? = Bundle.main.resourceURL?.appending(path: "Pets", directoryHint: .isDirectory)
    static let builtInOrder = ["Maple", "Sprocket", "Pinch", "Mochi", "Pip"]

    static func builtIn() -> [Entry] {
        guard let f = builtInFolder else { return [] }
        return contents(f).compactMap(package).sorted {
            (builtInOrder.firstIndex(of: $0.name) ?? .max, $0.name) < (builtInOrder.firstIndex(of: $1.name) ?? .max, $1.name)
        }
    }

    /// Every pet there is to choose, besides Astra.
    static func all() -> [Entry] { builtIn() + added() + fromChatGPT() }

    /// A path saved by a copy of the app that has since moved, such as from the disk image to Applications, points into this copy instead.
    static func current(_ path: String) -> String {
        guard let f = builtInFolder, !FileManager.default.fileExists(atPath: path), let r = path.range(of: "/Contents/Resources/Pets/") else { return path }
        return f.appending(path: String(path[r.upperBound...])).path
    }

    /// The she or he its pet.json gives, for pets that come in a folder.
    static func cardGender(_ e: Entry) -> Gender? {
        let card = (try? read(e.sheet.deletingLastPathComponent().appending(path: "pet.json"), limit: PetFile.biggestCard)).flatMap { try? JSONDecoder().decode(Card.self, from: $0) }
        return card?.gender.flatMap(Gender.init)
    }

    /// What someone calls a pet: the name they gave it, or the one it came with. No entry means the first cat.
    static func name(_ e: Entry?, in store: UserDefaults) -> String {
        (store.dictionary(forKey: "petNames")?[e?.sheet.path ?? ""] as? String) ?? e?.name ?? firstName
    }
    static func setName(_ n: String, _ path: String?, in store: UserDefaults) {
        var all = store.dictionary(forKey: "petNames") ?? [:]
        all[path ?? ""] = n.isEmpty ? nil : n
        store.set(all, forKey: "petNames")
    }
    /// She was called Aster up to 1.2.01, and the welcome guide saved that as if it had been picked. Once, so the name can still be chosen.
    static func carryOverName(_ store: UserDefaults) {
        guard !store.bool(forKey: "astraAgain") else { return }
        store.set(true, forKey: "astraAgain")
        if store.dictionary(forKey: "petNames")?[""] as? String == "Aster" { setName("", nil, in: store) }
    }
    /// One short line.
    static func tidy(_ n: String) -> String { String(n.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(24)) }

    static func added() -> [Entry] {
        contents(folder).filter { ["png", "webp"].contains($0.pathExtension.lowercased()) }
            .map { Entry(name: $0.deletingPathExtension().lastPathComponent, sheet: $0) }
    }

    /// Read where they are, never changed.
    static func fromChatGPT(in place: URL = chatGPT) -> [Entry] { contents(place).compactMap(package) }

    static func open(_ e: Entry) throws -> Sprites { try Sprites(sheet: e.sheet, name: e.name) }

    /// Reopens the pet chosen last time, if it's still there.
    static func saved(_ path: String) -> Sprites? {
        let path = current(path)
        return all().first { $0.sheet.path == path }.flatMap { try? open($0) }
    }

    /// A pet that was read and checked but not saved yet. `thoughts` is its own thoughts file, still unchecked, if it came with one.
    struct Found { let name: String; let picture: Data; var thoughts: String? = nil; var gender: Gender? = nil; var kind: Kind? = nil }

    /// What a pet is, for talking to it: "hamster", and maybe a line like "a sleepy hamster who loves sunflower seeds".
    struct Kind: Equatable { var species: String?; var about: String? }

    /// Kept by sheet path, like names and genders. "" is Astra.
    private static let kindsKey = "petKinds"

    /// What the current pet is: what they told it, else its pet.json, else nothing known. Astra is a cat.
    static func kind(_ path: String?, in store: UserDefaults) -> Kind {
        if let saved = store.dictionary(forKey: kindsKey)?[path ?? ""] as? [String: String] {
            return Kind(species: saved["species"], about: saved["about"])
        }
        guard let path, !path.isEmpty else { return Kind(species: "cat", about: "a small, warm, clever tabby kitten") }
        let k = cardKind(URL(fileURLWithPath: current(path)).deletingLastPathComponent())
        return Kind(species: k?.species.map { String(short($0).prefix(40)) }, about: k?.about.map { String(short($0).prefix(200)) })
    }
    static func setKind(_ k: Kind, _ path: String?, in store: UserDefaults) {
        var all = store.dictionary(forKey: kindsKey) ?? [:]
        var d: [String: String] = [:]
        if let s = k.species.map(short), !s.isEmpty { d["species"] = String(s.prefix(40)) }
        if let a = k.about.map(short), !a.isEmpty { d["about"] = String(a.prefix(200)) }
        all[path ?? ""] = d.isEmpty ? nil : d
        store.set(all, forKey: kindsKey)
    }
    /// One plain line from someone else's file: no hidden characters, no line breaks.
    private static func short(_ s: String) -> String {
        let spaced = s.unicodeScalars.map { CharacterSet.whitespacesAndNewlines.contains($0) ? " " : Character($0) }
        let clean = String(spaced).unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !(UInt32(0x202A)...0x202E).contains($0.value) && !(UInt32(0x2066)...0x2069).contains($0.value) }
        return String(String.UnicodeScalarView(clean)).split(separator: " ").joined(separator: " ")
    }

    /// The kind its pet.json gives, for a pet that comes in a folder.
    static func cardKind(_ dir: URL) -> Kind? {
        guard let card = (try? read(dir.appending(path: "pet.json"), limit: PetFile.biggestCard)).flatMap({ try? JSONDecoder().decode(Card.self, from: $0) }),
              card.species != nil || card.description != nil else { return nil }
        return Kind(species: card.species, about: card.description)
    }

    /// Reads a pet file, a sprite sheet, a zipped pet, or the folder a Mac makes when it unzips one. Saves nothing.
    static func look(in place: URL) throws -> Found {
        let file = place.resolvingSymlinksInPath(), ending = file.pathExtension.lowercased(), title = file.deletingPathExtension().lastPathComponent
        let found: Found
        if isFolder(file) {
            guard let e = ([file] + contents(file)).lazy.compactMap(package).first else { throw PetProblem(errorDescription: "There's no pet sprite sheet in that folder") }
            found = Found(name: e.name, picture: try read(e.sheet), thoughts: OwnThoughts.smallText(e.sheet.deletingLastPathComponent().appending(path: "thoughts.txt")),
                          kind: cardKind(e.sheet.deletingLastPathComponent()))
        } else if ending == PetFile.ending || ending == "zip" {
            let what = ending == "zip" ? "zip" : "pet file"
            guard let a = PetFile.Archive(try read(file)) else { throw PetProblem(errorDescription: "That \(what) is damaged or isn't really a \(what)") }
            guard let f = unpack(a, title: title) else { throw PetProblem(errorDescription: "There's no pet sprite sheet in that \(what)") }
            found = f
        } else { found = Found(name: title, picture: try read(file)) }
        guard PetFile.kind(found.picture) != nil else { throw PetProblem(errorDescription: "A pet's picture has to be a PNG or WebP") }
        let name = safe(found.name)
        _ = try Sprites(picture: found.picture, name: name)
        return Found(name: name, picture: found.picture, thoughts: found.thoughts, gender: found.gender, kind: found.kind)
    }

    static func add(_ file: URL) throws -> Entry { try keep(look(in: file)) }

    /// Saves a pet as one file for someone else: its picture sheet, its name and how to add it. Nothing about whoever made it goes in.
    static func share(_ e: Entry, named name: String, gender: Gender? = nil, to file: URL) throws {
        _ = try open(e)
        let own = OwnThoughts.load(for: e.sheet.path)
        let dir = fileName(name), card = try JSONSerialization.data(withJSONObject: ["displayName": name, "spritesheetPath": "spritesheet.png"].merging(own == nil ? [:] : ["thoughtsPath": "thoughts.txt"]) { a, _ in a }
                                                                    .merging(gender.map { ["gender": $0.rawValue] } ?? [:]) { a, _ in a }
                                                                    .merging(["species": kind(e.sheet.path, in: DesktopApp.settings).species, "description": kind(e.sheet.path, in: DesktopApp.settings).about].compactMapValues { $0 }) { a, _ in a },
                                                                    options: [.prettyPrinted, .sortedKeys])
        let how = """
            \(name) is a pet for Code Cat, a free Mac app: https://github.com/CGnomazoid/code-cat

            To add it, double-click the .\(PetFile.ending) file. Or right-click your pet, open Choose Pet > Add Pet…, and pick the file or this folder.

            """
        var files: [(name: String, data: Data)] = [("\(dir)/pet.json", card), ("\(dir)/spritesheet.png", try PetFile.clean(read(e.sheet))), ("\(dir)/How to add this pet.txt", Data(how.utf8))]
        if let own { files.append((name: "\(dir)/thoughts.txt", data: Data(own.text.utf8))) }
        try PetFile.zip(files).write(to: file, options: .atomic)
    }

    /// A name from someone else's file: one short line, without characters that hide or turn text around.
    static func safe(_ n: String) -> String {
        let hidden = CharacterSet.controlCharacters.subtracting(.whitespacesAndNewlines).subtracting(CharacterSet(charactersIn: "\u{200C}\u{200D}")) // those two join emoji and letters
        let clean = tidy(String(String.UnicodeScalarView(n.unicodeScalars.filter { !hidden.contains($0) })))
        return clean.isEmpty ? "Pet" : clean
    }

    /// The pet is at the top of the zip or one folder down.
    private static func unpack(_ a: PetFile.Archive, title: String) -> Found? {
        let dirs = Set(a.entries.keys.compactMap { $0.split(separator: "/").count > 1 ? "\($0.split(separator: "/")[0])/" : nil }).sorted()
        for d in [""] + dirs {
            let card = a.read(d + "pet.json", limit: PetFile.biggestCard).flatMap { try? JSONDecoder().decode(Card.self, from: $0) }
            for n in card.sheets where PetFile.isInside(n) {
                guard let p = a.read(d + (n.hasPrefix("./") ? String(n.dropFirst(2)) : n), limit: PetFile.biggest) else { continue }
                let t = [card?.thoughtsPath, "thoughts.txt"].compactMap { $0 }.first { PetFile.isInside($0) }
                    .flatMap { a.read(d + ($0.hasPrefix("./") ? String($0.dropFirst(2)) : $0), limit: OwnThoughts.biggest) }
                return Found(name: card?.title ?? (d.isEmpty ? title : String(d.dropLast())), picture: p, thoughts: t.map { String(decoding: $0, as: UTF8.self) },
                             gender: card?.gender.flatMap(Gender.init), kind: Kind(species: card?.species, about: card?.description))
            }
        }
        return nil
    }

    /// Only ordinary files, and never a huge one.
    private static func read(_ file: URL, limit: Int = PetFile.biggest) throws -> Data {
        let v = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard v.isRegularFile == true else { throw PetProblem(errorDescription: "That isn't a file Code Cat can open") }
        guard (v.fileSize ?? .max) <= limit else { throw PetProblem(errorDescription: "That file is too big to be a pet") }
        return try Data(contentsOf: file)
    }

    static func fileName(_ n: String) -> String {
        let clean = String(n.map { "/:\\\n\0".contains($0) ? "-" : $0 }.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return clean.isEmpty ? "Pet" : clean
    }

    /// What pet.json says. Anything else in it is ignored.
    fileprivate struct Card: Decodable {
        var displayName: String?, name: String?, spritesheetPath: String?, thoughtsPath: String?, gender: String?
        /// What kind of creature it is ("hamster"), and a line about it, for when you talk to it. ChatGPT's pets say "description".
        var species: String?, description: String?
        var title: String? { displayName ?? name }
    }

    /// A folder with pet.json and a sheet, as ChatGPT saves them, or just a sheet.
    private static func package(_ dir: URL) -> Entry? {
        guard isFolder(dir) else { return nil }
        let card = (try? read(dir.appending(path: "pet.json"), limit: PetFile.biggestCard)).flatMap { try? JSONDecoder().decode(Card.self, from: $0) }
        let root = dir.resolvingSymlinksInPath().path + "/"
        for n in card.sheets {
            let f = dir.appending(path: n).standardizedFileURL.resolvingSymlinksInPath()
            // Never follow a path out of the pet's own folder.
            guard f.path.hasPrefix(root), ["png", "webp"].contains(f.pathExtension.lowercased()),
                  FileManager.default.fileExists(atPath: f.path) else { continue }
            return Entry(name: card?.title ?? dir.lastPathComponent, sheet: f)
        }
        return nil
    }

    /// Saves the picture, and its own thoughts if it came with any that pass.
    static func keep(_ f: Found) throws -> Entry {
        let e = try place(f)
        if let t = f.thoughts.map({ OwnThoughts.read($0).thoughts }), !t.isEmpty { try OwnThoughts.save(t, for: e.sheet.path) }
        // A she or a he from the file, unless they've already chosen for this pet.
        if let g = f.gender, !Gender.isSet(e.sheet.path, in: DesktopApp.settings) { Gender.set(g, e.sheet.path, in: DesktopApp.settings) }
        if let k = f.kind, k.species != nil || k.about != nil { setKind(k, e.sheet.path, in: DesktopApp.settings) }
        return e
    }

    private static func place(_ f: Found) throws -> Entry {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = fileName(f.name), ext = PetFile.kind(f.picture) ?? "png"
        var name = base, n = 2
        while true {
            let to = folder.appending(path: "\(name).\(ext)")
            guard FileManager.default.fileExists(atPath: to.path) else {
                try f.picture.write(to: to, options: .withoutOverwriting)
                return Entry(name: name, sheet: to)
            }
            if (try? Data(contentsOf: to)) == f.picture { return Entry(name: name, sheet: to) } // opened twice
            name = "\(base) \(n)"; n += 1
        }
    }

    private static func isFolder(_ u: URL) -> Bool { (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false }

    private static func contents(_ dir: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}

private extension PetShelf.Card? {
    /// Where the picture may be, best first.
    var sheets: [String] { [self?.spritesheetPath, "spritesheet.webp", "spritesheet.png"].compactMap { $0 } }
}
