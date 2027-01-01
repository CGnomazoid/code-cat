import AppKit
import Carbon.HIToolbox

/// Teach mode: you do a task once while she watches, give it a name, and she does it again when you ask.
/// She keeps what you clicked by its name and kind (the Export button, File > Duplicate), not where it was on screen,
/// so it still works when windows move. Needs Click and type for you (Accessibility).
/// Password boxes are skipped while she watches, and nothing is kept outside this Mac.
struct Lesson: Codable, Identifiable {
    var id = UUID()
    var name: String
    var steps: [Step]
    var made = Date()

    struct Step: Codable {
        enum Kind: String, Codable { case click, menu, type, keys }
        var kind: Kind
        var app: String          // bundle ID
        var appName: String
        var role: String?        // for a click: what it was, like AXButton
        var label: String?       // the button's name, the menu path, the keys, or the words typed
        var spot: CGPoint?       // for a click: where in its window, from 0 to 1. Finds things with no name, and tells apart ones with the same name

        var says: String {
            switch kind {
            case .click: label.map { "click “\($0)” in \(appName)" } ?? "click a spot in \(appName)"
            case .menu: "choose \(label ?? "a menu item") in \(appName)"
            case .type: "type “\((label ?? "").count > 30 ? String((label ?? "").prefix(28)) + "…" : label ?? "")”"
            case .keys: "press \(label.flatMap(Keys.parse)?.says ?? label ?? "keys")"
            }
        }
    }
}

@MainActor
enum Lessons {
    static let file = URL.applicationSupportDirectory.appending(path: "Code Cat/Lessons.json")

