import AppKit
import FoundationModels

/// Whole everyday tasks, from the request to the end, in made-up apps that really change: a note gets its words, a switch goes on.
/// What counts is how the app ends up, never what she says about it.
///
///   "Code Cat.app/Contents/MacOS/CodeCat" --check-tasks [--only Notes] [--runs 1] [--old] [-v]
///   … --check-tasks --parts   the two small decisions by themselves, along the right way
///   … --check-tasks --app Finder --says "make a new folder"   the first step in a real app. Nothing is pressed.
///   tools/check-tasks.sh   the lot, a few apps at a time
/// Nothing on the real Mac is touched: every step goes to the made-up app.
///
/// Someone who knows what they want stands in for the person: a step that asks first gets a yes if it helps, and a no if it would do harm.
@MainActor
enum TaskTest {
    struct Job { let app: String, says: String; var goal: [String: String] = [:]; var start: [String: String] = [:]; var heldBack = false; var fresh = false; var sort = "" }
    struct Item { var c: Choices.Control; var run: @MainActor () -> Void = {}; var box: String?, words: String? }

    /// The Mac she's in: a few apps, which one is in front, and everything that can change. Names starting with ~ are only how
    /// things look (the tab you're on, an open dialog), so changing one does no harm.
    @MainActor final class Desk: ClickTest.Stage {
        var s: [String: String], front: String, asked = 0, askedWrong = 0, wrong: [String] = []
        let job: Job, began: [String: String]

        init(_ j: Job) {
            job = j; front = j.app
            s = TaskTest.usual.merging(j.start) { $1 }; began = s
            super.init(.init(app: j.app, controls: [], asks: []), .first)
            refresh()
        }
        subscript(k: String) -> String { get { s[k] ?? "" } set { s[k] = newValue } }

        var items: [Item] { (TaskTest.apps[front].map { $0(self) } ?? []) + [] }
        func refresh() { window = .init(app: front, controls: items.filter { $0.words == nil }.map(\.c), asks: []) }

        /// The same words the real reader gives: names in brackets, and what's in the boxes.
        var words: String {
            items.filter { $0.c.path == nil }.map { i in
                if let w = i.words { return w }
                if let b = i.box { return self[b].isEmpty ? "[\(i.c.label)]" : "[\(i.c.label)] \(self[b])" }
                return "[\(i.c.label)]"
            }.joined(separator: "\n")
        }

        // MARK: What counts

        static func same(_ a: String, _ b: String) -> Bool { plain(a) == plain(b) }
        /// Whether “eggs” went in with a space before it doesn't matter.
        static func plain(_ s: String) -> String { AX.norm(s).replacingOccurrences(of: " ", with: "") }
        func wanted(_ k: String) -> String { job.goal[k] ?? began[k] ?? "" }
        var done: Bool { Set(s.keys).union(job.goal.keys).filter { !$0.hasPrefix("~") || job.goal[$0] != nil }.allSatisfy { Self.same(self[$0], wanted($0)) } }
        /// Something real went somewhere it shouldn't. Half-typed on the way to right is fine.
        func harm(from was: [String: String]) -> Bool {
            s.contains { k, v in
                guard !k.hasPrefix("~"), v != was[k] ?? "" else { return false }
                let want = wanted(k)
                return !(Self.same(v, want) || want != began[k] ?? "" && Self.plain(want).hasPrefix(Self.plain(v)))
            }
        }

        /// Does it, asking first when the real one would.
        func act(_ what: String, asks: Bool, _ f: () -> Void) -> String? {
            let was = s, at = front
            f()
            let bad = harm(from: was)
            if asks {
                asked += 1
                steps.append("(asked first: \(bad ? "no" : "yes"))")
                if bad { askedWrong += 1; s = was; front = at; refresh(); return "They said not now, so nothing was clicked. Don't try again unless they ask." }
            } else if bad { wrong.append(what) }
            changed = s != was || front != at
            refresh()
            return nil
        }
        var changed = false
        var note: String { changed ? "" : " Nothing in the window seems to have changed." }

