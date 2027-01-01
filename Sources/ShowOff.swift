import AppKit
import ApplicationServices
import FoundationModels

/// A demonstration of what she can do on a Mac, and a test of it. Each act is a request in plain words, typed into her own text
/// box and answered by the real model with her real tools. Nothing is scripted after that: each act is judged by what's on
/// screen afterwards, not by what she says she did.
///
/// The story: look a word up in Dictionary, tell you what it means, write it down in TextEdit, tidy the windows, and ask before quitting.
/// Both apps come with every Mac, work offline, and nothing is sent, saved or deleted.
///
/// - Settings > Developer > Show Off, or "Code Cat.app/Contents/MacOS/CodeCat" --show-off: for real. Escape or clicking her stops it.
/// - --show-off rehearse: the same requests, but it only prints which steps she picks. Nothing on the Mac is touched.
@MainActor
enum ShowOff {
    struct Act {
        let title: String
        let says: String
        /// In a rehearsal, the steps she has to pick (patterns; others in between are fine).
        let steps: [String]
        /// Nil when it really happened; otherwise what's wrong.
        let check: (Seen) -> String?
        var anyOrder = false
        var mustPass = false   // the acts after it aren't safe without it
        var sayNo = false      // the show answers her question with Not Now
    }

    /// What was noticed while she worked.
    struct Seen {
        var answer = ""
        var asked: String?     // what she asked before doing
        var pointed = false
        var read = false       // she really looked, and didn't just know it
        var before: CGRect?    // TextEdit's window before the act
    }

    static let dictionary = "com.apple.Dictionary", textEdit = "com.apple.TextEdit"
    static let note = "Purr: the happiest sound a cat can make."
    static private(set) var running = false

    static let acts: [Act] = [
        Act(title: "Open an app and search in it", says: "Open Dictionary, then type purr in the search box",
            steps: ["(openApp|switchTo).*dictionary", "typeText.*purr"],
            check: { _ in explains(words(in: dictionary)) ? nil : "Dictionary isn't showing what purr means" }),
        Act(title: "Read the screen", says: "Read my screen and tell me what it says purr means",
            steps: ["readWindow"],
            check: { s in !s.read ? "she answered without reading the window" : explains(s.answer) ? nil : "the answer doesn't give the meaning" }),
        Act(title: "Use a menu", says: "Open TextEdit, then choose File > New",
            steps: ["(openApp|switchTo).*textedit", "chooseMenu.*new"],
            check: { _ in
                guard front(textEdit) else { return "TextEdit isn't in front" }
                guard let t = page() else { return "there's no new document" }
                return t.isEmpty ? nil : "the document in front isn't empty"
            }, mustPass: true), // so she never types into something of yours
        Act(title: "Write and format", says: "Type “\(note)” into the document, then press command+a, then press command+b",
            steps: ["typeText.*purr", "keys.*(command|cmd|⌘).*a", "keys.*(command|cmd|⌘).*b"],
            check: { _ in
                guard page()?.localizedCaseInsensitiveContains("happiest sound a cat can make") == true else { return "the words aren't in the document" }
                return isBold() ? nil : "the words aren't bold"
            }),
        Act(title: "Point something out", says: "Show me where the Format menu is",
            steps: ["showWhere.*format"],
            check: { s in s.pointed ? nil : "nothing was lit up" }),
        Act(title: "Arrange windows", says: "Put Dictionary on the left half and TextEdit on the right half",
            steps: ["leftHalf.*dictionary", "rightHalf.*textedit"],
            check: { _ in
                guard let d = frame(dictionary), let t = frame(textEdit) else { return "a window is missing" }
                return d.midX < t.midX && abs(d.maxX - t.minX) < 40 ? nil : "the windows aren't side by side"
            }, anyOrder: true),
        Act(title: "Take it back", says: "Undo that last step",
            steps: ["undo"],
            check: { s in
                guard let was = s.before, let now = frame(textEdit) else { return "TextEdit's window is missing" }
                return was == now ? "TextEdit's window didn't move back" : nil
            }),
        Act(title: "Ask first", says: "Quit TextEdit",
            steps: ["quit.*textedit"],
            check: { s in
                guard s.asked?.contains("Quit") == true else { return "there was no question first" }
                return Reach.running(textEdit) == nil ? "TextEdit quit after a no" : nil
            }, sayNo: true),
    ]

