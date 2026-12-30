import AppKit

/// A pet's own thoughts, written for it by the person's own AI, in its own voice. Kept as plain text, one thought per line, under headings.
/// They also arrive inside pets from strangers, so every line is checked the same way: short and plain, with no links and nothing hidden.
struct OwnThoughts: Equatable {
    /// Lines by heading: "pet", "any app", an app kind such as "web", or a moment such as "late".
    private(set) var groups: [String: [String]] = [:]

    static let begin = "BEGIN THOUGHTS", end = "END THOUGHTS"
    static let most = 200, fewest = 10, biggest = 32_000
    /// The bubble holds four lines of about 30 letters.
    static let shortest = 8, longest = 110

    static let moments = ["opened", "returned", "switching", "early", "late", "long", "monday", "friday", "weekend", "lunch", "dinner"]
    static let headings = ["pet", "any app"] + AppInFront.Kind.allCases.map(\.rawValue) + moments

    static func heading(_ f: Attention.Fact) -> String {
        switch f {
        case .opened: "opened"
        case .returned: "returned"
        case .backAndForth: "switching"
        case .early: "early"
        case .late: "late"
        case .long: "long"
        case .monday: "monday"
        case .friday: "friday"
        case .weekend: "weekend"
        case .lunch: "lunch"
        case .dinner: "dinner"
        }
    }

    var count: Int { groups.values.reduce(0) { $0 + $1.count } }
    var isEmpty: Bool { count == 0 }
    func lines(_ heading: String) -> [String] { groups[heading] ?? [] }
    var all: [String] { Self.headings.flatMap(lines) }

    /// The same text it was read from, tidied: what's saved and what goes in a shared pet.
    var text: String {
        ([Self.begin] + Self.headings.filter { !lines($0).isEmpty }.flatMap { ["[\($0)]"] + lines($0) } + [Self.end]).joined(separator: "\n") + "\n"
    }

    /// Reads what an AI wrote, a pasted answer or a file. `dropped` counts the lines that didn't pass.
    static func read(_ text: String) -> (thoughts: OwnThoughts, dropped: Int) {
        var body = Substring(text.prefix(biggest))
        if let b = body.range(of: begin, options: .caseInsensitive) { body = body[b.upperBound...] }
        if let e = body.range(of: end, options: .caseInsensitive) { body = body[..<e.lowerBound] }
        var t = OwnThoughts(), under: String? = "pet", dropped = 0, seen = Set<String>()
        for raw in body.split(whereSeparator: \.isNewline).prefix(most * 3) {
            let s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("```") { continue }
            if let h = headingIn(s) { under = headings.contains(h) ? h : nil; continue }
            guard let h = under, t.count < most, let line = clean(s, under: h), seen.insert(key(line)).inserted else { dropped += 1; continue }
            t.groups[h, default: []].append(line)
        }
        return (t, dropped)
    }

    /// "[web]", and the ways chatbots dress it up: "**[Web]**", "### [web]:".
    private static func headingIn(_ s: String) -> String? {
        let bare = s.trimmingCharacters(in: CharacterSet(charactersIn: "#*_: "))
        guard bare.hasPrefix("["), bare.hasSuffix("]") else { return nil }
        let h = bare.dropFirst().dropLast().lowercased().split { !$0.isLetter }.joined(separator: " ")
        return ["any": "any app", "anyapp": "any app", "apps": "any app", "back and forth": "switching", "returning": "returned", "back": "returned"][h] ?? h
    }