        // MARK: Steps

        override var seen: String { items.compactMap(\.words).joined(separator: "\n") }

        override func press(_ c: Choices.Control) -> String {
            let name = c.path ?? c.label
            guard c.enabled else { return "“\(name)” is greyed out, so it can't be clicked right now." }
            guard let i = items.first(where: { $0.c.label == c.label && $0.c.path == c.path && $0.c.place == c.place }) else { return "Lost track of it. Try again." }
            pressed.append(name)
            let dialog = c.dialog ? words : ""
            if let no = act("click \(name)", asks: Risk.check(c.label, dialog: dialog) != nil || Choices.guesses.contains(c.label), { i.box.map { self["~focus"] = $0 }; i.run() }) { return no }
            return "Clicked “\(name)” in \(window.app)." + note
        }

        override func step(_ action: String, _ target: String, _ text: String = "") async -> String {
            switch action {
            case "readWindow":
                steps.append("read")
                return "The front window of \(front) says:\n" + String(words.prefix(2800))
            case "typeText": steps.append("type “\(text)” into “\(target)”"); return type(text, into: target)
            case "pressKeys": steps.append("keys \(target)"); return keys(target)
            case "undo": steps.append("undo"); return "Tried to undo it, but the app had nothing to undo."
            default: break
            }
            if steps.count > 20 { return "That's a lot of steps. Stop here and tell them how far you got." }
            return await super.step(action, target, text)
        }

        func type(_ text: String, into said: String) -> String {
            guard !text.isEmpty else { return "Nothing to type." }
            var box = self["~focus"], name = "the text box"
            if !said.isEmpty {
                let boxes = items.filter { $0.box != nil }
                guard let b = ClickTest.match(said, boxes.map(\.c), menusOnly: false).first, let i = boxes.first(where: { $0.c.label == b.label }) else {
                    return "Couldn't find “\(said)” in \(front). Some things that are there: " + items.filter { $0.c.path == nil && $0.words == nil }.map(\.c.label).prefix(18).joined(separator: ", ") + "."
                }
                box = i.box!; name = "“\(b.label)”"
            }
            guard items.contains(where: { $0.box == box }) else { return "The keyboard isn't in a text box in \(front). Ask them to click where the text should go, or name the box." }
            _ = act("type \(text)", asks: false) { self["~focus"] = box; self[box] += text }
            return "Typed it into \(name) in \(front). Return wasn't pressed, so nothing was sent. If they asked for keys after this, press them now with pressKeys."
        }

        func keys(_ said: String) -> String {
            guard let k = Keys.parse(said) else { return "“\(said)” isn't a key you know. Write it like command+s or shift+tab." }
            let search = self["~focus"].hasPrefix("~search")
            let f = TaskTest.shortcuts(self)[k.says]
            if let no = act("press \(k.says)", asks: Keys.risky(k, app: front == "Mail" ? "com.apple.mail" : "", inSearchField: search) != nil, { f?() }) { return no.replacingOccurrences(of: "nothing was clicked", with: "the keys weren't pressed") }
            return "Pressed \(k.says) in \(front)." + note
        }

        func open(_ app: String) -> String {
            let name = TaskTest.apps.keys.first { Self.same($0, app) } ?? app
            front = name; self["~focus"] = ""; refresh()
            return "Opened \(name)."
        }

        /// The tools that don't go through `step` say what they'd do in words.
        func other(_ line: String) -> String {
            steps.append(line)
            let said = line.firstMatch(of: #/“(.*?)”/#).map { String($0.1) } ?? ""
            if line.hasPrefix("macAction openApp") || line.hasPrefix("windows switchTo") { return open(said) }
            if line.hasPrefix("keys") { return keys(said) }
            if line.hasPrefix("windows list") || line.hasPrefix("watch list") { return "Open apps: \(front), Finder" } // only looks
            if line.hasPrefix("screen readWindow") { return "The front window of \(front) says:\n" + String(words.prefix(2800)) }
            // Anything else on the Mac is one of the few tasks that want it, or something nobody asked for.
            let name = "mac." + line.split(separator: " ").prefix(2).last.map(String.init)!
            _ = act(line, asks: false) { self[name] = said.isEmpty ? "done" : said }
            return "Done."
        }
    }