    static func saved() -> [Lesson] {
        guard let d = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([Lesson].self, from: d)) ?? []
    }

    static func names() -> [String] { saved().map(\.name) }

    static func save(_ all: [Lesson]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: file, options: .atomic)
    }

    static func add(_ l: Lesson) { save(saved().filter { $0.name.lowercased() != l.name.lowercased() } + [l]) }
    static func forget(_ id: UUID) { save(saved().filter { $0.id != id }) }

    static func find(_ said: String) -> Lesson? {
        saved().map { ($0, AX.score($0.name, said)) }.filter { $0.1 >= 50 }.max { $0.1 < $1.1 }?.0
    }

    /// From her chat: the steps show in her bubble as she goes.
    static func run(named said: String, log: LookupLog?) async -> String {
        guard let l = find(said) else {
            let all = names()
            return all.isEmpty ? "They haven't taught you anything yet." : "There's no lesson called “\(said)”. Lessons: " + all.joined(separator: ", ")
        }
        return await play(l, log: log)
    }

    /// From her menu: she says what she's doing, with a Stop button.
    static func runFromMenu(_ l: Lesson) {
        guard let pet = Reach.pet else { return }
        pet.say("Doing “\(l.name)”…", offers: [.init(title: "Stop", stays: true) { Reach.stop() }])
        Task { @MainActor in
            let said = await play(l, log: nil)
            let stopped = Reach.stopped
            Reach.finish()
            pet.bubble.model.offers = []
            pet.bubble.model.answer = stopped ? "Okay, I stopped." : said
            pet.play(said.hasPrefix("Did all") ? .jump : .sad)
        }
    }

    static func play(_ l: Lesson, log: LookupLog?) async -> String {
        guard Reach.canAct else { return "You can't click or type yet. They can turn on Click and type for you in Settings > Advanced." }
        Reach.maxSteps = max(20, l.steps.count + 5)
        defer { Reach.maxSteps = 20 }
        var quiet: [Int] = []
        for (i, step) in l.steps.enumerated() {
            let line = "Step \(i + 1) of \(l.steps.count): \(step.says)…"
            if let log { log.onLooking(line) } else if let pet = Reach.pet, pet.pendingAction == nil { pet.bubble.model.answer = line }
            let (ok, said) = await run(step)
            if Reach.stopped { return Reach.stoppedLine }
            if !ok { return "Stopped at step \(i + 1) of “\(l.name)”: \(said)" }
            if Reach.lastChanged == false { quiet.append(i + 1) }
            try? await Task.sleep(for: .milliseconds(350)) // a moment for the app to catch up
        }
        return "Did all \(l.steps.count) steps of “\(l.name)”."
            + (quiet.isEmpty ? "" : " Nothing on screen changed after step \(quiet.map(String.init).joined(separator: ", ")), so it's worth a check.")
    }

    /// Of several with the same name, the one closest to where they clicked when they taught it. Older lessons don't have the place.
    private static func nearest(_ all: [AX.Found], to spot: CGPoint?, in app: NSRunningApplication) -> AX.Found? {
        guard all.count > 1, let spot, let w = AX.frontWindow(of: app), let wf = AX.frame(w) else { return all.first }
        let p = CGPoint(x: wf.minX + spot.x * wf.width, y: wf.minY + spot.y * wf.height)
        func far(_ f: AX.Found) -> CGFloat { f.frame.map { hypot($0.midX - p.x, $0.midY - p.y) } ?? .infinity }
        return all.min { far($0) < far($1) }
    }

    private static func run(_ s: Lesson.Step) async -> (Bool, String) {
        // The app first: switch to it, or open it.
        var app = Reach.running(s.app)
        if app == nil, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: s.app) {
            app = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            try? await Task.sleep(for: .seconds(1.5))
        }
        guard let app else { return (false, "\(s.appName) isn't on this Mac.") }
        if let no = AX.offLimitsReason(app) { return (false, no) }
        await Reach.activate(app)
        switch s.kind {
        case .click:
            if let stop = Reach.begin() { return (false, stop) }
            if let label = s.label, !label.isEmpty {
                for _ in 0..<6 { // it may still be loading
                    let hits = AX.find(label, in: app, limit: 12)
                    let same = hits.filter { $0.role == s.role && AX.norm($0.label) == AX.norm(label) }
                    if let f = nearest(same, to: s.spot, in: app) ?? hits.first(where: { $0.score >= 80 }) {
                        let said = await Reach.press(f)
                        return (said.hasPrefix("Clicked"), said)
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                    if Reach.stopped { return (false, Reach.stoppedLine) }
                }
                return (false, "Couldn't find “\(label)” in \(s.appName).")
            }
            guard let spot = s.spot, let w = AX.frontWindow(of: app), let wf = AX.frame(w) else { return (false, "Couldn't find where to click in \(s.appName).") }
            let p = CGPoint(x: wf.minX + spot.x * wf.width, y: wf.minY + spot.y * wf.height)
            await Reach.show(CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28), warn: true)
            // Something with no name could be anything, so she asks.
            guard await Reach.confirm("Click here in \(s.appName)") else { Reach.spotlight.hide(); return (false, "They said not now.") }
            await Reach.activate(app)
            Reach.passThrough { Keys.click(at: p) }
            Reach.spotlight.hide(after: 0.4)
            return (true, "Clicked.")
        case .menu:
            if let stop = Reach.begin() { return (false, stop) }
            guard let path = s.label, let f = AX.findMenu(path, in: app).first else { return (false, "\(s.appName) has no menu item \(s.label ?? "").") }
            let said = await Reach.press(f)
            return (said.hasPrefix("Clicked"), said)
        case .type:
            let said = await Reach.type(s.label ?? "", into: "")
            return (said.hasPrefix("Typed"), said)
        case .keys:
            let said = await Reach.keys(s.label ?? "")
            return (said.hasPrefix("Pressed"), said)
        }
    }
}

/// Watches while you do a task once. Only clicks and keys in other apps count; Code Cat's own windows, password boxes,
/// and password or permission windows are skipped.
@MainActor
final class Teacher {
    private weak var pet: Pet?
    private(set) var recording = false
    private var steps: [Lesson.Step] = []
    private var typed = "", typedIn: NSRunningApplication?
    private var monitors: [Any] = []

    init(pet: Pet) { self.pet = pet }