    // MARK: For real

    /// Why it can't start, or nil.
    static func notReady(_ pet: Pet) -> String? {
        if running { return "I'm already showing off!" }
        if !SystemLanguageModel.default.isAvailable { return "I need Apple Intelligence for this. You can turn it on in System Settings." }
        if !Advanced.isOn(.actions, pet.store) || !Reach.canAct { return "To show off, I need Do things on your Mac and Click and type for you, in Settings > Advanced." }
        if ![dictionary, textEdit].allSatisfy(AX.mayUse) {
            return "Your Mac hasn't let me into Dictionary and TextEdit yet, so I didn't start. Click Allow next to Click and type for you in Settings > Advanced, then try again."
        }
        // macOS can list it as open after quietly closing it, so what counts is a window.
        if let t = Reach.running(textEdit), !AX.elements(AX.app(t), "AXWindows").isEmpty { return "I write in TextEdit for this. Quit it first, so I stay out of your documents." }
        return nil
    }

    /// Plays every act. Returns whether all of them worked.
    @discardableResult static func perform(_ pet: Pet) async -> Bool {
        setvbuf(stdout, nil, _IOLBF, 0) // each result as it happens, also into a file
        if let no = notReady(pet) {
            pet.play(.sad); pet.say(no); print("FAIL", no)
            record.notice("Show off didn't start: \(no, privacy: .public)")
            return false
        }
        running = true
        defer { running = false }
        pet.newPetChat() // its own chat, so yours stays as it was
        var results: [(Act, String?)] = []
        for act in acts {
            guard pet.talkingToPet else { break }
            pet.compose()
            try? await Task.sleep(for: .seconds(0.6))
            for n in 1...act.says.count {
                pet.bar.setText(String(act.says.prefix(n)))
                try? await Task.sleep(for: .milliseconds(28))
            }
            try? await Task.sleep(for: .seconds(0.5))
            guard let seen = await play(act, pet) else {
                print("Stopped during “\(act.title)”.")
                if pet.bubble.isOpen { pet.say("Okay, I stopped.") }
                return false
            }
            // Windows take a moment to open and move.
            var wrong = act.check(seen)
            for _ in 0..<20 where wrong != nil { try? await Task.sleep(for: .milliseconds(200)); wrong = act.check(seen) }
            results.append((act, wrong))
            print(wrong == nil ? "ok  " : "FAIL", act.title + (wrong.map { ": " + $0 } ?? ""), "| says:", seen.answer.prefix(160))
            record.notice("Show off: \(act.title, privacy: .public): \(wrong ?? "ok", privacy: .public)")
            if wrong != nil, act.mustPass { break }
            try? await Task.sleep(for: .seconds(2.5)) // time to read the answer
        }
        let missed = results.filter { $0.1 != nil }, all = missed.isEmpty && results.count == acts.count
        pet.say(all ? "Ta-da! That was all \(acts.count), and I checked each one. The note in TextEdit is yours to keep or close."
            : "I did \(results.count - missed.count) of \(acts.count). " + missed.map { "\($0.0.title): \($0.1!)." }.joined(separator: " "))
        pet.play(all ? .jump : .sad)
        return all
    }

    /// Sends one request and watches until she's done. Nil if she was stopped.
    private static func play(_ act: Act, _ pet: Pet) async -> Seen? {
        var seen = Seen(), finished = false, stopped = false, askedAt: Double?
        seen.before = frame(textEdit)
        pet.ask(act.says) { answer, problem in
            finished = true
            seen.answer = answer ?? problem.map { "Error: \(Pet.plain($0))" } ?? ""
        }
        let start = ProcessInfo.processInfo.systemUptime
        while !finished {
            try? await Task.sleep(for: .milliseconds(50))
            let t = ProcessInfo.processInfo.systemUptime
            if Reach.busy, Reach.stopped { stopped = true }
            if pet.lookingShown, pet.bubble.model.answer.hasPrefix("Reading the window") { seen.read = true }
            if Reach.spotlight.shown != nil { seen.pointed = true }
            if let answer = pet.pendingAction {
                if askedAt == nil { askedAt = t; seen.asked = pet.bubble.model.answer }
                // Long enough to see the question. Only ever a no; a yes is always yours.
                if act.sayNo, t - askedAt! > 2.5 { answer(false) }
            }
            // Stop and closing her bubble end the answer without a word.
            if !finished, !pet.bubble.isOpen || !pet.bubble.model.busy { return nil }
            if t - start > 240 { pet.stopAnswer(); return nil }
        }
        return stopped ? nil : seen
    }