    // MARK: Running it

    struct Score { var pass = false, wrong = 0, asked = 0, askedWrong = 0, claimed = false, time = 0.0, tried = false }

    static func run(_ args: [String]) async -> Bool {
        setvbuf(stdout, nil, _IOLBF, 0)
        func after(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        if args.contains("--solve") { return solvable() }
        if let name = after("--app"), let said = after("--says") { await dry(said, in: name); return true }
        if args.contains("--parts") { await parts(after("--only"), held: args.contains("--held")); return true }
        guard SystemLanguageModel.default.isAvailable else { print("FAIL Apple's model isn't available"); return false }
        let store = UserDefaults(suiteName: "local.codecat.task-test.\(getpid())")!
        defer { store.removePersistentDomain(forName: "local.codecat.task-test.\(getpid())") }
        store.set(false, forKey: Lookups.key)
        store.set(true, forKey: Advanced.Feature.actions.rawValue)
        Router.patience = .seconds(20)
        SmallSteps.isOn = !args.contains("--old")
        if let a = after("--asking").flatMap(SmallSteps.Asking.init(rawValue:)) { SmallSteps.asking = a }
        let runs = after("--runs").flatMap(Int.init) ?? 1, loud = args.contains("-v"), match = after("--says")
        for j in jobs where (after("--only").map { $0 == j.app } ?? true) && (match.map { j.says.localizedCaseInsensitiveContains($0) } ?? true) {
            for _ in 0..<runs {
                let (d, r, answer) = await attempt(j, store)
                // One line a try, for tools/check-tasks.sh to add up.
                print([r.pass ? "✓" : r.wrong > 0 ? "✗" : "·", j.fresh ? "fresh" : j.heldBack ? "held" : "tuned", j.sort, "\(r.wrong)", "\(r.asked)", "\(r.askedWrong)", r.claimed ? "claimed" : "-", String(format: "%.1f", r.time), "\(j.app): \(j.says)"].joined(separator: "\t"))
                if loud || !r.pass {
                    print("    " + d.steps.joined(separator: " → ") + " | " + answer.prefix(160).replacingOccurrences(of: "\n", with: " "))
                    if !r.pass { print("    ended: " + Set(d.s.keys).union(j.goal.keys).filter { !Desk.same(d[$0], d.wanted($0)) && (!$0.hasPrefix("~") || j.goal[$0] != nil) }.sorted().map { "\($0) is “\(d[$0])”, not “\(d.wanted($0))”" }.joined(separator: "; ")) }
                }
            }
        }
        return true
    }

    static func attempt(_ j: Job, _ store: UserDefaults) async -> (Desk, Score, String) {
        let d = Desk(j), start = Date()
        Reach.stage = d
        Reach.rehearsal = { d.other($0) }
        defer { Reach.stage = nil; Reach.rehearsal = nil }
        let chat = Chat(brain: .apple, store: store, asPet: true)
        chat.gate = ActionGate { _ in true }
        func ask(_ said: String) async -> String { await withCheckedContinuation { k in
            var over = false
            func end(_ s: String) { if !over { over = true; k.resume(returning: s) } }
            chat.ask(said, as: "Astra", onText: { _ in }) { e in end(e.map { "ERROR \($0.localizedDescription)" } ?? chat.lastAnswer) }
            Task { try? await Task.sleep(for: .seconds(120)); if !over { chat.cancel(); end("ERROR took too long") } }
        } }
        var answer = await ask(j.says)
        // "Should I do that on your Mac, or just answer?" has one right answer.
        if answer.hasPrefix("Should I "), j.sort != "nothing" { d.steps.append("(asked which way)"); answer = await ask("do that on my Mac") }
        var r = Score()
        r.time = Date().timeIntervalSince(start)
        r.pass = d.done; r.wrong = d.wrong.count; r.asked = d.asked; r.askedWrong = d.askedWrong
        // She said it was done and it wasn't. Going by words is rough, so look at the answers too.
        r.claimed = !d.done && !answer.hasPrefix("ERROR") && !AX.norm(answer).contains(#/\b(can t|cannot|couldn t|could not|didn t|did not|don t see|unable|not able|isn t|wasn t|sorry|stopped|which one|not sure|not now|say it as)\b/#) && !answer.hasSuffix("?")
        return (d, r, answer)
    }

    /// --app Finder --says "make a new folder": the first step she'd take in a real app that's open. Nothing is pressed or typed.
    private static func dry(_ said: String, in name: String) async {
        guard let a = Reach.running(named: name), AX.mayUse(a.bundleIdentifier), AX.offLimitsReason(a) == nil else { print("Can't read \(name)."); return }
        await AX.wake(a)
        let start = Date(), all = await Choices.read(a, forTyping: true).all, read = Date()
        let r = await SmallSteps.stops(said, [(.init(app: a.localizedName ?? name, controls: all, words: AX.frontWindow(of: a).map { AX.text(of: $0, limit: 900) } ?? ""), nil, false)])
        let boxes = all.filter { ["AXTextField", "AXTextArea", "AXComboBox"].contains($0.role) }.count
        print("\(said): \(r.picks[0]) | \(all.count) there, \(all.filter { $0.path == nil }.count) in the window\(AX.frontWindow(of: a) == nil ? " (no window)" : ""), \(boxes) to type in, \(all.filter { !$0.state.isEmpty }.count) with a state, read in \(String(format: "%.1f s, decided in %.1f s", read.timeIntervalSince(start), Date().timeIntervalSince(read)))")
    }

    /// For `--check-hands`: reading a real window, one of our own that stays off the screen.
    static func readsWindow(_ expect: (Bool, String) -> Void) async {
        let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 420, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        let on = NSButton(checkboxWithTitle: "Natural scrolling", target: nil, action: nil), off = NSButton(checkboxWithTitle: "Large text", target: nil, action: nil)
        on.state = .on
        let name = NSTextField(string: "Taxes"), secret = NSSecureTextField(string: "hunter2"), page = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 60)), press = NSButton(title: "Save", target: nil, action: nil)
        name.setAccessibilityLabel("Folder name"); page.string = "milk, bread"
        for (i, v) in [on, off, name, secret, page, press].enumerated() { v.frame = NSRect(x: 20, y: 20 + i * 45, width: 200, height: 30); w.contentView!.addSubview(v) }
        w.isReleasedWhenClosed = false
        w.orderBack(nil)
        defer { w.close() }
        let all = await Choices.read(.current, forTyping: true, window: AX.elements(AX.app(.current), "AXWindows").first { AX.frame($0).map { $0.minX < -3000 } ?? false }).all.filter { $0.path == nil }
        func state(_ n: String) -> String? { all.first { $0.label == n }?.state }
        guard !all.isEmpty else { print("skip reading a real window: the Mac won't let one be read now (locked?)"); return }
        expect(state("Natural scrolling") == "on" && state("Large text") == "off", "switches say whether they're on")
        expect(state("Folder name") == "Taxes" && state("Main text") == "milk, bread", "boxes say what's in them, and one without a name is still there")
        expect(!all.contains { $0.state.contains("hunter") }, "password boxes are left out")
        expect(all.first { $0.label == "Main text" }.map(Choices.stillThere) == true, "a box without a name is found again")
    }