    func start() {
        guard let pet, !recording else { return }
        guard Advanced.ready(.hands, pet.store) else {
            pet.play(.sad)
            return pet.say("To learn by watching, I need Click and type for you, in Settings > Advanced.", offers: [.init(title: "Open Advanced") { [weak pet] in pet?.openAdvanced() }])
        }
        steps = []; typed = ""; typedIn = nil; recording = true
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.clicked(at: NSEvent.mouseLocation) }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            let code = e.keyCode, chars = e.characters ?? "", plain = e.charactersIgnoringModifiers ?? "", mods = e.modifierFlags
            MainActor.assumeIsolated { self?.pressed(code, chars, plain, mods) }
        }) { monitors.append(m) }
        if let app = AX.frontApp() { Task { _ = await Reach.mayWork(in: app) } } // asked before the first step, not in the middle
        pet.play(.curious)
        pet.say("Show me! Do the task once and I'll watch. Click Done, or click me, when you're finished.", offers: [
            .init(title: "Done", stays: true) { [weak self] in self?.finish(save: true) },
            .init(title: "Cancel", stays: true) { [weak self] in self?.finish(save: false) }])
    }

    private func count() {
        guard let pet, recording else { return }
        pet.bubble.model.answer = "Watching… \(steps.count) step\(steps.count == 1 ? "" : "s") so far. Click Done, or click me, when you're finished."
    }

    private static let clickable: Set<String> = ["AXButton", "AXMenuItem", "AXMenuBarItem", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
                                                 "AXTextField", "AXTextArea", "AXComboBox", "AXCell", "AXRow", "AXTab", "AXDisclosureTriangle", "AXSlider"]

    private func clicked(at p: CGPoint) {
        guard recording else { return }
        guard var e = AX.element(at: p) else { return askAbout(p) }
        let pid = AX.pid(e)
        guard pid != getpid(), let app = NSRunningApplication(processIdentifier: pid), AX.offLimitsReason(app) == nil else { return }
        flushTyping()
        // Text or a picture inside a button: the button is what was clicked.
        for _ in 0..<3 where !Self.clickable.contains(AX.role(e)) {
            guard let up = AX.element(e, "AXParent"), Self.clickable.contains(AX.role(up)) || AX.role(up) == "AXGroup" else { break }
            e = up
        }
        let role = AX.role(e), id = app.bundleIdentifier ?? "", name = app.localizedName ?? "an app"
        if role == "AXMenuItem" {
            let path = menuPath(e)
            if let last = steps.last, last.kind == .click, last.role == "AXMenuBarItem", last.app == id { steps.removeLast() } // the menu it opened
            steps.append(.init(kind: .menu, app: id, appName: name, label: path))
        } else {
            let label = AX.label(e)
            let spot = AX.windowOf(e).flatMap(AX.frame).map { CGPoint(x: (p.x - $0.minX) / $0.width, y: (p.y - $0.minY) / $0.height) }
            if !label.isEmpty || spot != nil { steps.append(.init(kind: .click, app: id, appName: name, role: role, label: label.isEmpty ? nil : label, spot: spot)) }
        }
        count()
    }

    /// She couldn't see what was clicked. If that's because the app isn't allowed yet, the Mac asks, and they do that step again.
    private func askAbout(_ p: CGPoint) {
        guard let pet, let w = pet.windowsNow().first(where: { $0.frame.contains(p) }), !AX.mayUse(w.app), let app = Reach.running(w.app) else { return }
        Task { @MainActor in
            let ok = await Reach.mayWork(in: app)
            guard recording else { return }
            let name = app.localizedName ?? "that app"
            pet.bubble.model.answer = ok ? "Thanks! I can see \(name) now. Do that last step again." : "I can't see what you do in \(name) until your Mac allows it."
        }
    }

    /// "File > Export > PDF…", climbing from the item to the menu bar.
    private func menuPath(_ item: AXUIElement) -> String {
        var names: [String] = [], e: AXUIElement? = item
        for _ in 0..<8 {
            guard let x = e else { break }
            let r = AX.role(x)
            if r == "AXMenuItem" || r == "AXMenuBarItem", let t = AX.string(x, "AXTitle") { names.append(t) }
            if r == "AXMenuBarItem" || r == "AXMenuBar" { break }
            e = AX.element(x, "AXParent")
        }
        return names.reversed().joined(separator: " > ")
    }

    private static let special: [UInt16: String] = [UInt16(kVK_Return): "return", UInt16(kVK_ANSI_KeypadEnter): "enter", UInt16(kVK_Tab): "tab",
                                                   UInt16(kVK_Escape): "escape", UInt16(kVK_Delete): "delete", UInt16(kVK_ForwardDelete): "forwarddelete",
                                                   UInt16(kVK_LeftArrow): "left", UInt16(kVK_RightArrow): "right", UInt16(kVK_UpArrow): "up", UInt16(kVK_DownArrow): "down",
                                                   UInt16(kVK_PageUp): "pageup", UInt16(kVK_PageDown): "pagedown", UInt16(kVK_Home): "home", UInt16(kVK_End): "end"]

    private func pressed(_ code: UInt16, _ chars: String, _ plain: String, _ mods: NSEvent.ModifierFlags) {
        guard recording, !IsSecureEventInputEnabled() else { return }
        guard let app = AX.frontApp(), app.processIdentifier != getpid(), AX.offLimitsReason(app) == nil else { return }
        if let f = AX.focused(in: app), AX.isSecure(f) { return } // never a password
        let held = mods.intersection([.command, .control, .option])
        if held.isEmpty, code == UInt16(kVK_Delete), !typed.isEmpty { typed.removeLast(); return }
        if !held.isEmpty || Self.special[code] != nil {
            flushTyping()
            var words: [String] = []
            if mods.contains(.control) { words.append("control") }
            if mods.contains(.option) { words.append("option") }
            if mods.contains(.shift) { words.append("shift") }
            if mods.contains(.command) { words.append("command") }
            words.append(Self.special[code] ?? plain.lowercased())
            let combo = words.joined(separator: "+")
            guard Keys.parse(combo) != nil else { return }
            steps.append(.init(kind: .keys, app: app.bundleIdentifier ?? "", appName: app.localizedName ?? "an app", label: combo))
            return count()
        }
        guard !chars.isEmpty, chars.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return }
        if typedIn?.processIdentifier != app.processIdentifier { flushTyping(); typedIn = app }
        typed += chars
    }

    private func flushTyping() {
        guard !typed.isEmpty, let app = typedIn else { typed = ""; return }
        steps.append(.init(kind: .type, app: app.bundleIdentifier ?? "", appName: app.localizedName ?? "an app", label: typed))
        typed = ""
        count()
    }

    func finish(save: Bool) {
        guard let pet, recording else { return }
        flushTyping()
        recording = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard save else { return pet.say("Okay, I forgot that one.") }
        guard !steps.isEmpty else { pet.play(.sad); return pet.say("I didn't see any steps, so there's nothing to keep.") }
        let a = NSAlert()
        a.messageText = "What should I call this?"
        a.informativeText = "\(steps.count) step\(steps.count == 1 ? "" : "s"). Ask me to do it again by name, or right-click me and choose Lessons."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Like Export as PDF"
        a.accessoryView = field
        a.addButton(withTitle: "Save")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = field
        NSApp.activate()
        let name = field.stringValue
        guard a.runModal() == .alertFirstButtonReturn else { return pet.say("Okay, I forgot that one.") }
        let typedName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let keep = typedName.isEmpty ? (name.isEmpty ? "Lesson \(Lessons.saved().count + 1)" : name) : String(typedName.prefix(60))
        Lessons.add(Lesson(name: keep, steps: steps))
        pet.play(.jump)
        pet.say("Got it! Ask me to do “\(keep)”, or right-click me and choose Lessons.")
    }
}

extension Pet {
    @objc func startTeaching() { teacher.start() }
    @objc func toggleTeaching() { teacher.recording ? teacher.finish(save: true) : teacher.start() }

    @objc func runLesson(_ i: NSMenuItem) {
        guard let s = i.representedObject as? String, let l = Lessons.saved().first(where: { $0.id.uuidString == s }) else { return }
        Lessons.runFromMenu(l)
    }

    @objc func forgetLesson(_ i: NSMenuItem) {
        guard let s = i.representedObject as? String, let id = UUID(uuidString: s) else { return }
        Lessons.forget(id)
    }
}