    /// One thought as it may be shown, or nothing.
    private static func clean(_ raw: String, under heading: String) -> String? {
        var s = Substring(raw)
        // Bullets and numbers: "- ", "• ", "3. ", "12) ".
        if let f = s.first, "-*•–".contains(f) { s = s.dropFirst() }
        if let dot = s.firstIndex(where: { !$0.isNumber }), dot != s.startIndex, ".)".contains(s[dot]) { s = s[s.index(after: dot)...] }
        var line = String(s).trimmingCharacters(in: .whitespaces)
        for (a, b) in [("\"", "\""), ("“", "”"), ("'", "'"), ("‘", "’")] where line.count > 2 && line.hasPrefix(a) && line.hasSuffix(b) {
            line = String(line.dropFirst().dropLast())
        }
        // Nothing hidden and nothing that turns text around.
        let hidden = CharacterSet.controlCharacters
        line = String(String.UnicodeScalarView(line.unicodeScalars.filter { !hidden.contains($0) && $0.properties.generalCategory != .format }))
        line = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (shortest...longest).contains(line.count) else { return nil }
        let low = line.lowercased()
        guard !["http", "www.", "://", ".com", "@", "#", "<", ">", "^", "\\", "`", "|"].contains(where: { low.contains($0) }) else { return nil }
        guard !line.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000) }) else { return nil }
        // Only the blanks the app fills in, where it can fill them.
        let allowed = (heading == "pet" ? [] : ["{app}"]) + (heading == "long" ? ["{time}"] : [])
        let blanked = allowed.reduce(line, { $0.replacingOccurrences(of: $1, with: "") })
        return blanked.contains(where: { "{}".contains($0) }) ? nil : line
    }

    private static func key(_ line: String) -> String { String(line.lowercased().filter { $0.isLetter || $0.isNumber }) }

    /// The new ones first, then as many of these as still fit.
    func adding(_ new: OwnThoughts) -> OwnThoughts {
        var t = OwnThoughts(), seen = Set<String>()
        for source in [new, self] {
            for h in Self.headings {
                for l in source.lines(h) where t.count < Self.most && seen.insert(Self.key(l)).inserted { t.groups[h, default: []].append(l) }
            }
        }
        return t
    }

    // MARK: Where they're kept

    /// Beside the pets, so whatever moves the pets moves these too.
    static var folder: URL { PetShelf.folder.deletingLastPathComponent().appending(path: "Thoughts", directoryHint: .isDirectory) }

    /// One file per pet, named after where its picture is. No path means Astra.
    static func file(for pet: String?) -> URL {
        folder.appending(path: (pet.map { String(format: "%08x", PetFile.sum(Data($0.utf8))) } ?? "astra") + ".txt")
    }

    /// A pet's own thoughts, if it has any. Ones saved here count first. A pet ChatGPT keeps in its own folder can also have a thoughts.txt there.
    static func load(for pet: String?) -> OwnThoughts? {
        let mine = file(for: pet)
        // She was called Aster up to 1.2.01. Does nothing if there's no old file, or already a new one.
        if pet == nil { try? FileManager.default.moveItem(at: folder.appending(path: "aster.txt"), to: mine) }
        let text = FileManager.default.fileExists(atPath: mine.path) ? smallText(mine) : pet.flatMap { besides($0) }.flatMap(smallText)
        let t = text.map { read($0).thoughts }
        return t?.isEmpty == false ? t : nil
    }

    /// thoughts.txt next to the picture, but only in a pet's own folder, never in the shared one where added pets live.
    static func besides(_ pet: String) -> URL? {
        let dir = URL(filePath: pet).deletingLastPathComponent().standardizedFileURL
        guard dir.resolvingSymlinksInPath().path != PetShelf.folder.standardizedFileURL.resolvingSymlinksInPath().path else { return nil }
        return dir.appending(path: "thoughts.txt")
    }

    /// Nothing or empty forgets them. An empty file is kept, so thoughts ChatGPT left beside a pet stay forgotten too.
    static func save(_ t: OwnThoughts?, for pet: String?) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data((t ?? OwnThoughts()).text.utf8).write(to: file(for: pet), options: .atomic)
    }

    /// An ordinary, small text file, or nothing.
    static func smallText(_ u: URL) -> String? {
        guard let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true, (v.fileSize ?? .max) <= biggest,
              let d = try? Data(contentsOf: u) else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    // MARK: Asking for them

    /// What to ask an AI for. `then` says what to do with the block, such as save it or show it.
    static func ask(name: String, about: String, gender: Gender = .unset, then: String) -> String {
        let name = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40)), n = name.isEmpty ? "my pet" : name
        let a = about.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(600)
        return """
            Write 30 short thoughts for \(name.isEmpty ? "my desktop pet" : "my desktop pet, \(name),") in \(gender.hers) own voice. \(name.isEmpty ? "My pet" : name) is \(gender.kind). \(gender.She) sits on my Mac's screen and shows one in a small thought bubble now and then.
            \(a.isEmpty ? "" : "\nAbout \(n): \(a)\n")
            - Make them dry, kind and about one particular thing. One or two sentences, under 100 characters each.
            - Never claim to have read what's on my screen.
            - No numbering, quotes, emoji, hashtags or links.
            - Only for length and tone, don't reuse them: "I've decided to trust the new rug. We'll see." "Whoever they're texting, I was here first."

            Use these headings and no others:
            [pet] 12 thoughts about being \(n).
            [any app], or one of [web] [mail] [chat] [code] [music] [writing] [video] [game]: 10 thoughts about the app I'm using. Write {app} where its name goes.
            [late] [early] [monday] [friday] [weekend] [lunch] [dinner] [returned]: 8 thoughts about the time, or about me coming back to my Mac.

            Put them all in one plain text block that starts with the line \(begin) and ends with the line \(end). \(then)
            """
    }
}