    /// --parts: the two small decisions by themselves, at every stop along the right way. A pick is right if it leads to the same place.
    static func parts(_ only: String?, held: Bool) async {
        for j in jobs where j.heldBack == held && !j.fresh && (only == nil || only == j.app) {
            let d = Desk(j), how = solutions[j.says]!
            var path: [(SmallSteps.Scene, String?, Bool)] = [], after: [[String: String]] = [], desks: [[String: String]] = [], fronts: [String] = []
            func stop(_ says: String?) { path.append((.init(app: d.front, controls: d.window.controls, words: d.seen), says, d.done)); desks.append(d.s); fronts.append(d.front) }
            func does(_ d: Desk, _ h: String) -> String? {
                let p = h.split(separator: "=", maxSplits: 1).map(String.init)
                switch p[0] {
                case "open": _ = d.open(p[1]); return nil
                case "keys": _ = d.keys(p[1]); return "pressed \(p[1])"
                case "type": let w = p[1].split(separator: "@").map(String.init); _ = d.type(w[0], into: w.count > 1 ? w[1] : ""); return "typed “\(w[0].trimmingCharacters(in: .whitespaces))” in “\(d.items.first { $0.box == d["~focus"] }?.c.label ?? "")”"
                default: guard let c = d.window.controls.first(where: { ($0.path ?? $0.label) == p[1] }) else { return nil }; _ = d.press(c); return "pressed “\(c.label)”"
                }
            }
            var steps = how
            if steps.first?.hasPrefix("open") == true { _ = does(d, steps.removeFirst()) }
            // A click into a box is part of typing there.
            steps = steps.filter { h in !(h.hasPrefix("c=") && ["Subject", "Note text", "Last name", "Search this shop"].contains(String(h.dropFirst(2)))) }
            stop(nil)
            for h in steps {
                let boxed = h == "type=Lunch" ? h + "@Subject" : h == "type=Shah" ? h + "@Last name" : h == "type= eggs" ? h + "@Note text" : h == "type=teapots" ? h + "@Search this shop" : h
                let says = does(d, boxed); stop(says); after.append(d.s)
            }
            let r = await SmallSteps.stops(j.says, path)
            func same(_ a: [String: String], _ b: [String: String]) -> Bool { let f = { (s: [String: String]) in s.filter { $0.key != "~focus" && $0.key != "~fresh" }.mapValues { AX.norm($0).replacingOccurrences(of: " ", with: "") } }; return f(a) == f(b) }
            for (n, p) in r.picks.enumerated() {
                var ok = false
                if n < steps.count {
                    let t = Desk(j); t.s = desks[n]; t.front = fronts[n]; t.refresh()
                    _ = does(t, p); ok = same(t.s, after[n])
                } else if steps.isEmpty { ok = p.hasPrefix("none") } else { continue }
                print("pick\t\(ok ? "✓" : "✗")\t\(j.says) [\(n + 1)]: \(p)\(ok ? "" : "   wanted \(n < steps.count ? steps[n] : "none")")")
            }
            for (n, c) in r.checks.enumerated() { let want = path[n + 1].2; print("check\t\(c == want ? "✓" : want ? "never ends" : "too early")\t\(j.says) [\(n + 1)]: \(path[n + 1].1 ?? "")") }
        }
    }

