import AppKit

/// Finds people's own pets: ones added here, and ones ChatGPT already saved on this Mac.
enum PetShelf {
    struct Entry { let name: String; let sheet: URL }

    static let folder = URL.applicationSupportDirectory.appending(path: "Code Cat/Pets", directoryHint: .isDirectory)
    static let chatGPT = URL.homeDirectory.appending(path: ".codex/pets", directoryHint: .isDirectory)

    static let firstName = "Aster"   // the cat that comes with the app

    /// What someone calls a pet: the name they gave it, or the one it came with. No entry means the first cat.
    static func name(_ e: Entry?, in store: UserDefaults) -> String {
        (store.dictionary(forKey: "petNames")?[e?.sheet.path ?? ""] as? String) ?? e?.name ?? firstName
    }
    static func setName(_ n: String, _ path: String?, in store: UserDefaults) {
        var all = store.dictionary(forKey: "petNames") ?? [:]
        all[path ?? ""] = n.isEmpty ? nil : n
        store.set(all, forKey: "petNames")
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
        let all = added() + fromChatGPT()
        return all.first { $0.sheet.path == path }.flatMap { try? open($0) }
    }

    /// Accepts a sprite sheet, a zipped pet, or the folder a Mac makes when it unzips one. Checks it, then copies the sheet in.
    static func add(_ file: URL) throws -> Entry {
        if isFolder(file) {
            guard let found = ([file] + contents(file)).lazy.compactMap(package).first else { throw PetProblem(errorDescription: "There's no pet sprite sheet in that folder") }
            return try keep(found)
        }
        guard file.pathExtension.lowercased() == "zip" else {
            return try keep(Entry(name: file.deletingPathExtension().lastPathComponent, sheet: file))
        }
        let temp = FileManager.default.temporaryDirectory.appending(path: "codecat-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try unzip(file, into: temp)
        // The pet is at the top of the zip or one folder down.
        let places = [temp] + contents(temp).filter { isFolder($0) && $0.lastPathComponent != "__MACOSX" }
        guard let found = places.lazy.compactMap(package).first else {
            throw PetProblem(errorDescription: "There's no pet sprite sheet in that zip")
        }
        // A pet without a name of its own takes the zip's.
        let name = found.sheet.deletingLastPathComponent().standardizedFileURL == temp.standardizedFileURL && found.name == temp.lastPathComponent
            ? file.deletingPathExtension().lastPathComponent : found.name
        return try keep(Entry(name: name, sheet: found.sheet))
    }

    /// Zips a pet up for someone else: a folder with its picture sheet, its name and how to add it. Nothing about whoever made it goes in.
    static func share(_ e: Entry, named name: String, to zip: URL) throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: "codecat-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: temp) }
        let dir = temp.appending(path: fileName(name), directoryHint: .isDirectory), sheet = "spritesheet.\(e.sheet.pathExtension.lowercased())"
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(contentsOf: e.sheet).write(to: dir.appending(path: sheet)) // the picture only, without the Mac's notes about the file
        try JSONSerialization.data(withJSONObject: ["displayName": name, "spritesheetPath": sheet], options: [.prettyPrinted, .sortedKeys]).write(to: dir.appending(path: "pet.json"))
        try Data("""
            \(name) is a pet for Code Cat, a free Mac app: https://github.com/CGnomazoid/code-cat

            To add it, right-click your pet, choose Pet > Add Pet…, and pick this folder or its zip.

            """.utf8).write(to: dir.appending(path: "How to add this pet.txt"))
        let made = temp.appending(path: "pet.zip"), p = Process()
        p.executableURL = URL(filePath: "/usr/bin/ditto")
        p.arguments = ["-ck", "--norsrc", "--noextattr", "--noacl", "--keepParent", dir.path, made.path]
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw PetProblem(errorDescription: "The zip couldn't be made") }
        try Data(contentsOf: made).write(to: zip, options: .atomic)
    }

    static func fileName(_ n: String) -> String {
        let clean = String(n.map { "/:\\\n\0".contains($0) ? "-" : $0 }.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return clean.isEmpty ? "Pet" : clean
    }

    /// A folder with pet.json and a sheet, as ChatGPT saves them, or just a sheet.
    private static func package(_ dir: URL) -> Entry? {
        guard isFolder(dir) else { return nil }
        struct Card: Decodable { var displayName: String?; var name: String?; var spritesheetPath: String? }
        let card = (try? Data(contentsOf: dir.appending(path: "pet.json"))).flatMap { try? JSONDecoder().decode(Card.self, from: $0) }
        let names = [card?.spritesheetPath, "spritesheet.webp", "spritesheet.png"].compactMap { $0 }
        let root = dir.resolvingSymlinksInPath().path + "/"
        for n in names {
            let f = dir.appending(path: n).standardizedFileURL.resolvingSymlinksInPath()
            // Never follow a path out of the pet's own folder.
            guard f.path.hasPrefix(root), ["png", "webp"].contains(f.pathExtension.lowercased()),
                  FileManager.default.fileExists(atPath: f.path) else { continue }
            return Entry(name: card?.displayName ?? card?.name ?? dir.lastPathComponent, sheet: f)
        }
        return nil
    }

    private static func keep(_ e: Entry) throws -> Entry {
        _ = try open(e)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = fileName(e.name), ext = e.sheet.pathExtension.lowercased()
        var name = base, n = 2
        while FileManager.default.fileExists(atPath: folder.appending(path: "\(name).\(ext)").path) { name = "\(base) \(n)"; n += 1 }
        let to = folder.appending(path: "\(name).\(ext)")
        try FileManager.default.copyItem(at: e.sheet, to: to)
        return Entry(name: name, sheet: to)
    }

    private static func unzip(_ zip: URL, into dir: URL) throws {
        let size = (try? zip.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size < 60_000_000 else { throw PetProblem(errorDescription: "That zip is too big to be a pet") }
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/ditto")
        p.arguments = ["-xk", zip.path, dir.path]
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw PetProblem(errorDescription: "That zip couldn't be opened") }
    }

    private static func isFolder(_ u: URL) -> Bool { (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false }

    private static func contents(_ dir: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}