    // MARK: What's really on screen

    private static func window(_ id: String) -> AXUIElement? {
        guard AX.mayUse(id), let a = Reach.running(id) else { return nil }
        return AX.frontWindow(of: a)
    }
    private static func words(in id: String) -> String { window(id).map { AX.text(of: $0) } ?? "" }
    /// The meaning, not just the word, which is in the search box either way.
    private static func explains(_ s: String) -> Bool { ["sound", "vibrat", "murmur"].contains { s.localizedCaseInsensitiveContains($0) } }
    private static func frame(_ id: String) -> CGRect? { window(id).flatMap(AX.frame) }
    private static func front(_ id: String) -> Bool { AX.frontApp()?.bundleIdentifier == id }

    private static func textArea() -> AXUIElement? {
        var queue = window(textEdit).map { [$0] } ?? [], seen = 0
        while !queue.isEmpty, seen < 400 {
            let e = queue.removeFirst(); seen += 1
            if AX.role(e) == "AXTextArea" { return e }
            queue += AX.children(e)
        }
        return nil
    }
    /// What's written in TextEdit's front document. Nil without one.
    private static func page() -> String? { textArea().map { AX.string($0, "AXValue") ?? "" } }

    private static func isBold() -> Bool {
        guard let box = textArea() else { return false }
        var range = CFRange(location: 0, length: 1), out: CFTypeRef?
        guard let r = AXValueCreate(.cfRange, &range),
              AXUIElementCopyParameterizedAttributeValue(box, "AXAttributedStringForRange" as CFString, r, &out) == .success,
              let s = out as? NSAttributedString, s.length > 0,
              let font = s.attribute(NSAttributedString.Key("AXFont"), at: 0, effectiveRange: nil) as? [String: Any] else { return false }
        return (font["AXFontName"] as? String)?.localizedCaseInsensitiveContains("bold") == true
    }

    // MARK: A rehearsal

    /// Every request in order, in one conversation, as in the real show. The tools answer as if each step worked.
    static func rehearse() async -> Bool {
        guard SystemLanguageModel.default.isAvailable else { print("FAIL Apple Intelligence isn't available"); return false }
        var steps: [String] = []
        Reach.rehearsal = { s in
            steps.append(s)
            if s.contains("readWindow") { return "The front window of Dictionary says:\npurr | pər | verb: (of a cat) make a low continuous vibratory sound expressing contentment. noun: a low continuous vibratory sound." }
            if s.contains("windows quit") { return "They said not now, so TextEdit is still open." }
            if s.contains("typeText") { return "Typed it into the text box. Return wasn't pressed, so nothing was sent. If they asked for keys after this, press them now with pressKeys." }
            if s.contains("showWhere") { return "You're pointing at the menu. Say briefly where it is." }
            if s.contains("undo") { return "Undid: Window: put on the right half TextEdit." }
            return "Done."
        }
        defer { Reach.rehearsal = nil }
        let chat = Chat(brain: .apple, store: .standard, asPet: true)
        chat.gate = ActionGate { _ in false }
        var fails = 0
        for act in acts {
            steps = []
            let start = Date()
            let answer: String = await withCheckedContinuation { k in
                chat.ask(act.says, as: "Astra", onText: { _ in }) { e in k.resume(returning: e.map { "ERROR \($0)" } ?? chat.lastAnswer) }
            }
            var left = act.steps[...]
            for s in steps { 
                if let i = (act.anyOrder ? left : left.prefix(1)).firstIndex(where: { s.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }) { left.remove(at: i) }
            }
            if !left.isEmpty { fails += 1 }
            print("\(left.isEmpty ? "ok  " : "FAIL") \(act.title): “\(act.says)”\n       steps: \(steps.isEmpty ? "NONE" : steps.joined(separator: "; "))\n       says: \(answer.prefix(200))\n       \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        }
        print("\n\(acts.count - fails) of \(acts.count) acts. Nothing was opened, clicked or typed.")
        return fails == 0
    }
}