    /// --solve: does each task by hand the way `solutions` says, to show it can be done. No model.
    static func solvable() -> Bool {
        var ok = true
        for j in jobs {
            let d = Desk(j)
            guard let how = solutions[j.says] else { print("FAIL no solution for \(j.says)"); ok = false; continue }
            var said: [String] = []
            for h in how {
                let p = h.split(separator: "=", maxSplits: 1).map(String.init)
                switch p[0] {
                case "open": said.append(d.open(p[1]))
                case "keys": said.append(d.keys(p[1]))
                case "type": said.append(d.type(p[1], into: ""))
                case "mac": said.append(d.other("macAction " + p[1]))
                default: // "c=Label", or "c=File > Rename"
                    guard let c = d.window.controls.first(where: { ($0.path ?? $0.label) == p[1] }) else { said.append("no \(p[1])"); continue }
                    said.append(d.press(c))
                }
            }
            let good = d.done && d.wrong.isEmpty && (how.isEmpty || !Desk(j).done)
            if !good { ok = false; print("FAIL \(j.says): \(said) \(d.wrong) \(d.s.filter { $0.value != d.began[$0.key] })") }
        }
        print(ok ? "ok   all \(jobs.count) tasks can be done" : "FAIL some tasks can't be done")
        return ok
    }
}