extension Pet {
    /// From her Choose Pet menu: ask your AI for thoughts in her voice, then paste them back.
    @objc func writeThoughts() {
        let path = store.string(forKey: "pet"), name = sprites.name, had = OwnThoughts.load(for: path)
        var natures = store.dictionary(forKey: "petNature") as? [String: String] ?? [:]
        let a = NSAlert()
        a.messageText = "New thoughts for \(name)"
        a.informativeText = (had.map { "\(name) has \($0.count) thoughts of \(Gender.of(path, in: store).hers) own. New ones are added to them.\n\n" } ?? "")
            + "Your AI writes them in \(name)'s voice. Ask it, copy its whole answer, then come back here and choose Paste Thoughts."
        let app = brain.app.flatMap { $0.isInstalled && $0.link != nil ? $0 : nil }
        a.addButton(withTitle: app.map { "Ask \($0.name)" } ?? "Copy the Question")
        a.addButton(withTitle: "Paste Thoughts…")
        a.addButton(withTitle: "Cancel")
        if had != nil { a.addButton(withTitle: "Forget Them") }
        let nature = NSTextField(string: natures[path ?? ""] ?? "")
        nature.placeholderString = "What's \(name) like? Grumpy, dramatic, always hungry…"
        nature.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        a.accessoryView = nature
        NSApp.activate()
        let picked = a.runModal(), forget = NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertThirdButtonReturn.rawValue + 1)
        natures[path ?? ""] = nature.stringValue.isEmpty ? nil : String(nature.stringValue.prefix(300))
        store.set(natures, forKey: "petNature")
        switch picked {
        case .alertFirstButtonReturn:
            let q = OwnThoughts.ask(name: name, about: nature.stringValue, gender: Gender.of(path, in: store), then: "Show the block in your answer so I can copy it.")
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(q, forType: .string)
            if let app, let link = app.link, let u = URL(string: link(q)) { NSWorkspace.shared.open(u) }
        case .alertSecondButtonReturn: pasteThoughts(had: had)
        case forget:
            do { try OwnThoughts.save(nil, for: path) } catch { complain("Couldn't forget \(name)'s thoughts", error) }
        default: break
        }
    }

    /// The paste box. It starts with what's on the clipboard if that looks like thoughts.
    func pasteThoughts(had: OwnThoughts?) {
        let path = store.string(forKey: "pet"), name = sprites.name
        let a = NSAlert()
        a.messageText = "Paste \(name)'s thoughts"
        a.informativeText = "Paste your AI's whole answer. Code Cat keeps only the short, plain lines under the headings."
        a.addButton(withTitle: "Add Thoughts")
        a.addButton(withTitle: "Cancel")
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 340, height: 200)
        scroll.borderType = .bezelBorder
        let box = scroll.documentView as! NSTextView
        box.isRichText = false
        box.font = .systemFont(ofSize: 12)
        box.isAutomaticQuoteSubstitutionEnabled = false
        if let s = NSPasteboard.general.string(forType: .string), OwnThoughts.read(s).thoughts.count >= OwnThoughts.fewest { box.string = String(s.prefix(OwnThoughts.biggest)) }
        a.accessoryView = scroll
        a.window.initialFirstResponder = box
        NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let (got, dropped) = OwnThoughts.read(box.string)
        let done = NSAlert()
        guard got.count >= OwnThoughts.fewest else {
            done.messageText = got.isEmpty ? "No thoughts in that" : "Only \(got.count) of those can be thoughts"
            done.informativeText = "Code Cat needs at least \(OwnThoughts.fewest) short lines under headings like [pet], without links or emoji. Copy your AI's whole answer, from \(OwnThoughts.begin) to \(OwnThoughts.end), and try again."
            done.runModal()
            return
        }
        do { try OwnThoughts.save((had ?? OwnThoughts()).adding(got), for: path) } catch { return complain("Couldn't save \(name)'s thoughts", error) }
        done.messageText = "\(name) has \(got.count) new thoughts"
        done.informativeText = got.all.shuffled().prefix(3).map { "“\(ThoughtLines.fill($0, app: "Safari", hours: 2) ?? $0)”" }.joined(separator: "\n")
            + (dropped > 0 ? "\n\n\(dropped) lines didn't fit and were left out." : "")
        done.runModal()
    }
}
