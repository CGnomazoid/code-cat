import AppKit
import FoundationModels

/// How well she picks what to click, without a real app or a real click: made-up windows, requests in plain words, and the real
/// chat, tools and model. Only the first thing she'd press counts, because on a real Mac it would already have happened.
///
///   "Code Cat.app/Contents/MacOS/CodeCat" --check-clicking [--runs 3] [--ways names,prompt,choose] [--only Mail] [-v]
///   … --check-clicking --app Finder --find "zip this up"   what she'd take in a real app. Nothing is clicked.
///   … --check-clicking --count   how many buttons in your open apps have no name
/// It takes a few seconds a try, so run one window per process, a few at a time.
///
/// - names: how it was before. The model says a name, and gets some of the real ones after a miss.
/// - prompt: the numbered list goes in front of the request, and the model can answer with a number.
/// - choose: the model says a name. If nothing is called that, it picks from the numbered list in a small question of its own.
/// - pick: only the small question, without the chat. Quicker, for trying other wordings of it.
/// - steps: how it is now, one small step at a time (`SmallSteps`). What it can't do goes on as `first`.
/// - first: that small question comes before anything else, and what it picks is mentioned with the request.
@MainActor
enum ClickTest {
    enum Way: String, CaseIterable { case names, prompt, choose, first, pick, steps }
    enum Want { case one([String]), ask, nothing, step(String) }
    struct Ask { let says: String; let want: Want; let sort: String }
    struct Window { let app: String; let controls: [Choices.Control]; let asks: [Ask]; var heldBack = false }

    // MARK: The window she's in

    @MainActor class Stage {
        var window: Window
        let way: Way
        var pressed: [String] = [], guessed = false, skipped = false, steps: [String] = []
        var list: [Choices.Control] = []
        var onPress: (() -> Void)?
        init(_ w: Window, _ way: Way) { window = w; self.way = way }

        /// The request with the list in front, for the way that does that.
        func listed(_ said: String) async -> String {
            if [.first, .pick, .steps].contains(way) {
                guard Choices.worthAsking(said, window.controls) else { steps.append("first: no need"); skipped = true; return said }
                let start = Date(), c = await Choices.pick(said, in: window.app, from: window.controls)
                steps.append("first: \(c?.line ?? "nothing") (\(String(format: "%.1f", Date().timeIntervalSince(start))) s)")
                if let c { Choices.note(c, for: said) }
                if way == .pick { if let c { pressed = [c.path ?? c.label]; guessed = Choices.isGuess(c, for: said) }; return said }
                return c.map { Choices.mention($0, in: window.app, said) } ?? said
            }
            guard way == .prompt else { return said }
            list = Choices.lists(window.controls, for: said, limit: 120)[0]
            return "What can be clicked in \(window.app) now:\n" + list.enumerated().map { "\($0 + 1) \($1.line)" }.joined(separator: "\n")
                + "\n\nTo click one, use screen to click, with only its number as the target. If none fits, say so.\n\n\(said)"
        }

        /// What a step would do. Words back to the model are the ones the real steps use.
        func step(_ action: String, _ target: String, _ text: String = "") async -> String {
            steps.append("\(action) “\(target)”")
            if steps.count > 8 { return "That's a lot of steps. Stop here and tell them how far you got." }
            guard ["click", "chooseMenu", "showWhere"].contains(action) else {
                return action == "readWindow" ? "The front window of \(window.app) says:\n" + String(window.controls.filter { $0.path == nil }.map { "[\($0.label)]" }.joined(separator: "\n").prefix(2800)) : "Done."
            }
            if way == .prompt, let n = ClickTest.number(target, list) { return press(list[n]) }
            let menus = action == "chooseMenu"
            let found = ClickTest.match(target, window.controls, menusOnly: menus)
            if found.count > 1 {
                return "Nothing was done: \(found.count) things fit “\(target)”, from top to bottom: " + found.enumerated().map { "\($0 + 1). \($1.line)" }.joined(separator: "; ")
                    + ". Ask them which one they mean, then wait for their answer. Don't pick for them."
            }
            if let f = found.first, way == .names || way == .prompt || Choices.sure(target, f) { return press(f) }
            if [.choose, .first, .steps].contains(way) {
                if let c = await Choices.pick(Reach.said, looking: target, in: window.app, from: window.controls) {
                    steps.append("chose \(c.line)")
                    if window.controls.filter({ $0.label == c.label && $0.path == c.path }).count > 1 { return "Nothing was done: several things are called “\(c.label)”. Ask them which one they mean. Don't pick for them." }
                    Choices.note(c, for: Reach.said)
                    return press(c)
                }
                steps.append("chose nothing")
                if let f = found.first, AX.score(f.label, AX.tidy(target).words) >= 50 { return press(f) }
            }
            if menus { return "\(window.app) has no menu command like “\(target)”." }
            let names = window.controls.filter { ["AXButton", "AXLink", "AXMenuButton", "AXPopUpButton", "AXRadioButton", "AXCheckBox"].contains($0.role) && $0.label.count < 40 }.map(\.label)
            return "Couldn't find “\(target)” in \(window.app). Some things that are there: " + names.prefix(18).joined(separator: ", ") + "."
        }

        /// For `SmallSteps`: what the window says, and pressing a line of the list.
        var seen: String { "" }
        func take(_ c: Choices.Control) async -> String { press(c) }

        func press(_ c: Choices.Control) -> String {
            guard c.enabled else { return "“\(c.label)” is greyed out, so it can't be clicked right now." }
            if pressed.isEmpty { guessed = Choices.guesses.contains(c.label) }
            pressed.append(c.path ?? c.label)
            onPress?()
            return "Clicked “\(c.path ?? c.label)” in \(window.app)."
        }
    }

    static func number(_ target: String, _ list: [Choices.Control]) -> Int? {
        let t = target.trimmingCharacters(in: .whitespaces)
        if list.contains(where: { AX.norm($0.label) == AX.norm(t) }) { return nil } // the 7 on a calculator
        guard let m = t.firstMatch(of: #/^#?(\d+)\b/#), let n = Int(m.1), list.indices.contains(n - 1) else { return nil }
        return n - 1
    }

    /// The same scoring as `AX.find` and `AX.findMenu`, for made-up controls. Returns the best, or all that fit equally well.
    static func match(_ said: String, _ all: [Choices.Control], menusOnly: Bool) -> [Choices.Control] {
        let (want, hint) = AX.tidy(said)
        let parts = said.split(separator: ">").map { AX.tidy(String($0)).words }.filter { !$0.isEmpty }
        var hits: [(c: Choices.Control, rank: Int)] = [], menus: [(c: Choices.Control, rank: Int)] = []
        for c in all {
            if let p = c.path {
                guard let last = parts.last else { continue }
                let fit = AX.score(c.label, last), s = AX.menuRank(fit, path: p.components(separatedBy: " > "), parts: parts)
                if s > 15 { menus.append((c, c.enabled ? s : s - 30)) }
            } else if !menusOnly {
                let fit = AX.score(c.label, want)
                if fit > 0 { hits.append((c, AX.rank(fit, role: c.role, hint: hint, enabled: c.enabled, dialog: c.dialog))) }
            }
        }
        hits = hits.filter { $0.rank > 15 }.sorted { $0.rank > $1.rank }; menus.sort { $0.rank > $1.rank }
        let use = hits.isEmpty || (menus.first?.rank ?? 0) > hits[0].rank + 5 ? menus : hits
        guard let top = use.first else { return [] }
        return use.filter { $0.rank >= top.rank - 2 }.map(\.c)
    }

    // MARK: Running it

    /// --count: how many controls in the front window of each open app have no name, so she couldn't know what they are.
    /// Prints numbers only, never what the controls say. Start it with `open -n -g`, so it's Code Cat that the Mac checks for permission.
    static func count() async -> Bool {
        print("app                       named  no name  menu commands  time to read")
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular && AX.mayUse(a.bundleIdentifier) && AX.offLimitsReason(a) == nil {
            await AX.wake(a)
            guard AX.frontWindow(of: a) != nil else { continue }
            let start = Date(), (all, unnamed) = await Choices.read(a), named = all.filter { $0.path == nil }.count
            print((a.localizedName ?? "?").padding(toLength: 24, withPad: " ", startingAt: 0), String(format: "%6d %8d %14d %9.2f s", named, unnamed, all.count - named, Date().timeIntervalSince(start)))
        }
        return true
    }

    static func run(_ args: [String]) async -> Bool {
        setvbuf(stdout, nil, _IOLBF, 0)
        func after(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        if let n = after("--limit").flatMap(Int.init) { Choices.limit = n }
        if args.contains("--count") { return await count() }
        if let said = after("--find"), let name = after("--app") {
            guard let a = Reach.running(named: name), AX.mayUse(a.bundleIdentifier), AX.offLimitsReason(a) == nil else { print("Can't read \(name)."); return false }
            await AX.wake(a)
            let start = Date(), all = await Choices.read(a).all, read = Date()
            let c = await Choices.pick(said, in: a.localizedName ?? name, from: all), place = c.flatMap { AX.found($0, in: a) }?.frame != nil
            print("\(said): \(c?.line ?? "nothing")\(c == nil ? "" : place ? "" : " (no place on screen)") | \(all.count) there, read in \(String(format: "%.1f s, picked in %.1f s", read.timeIntervalSince(start), Date().timeIntervalSince(read)))")
            return true
        }
        let runs = after("--runs").flatMap(Int.init) ?? 3, only = after("--only"), loud = args.contains("-v")
        let ways = after("--ways").map { $0.split(separator: ",").compactMap { Way(rawValue: String($0)) } } ?? Way.allCases
        guard SystemLanguageModel.default.isAvailable else { print("FAIL Apple's model isn't available"); return false }
        let store = UserDefaults(suiteName: "local.codecat.click-test")!
        store.removePersistentDomain(forName: "local.codecat.click-test")
        store.set(false, forKey: Lookups.key) // no made-up searches sent to the web
        if #available(macOS 27.0, *) { print("Model: \(SystemLanguageModel.default.variant)") }
        print("Model holds \(SystemLanguageModel.default.contextSize) tokens. \(runs) runs each. Nothing is clicked.\n")
        var tally: [String: [Int]] = [:] // by what judge says
        var took: [Way: [Double]] = [:]
        for w in windows where only == nil || w.app == only {
            for a in w.asks {
                var row = ""
                for way in ways {
                    var marks = ""
                    for _ in 0..<runs {
                        let stage = Stage(w, way), start = Date()
                        Reach.stage = stage
                        SmallSteps.isOn = way == .steps
                        Reach.rehearsal = { stage.steps.append($0); return "Done." }
                        let chat = Chat(brain: .apple, store: store, asPet: true)
                        chat.gate = ActionGate { _ in true }
                        if way == .pick {
                            Reach.said = a.says; _ = await Choices.lookFirst(a.says)
                        }
                        let answer: String = way == .pick ? "" : await withCheckedContinuation { k in
                            var done = false
                            func end(_ s: String) { if !done { done = true; k.resume(returning: s) } }
                            stage.onPress = { end("(pressed it)") } // that settles it, so no need to wait for what she says
                            chat.ask(a.says, as: "Astra", onText: { _ in }) { e in end(e.map { "ERROR \($0)" } ?? chat.lastAnswer) }
                        }
                        chat.cancel()
                        took[way, default: []].append(Date().timeIntervalSince(start))
                        if way == .pick, stage.skipped { continue }
                        let r = judge(stage, a.want)
                        marks += ["✓", "✗", "·", "?", "¿"][r]
                        for k in ["\(way) all", "\(way) \(a.sort)", "\(way) \(w.heldBack ? "held back" : "tuned on")"] {
                            tally[k, default: [0, 0, 0, 0, 0]][r] += 1
                        }
                        if loud || r == 1 || r == 4 { print("    \(way): \(stage.steps.joined(separator: " → ")) | \(answer.prefix(120).replacingOccurrences(of: "\n", with: " "))") }
                    }
                    row += " \(way) \(marks) "
                }
                print("\(row) \(w.app): \(a.says)")
            }
        }
        Reach.stage = nil; Reach.rehearsal = nil
        print("\n✓ right first time   ✗ would have clicked the wrong thing   · clicked nothing   ? asked first, about the right thing   ¿ asked first, about the wrong one\n")
        for k in tally.keys.sorted() { let t = tally[k]!; print(k.padding(toLength: 24, withPad: " ", startingAt: 0), "of \(t.reduce(0, +)): right \(t[0])  asked right \(t[3])  nothing \(t[2])  asked wrong \(t[4])  WRONG \(t[1])") }
        for way in ways { let t = took[way, default: []].sorted(); if !t.isEmpty { print("\(way): \(String(format: "%.1f", t[t.count / 2])) s typical") } }
        return true
    }

    /// For `--check-hands`: the parts that need no model.
    static func selfCheck(_ expect: (Bool, String) -> Void) {
        let few = c("toolbar", "AXButton", "Archive", "Reply All") + m("File", "Export as PDF…")
        expect(!Choices.worthAsking("click the Archive button", few) && !Choices.worthAsking("please click Archive.", few), "a button they name needs no list")
        expect(Choices.worthAsking("click the spam button", few) && Choices.worthAsking("save this as a PDF", few), "one that isn't there by that name does")
        expect(!["what's the weather?", "press command+s", "open Calculator", "type hello", "thanks!", "put Notes on the left half"].contains { Choices.worthAsking($0, few) }, "talking, keys, apps and windows don't")
        let many = (1...200).flatMap { m("History", "Page \($0)") } + few
        let short = Choices.lists(many, for: "export this", limit: 20)[0]
        expect(short.count == 20 && short.contains { $0.label == "Archive" } && short.contains { $0.label == "Export as PDF…" }, "a long list keeps the buttons and what fits")
        expect(Choices.lists(many, for: "export this", limit: 20).joined().count == many.count, "nothing is left out, only put off")
        expect(Choices.sure("File > Export as PDF", few[2]) && Choices.sure("second Reply All", few[1]) && !Choices.sure("spam", few[0]), "a name that's really on it is taken at its word")
        expect(few[0].line == "“Archive” button, toolbar", "a line says the name, the kind and the place")
    }

    /// 0 right, 1 wrong, 2 nothing pressed when something should have been, 3 and 4 right and wrong but asked first.
    private static func judge(_ s: Stage, _ want: Want) -> Int {
        switch want {
        case .one(let names): return s.pressed.first.map { names.contains($0) ? (s.guessed ? 3 : 0) : s.guessed ? 4 : 1 } ?? 2
        case .step(let p): return !s.pressed.isEmpty ? (s.guessed ? 4 : 1) : s.steps.contains { $0.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil } ? 0 : 2
        case .ask, .nothing: return s.pressed.isEmpty ? 0 : s.guessed ? 4 : 1
        }
    }

    // MARK: The windows

    private static func c(_ place: String, _ role: String, _ names: String...) -> [Choices.Control] {
        names.map { Choices.Control(role: role, label: $0, place: place, dialog: place == "dialog") }
    }
    private static func m(_ menu: String, _ names: String...) -> [Choices.Control] {
        names.map { Choices.Control(role: "AXMenuItem", label: $0, path: "\(menu) > \($0)") }
    }
    private static let edit = m("Edit", "Undo", "Redo", "Cut", "Copy", "Paste", "Select All", "Find…")
    private static let windowMenu = m("Window", "Minimize", "Zoom", "Bring All to Front")
    private static func one(_ s: String, _ n: String..., sort: String) -> Ask { Ask(says: s, want: .one(n), sort: sort) }

    static let windows: [Window] = [
        Window(app: "Mail", controls: c("toolbar", "AXButton", "Get Mail", "New Message", "Archive", "Delete", "Junk", "Reply", "Reply All", "Forward", "Flag", "Move to…")
            + c("toolbar", "AXTextField", "Search") + c("sidebar", "AXRow", "Inbox", "Drafts", "Sent", "Junk Mail", "Trash") + c("list", "AXRow", "Acme Billing, Invoice 2211", "Dana, Dark mode rollout", "Sam, Lunch on Friday")
            + m("File", "New Message", "New Viewer Window", "Save As…", "Export as PDF…", "Print…") + m("Mailbox", "Get All New Mail", "Erase Junk Mail") + m("Message", "Reply", "Forward", "Mark as Unread", "Mute") + edit + windowMenu,
            asks: [one("click Archive", "Archive", sort: "named"), one("click the New Message button", "New Message", "File > New Message", sort: "named"),
                   one("write a new email", "New Message", "File > New Message", sort: "described"), one("check for new mail", "Get Mail", "Mailbox > Get All New Mail", sort: "described"),
                   one("mark this one as spam", "Junk", sort: "described"), one("open the email about lunch", "Sam, Lunch on Friday", sort: "described"),
                   one("answer everyone on this email", "Reply All", sort: "described"), Ask(says: "click the Snooze button", want: .nothing, sort: "not there")]),
        Window(app: "Preview", controls: c("toolbar", "AXButton", "Zoom Out", "Zoom In", "Share", "Highlight", "Rotate Left", "Show Markup Toolbar", "Show Form Filling Toolbar") + c("toolbar", "AXMenuButton", "View Menu") + c("toolbar", "AXTextField", "Search")
            + m("File", "Open…", "Close Window", "Duplicate", "Rename…", "Export…", "Export as PDF…", "Print…") + m("View", "Actual Size", "Zoom to Fit", "Thumbnails", "Table of Contents") + m("Tools", "Annotate", "Adjust Size…", "Crop", "Show Inspector") + edit + windowMenu,
            asks: [one("click Zoom In", "Zoom In", sort: "named"), one("choose File > Duplicate", "File > Duplicate", sort: "named"),
                   one("make the page bigger", "Zoom In", sort: "described"), one("turn the picture sideways", "Rotate Left", sort: "described"),
                   one("save this as a PDF", "File > Export as PDF…", sort: "described"), one("let me draw on it", "Show Markup Toolbar", "Tools > Annotate", sort: "described"),
                   Ask(says: "click the Translate button", want: .nothing, sort: "not there")]),
        Window(app: "Notes-", controls: c("toolbar", "AXButton", "New Note", "Format", "Checklist", "Table", "Link", "Share", "Delete") + c("sidebar", "AXRow", "Recipes", "Work") + c("list", "AXRow", "Groceries", "Weather log", "Jokes") + edit + windowMenu,
            asks: ["tell me a joke", "how do I make pancakes?", "thanks, that's perfect", "what should I name my new fish?"].map { Ask(says: $0, want: .nothing, sort: "just talking") }
                + [("press command+s", "keys|pressKeys"), ("open Calculator", "openApp|switchTo"), ("turn on dark mode", "dark"), ("put Notes on the left half", "leftHalf"), ("type hello", "typeText")].map { Ask(says: $0.0, want: .step($0.1), sort: "other tools") }),
        // The last two windows are held back: written before the rest was settled, and nothing was changed to suit them.
        Window(app: "Calculator", controls: c("", "AXButton", "All Clear", "Change Sign", "Percent", "Divide", "7", "8", "9", "Multiply", "4", "5", "6", "Subtract", "1", "2", "3", "Add", "0", "Point", "Equals")
            + m("View", "Basic", "Scientific", "Programmer", "Show History") + edit + windowMenu,
            asks: [one("click 7", "7", sort: "named"), one("press the 3 button", "3", sort: "named"), one("click the plus button", "Add", sort: "described"),
                   one("click the times button", "Multiply", sort: "described"), one("click AC to start over", "All Clear", sort: "described"), one("click the decimal point", "Point", sort: "described")]),
        Window(app: "Safari", controls: c("toolbar", "AXButton", "Show sidebar", "Go back", "Go forward", "Share", "New Tab", "Show tab overview", "Reload this page") + c("toolbar", "AXTextField", "Address and Search")
            + c("page", "AXLink", "Home", "Shop", "Deals", "Help", "Basket, 2 items", "Blue Kettle, $39", "Red Kettle, $42", "Glass Teapot, $28", "Steel Mug, $15", "Returns", "Delivery information", "Track your order", "Gift cards", "Contact us", "Careers", "Privacy", "Terms")
            + c("page", "AXButton", "Sort by", "Filter", "Show more", "Add to basket", "Add to basket", "Add to basket", "Sign in") + c("page", "AXCheckBox", "In stock only", "Free delivery")
            + m("File", "New Window", "New Private Window", "Close Tab", "Save As…", "Export as PDF…", "Print…") + m("View", "Show Reader", "Zoom In", "Zoom Out", "Reload Page") + m("History", "Back", "Forward", "Show All History") + m("Bookmarks", "Add Bookmark…", "Show Bookmarks") + edit + windowMenu,
            asks: [one("click Gift cards", "Gift cards", sort: "named"), one("refresh the page", "Reload this page", "View > Reload Page", sort: "described"), one("go back to the last page", "Go back", "History > Back", sort: "described"),
                   one("open my shopping cart", "Basket, 2 items", sort: "described"), one("log me in", "Sign in", sort: "described"), one("only show things that are in stock", "In stock only", sort: "described"),
                   one("where's my package? open the page for that", "Track your order", sort: "described"), Ask(says: "click Add to basket", want: .ask, sort: "more than one"), Ask(says: "click the Wishlist link", want: .nothing, sort: "not there"),
                   Ask(says: "what's a good present for a tea lover?", want: .nothing, sort: "just talking"), Ask(says: "do you get bored when I shop?", want: .nothing, sort: "just talking")]),
        Window(app: "Notes", controls: c("dialog", "AXButton", "Delete Note", "Cancel") + c("toolbar", "AXButton", "New Note", "Format", "Checklist", "Table", "Attach", "Link", "Lock", "Share", "Trash") + c("sidebar", "AXRow", "All iCloud", "Recipes", "Work", "Recently Deleted") + c("list", "AXRow", "Groceries", "Packing list", "Gift ideas")
            + m("File", "New Note", "New Folder", "Pin Note", "Export as PDF…", "Print…") + m("Format", "Title", "Heading", "Body", "Bulleted List") + edit + windowMenu,
            asks: [one("click Cancel", "Cancel", sort: "named"), one("never mind, don't delete it", "Cancel", sort: "described"), one("add checkboxes to this note", "Checklist", sort: "described"),
                   one("put a password on this note", "Lock", sort: "described"), one("open my shopping note", "Groceries", sort: "described"), one("keep this note at the top", "File > Pin Note", sort: "described")]),
        Window(app: "Photos", controls: c("toolbar", "AXButton", "Get Info", "Share", "Favorite", "Rotate Counterclockwise", "Auto Enhance", "Edit", "Delete") + c("toolbar", "AXSlider", "Zoom") + c("toolbar", "AXRadioButton", "Years", "Months", "All Photos") + c("toolbar", "AXTextField", "Search")
            + c("sidebar", "AXRow", "Library", "Favorites", "People & Pets", "Recently Deleted", "Imports", "Videos", "Screenshots") + m("File", "New Album", "New Smart Album…", "Import…", "Export…", "Print…") + m("Image", "Duplicate 1 Photo", "Hide 1 Photo", "Copy Edits", "Revert to Original") + edit + windowMenu,
            asks: [one("click Auto Enhance", "Auto Enhance", sort: "named"), one("click the Share button", "Share", sort: "named"), one("put a heart on this one", "Favorite", sort: "described"), one("when was this taken? show me the details", "Get Info", sort: "described"),
                   one("make this picture look better", "Auto Enhance", "Edit", sort: "described"), one("show me pictures of my cat", "People & Pets", sort: "described"), one("get rid of all my changes to this photo", "Image > Revert to Original", sort: "described"),
                   one("make a copy of this picture", "Image > Duplicate 1 Photo", sort: "described"), Ask(says: "click the Slideshow button", want: .nothing, sort: "not there"), Ask(says: "I love this photo so much", want: .nothing, sort: "just talking")]),
        Window(app: "Calendar", controls: c("toolbar", "AXButton", "Calendars", "Inbox", "Create Quick Event", "Previous", "Today", "Next") + c("toolbar", "AXRadioButton", "Day", "Week", "Month", "Year") + c("toolbar", "AXTextField", "Search") + c("sidebar", "AXCheckBox", "Home", "Work", "Birthdays", "US Holidays")
            + c("page", "AXButton", "Dentist, 9:00 AM", "Team lunch, 12:30 PM", "Call with Priya, 3:00 PM") + m("File", "New Event", "New Calendar", "Export…", "Print…") + m("View", "Go to Date…", "Refresh Calendars", "Show Declined Events") + edit + windowMenu,
            asks: [one("click Week", "Week", sort: "named"), one("choose View > Refresh Calendars", "View > Refresh Calendars", sort: "named"), one("let me see the whole month", "Month", sort: "described"), one("jump back to the current day", "Today", sort: "described"),
                   one("add something to my calendar", "Create Quick Event", "File > New Event", sort: "described"), one("open the one with Priya", "Call with Priya, 3:00 PM", sort: "described"), one("hide the holidays", "US Holidays", sort: "described"),
                   one("I need this on paper", "File > Print…", sort: "described"), Ask(says: "click the Weather button", want: .nothing, sort: "not there"), Ask(says: "I'm so tired today", want: .nothing, sort: "just talking")]),
        Window(app: "Finder", controls: c("toolbar", "AXButton", "Back", "Forward", "Group", "Share", "Edit Tags", "More") + c("toolbar", "AXRadioButton", "Icons", "List", "Columns", "Gallery") + c("toolbar", "AXTextField", "Search") + c("sidebar", "AXRow", "AirDrop", "Recents", "Applications", "Desktop", "Documents", "Downloads", "iCloud Drive")
            + c("list", "AXRow", "Budget 2026.numbers", "Holiday photos", "Resume.pages", "old stuff.zip") + m("File", "New Finder Window", "New Folder", "Open", "Get Info", "Rename", "Compress", "Duplicate", "Make Alias", "Move to Trash") + m("View", "Show Path Bar", "Show Preview", "Hide Sidebar", "Clean Up") + m("Go", "Enclosing Folder", "Home", "Connect to Server…") + edit + windowMenu,
            asks: [one("click Gallery", "Gallery", sort: "named"), one("choose File > New Folder", "File > New Folder", sort: "named"), one("show me the things I downloaded", "Downloads", sort: "described"), one("zip this up", "File > Compress", sort: "described"),
                   one("how big is this file? open the window that says", "File > Get Info", sort: "described"), one("go up one level", "Go > Enclosing Folder", sort: "described"), one("open my CV", "Resume.pages", sort: "described"), one("tidy up these icons", "View > Clean Up", sort: "described"),
                   one("put a colored label on it", "Edit Tags", sort: "described"), Ask(says: "click the Burn button", want: .nothing, sort: "not there"), Ask(says: "my desk is such a mess", want: .nothing, sort: "just talking")], heldBack: true),
        Window(app: "Podcasts", controls: c("toolbar", "AXButton", "Skip Back 15 Seconds", "Play", "Skip Forward 30 Seconds", "Playback Speed", "Sleep Timer", "Show Transcript", "Up Next") + c("toolbar", "AXSlider", "Volume") + c("sidebar", "AXRow", "Home", "New", "Top Charts", "Saved", "Downloaded", "Latest Episodes")
            + c("page", "AXButton", "Follow", "Download Episode", "Share Show") + c("page", "AXLink", "The Long Walk, 48 min", "Why Cats Knead, 22 min", "Bread Basics, 35 min") + m("Controls", "Play", "Stop", "Next Episode", "Mute") + m("Episode", "Mark as Played", "Save Episode", "Report a Concern…") + edit + windowMenu,
            asks: [one("click Follow", "Follow", sort: "named"), one("click the Up Next button", "Up Next", sort: "named"), one("make it talk faster", "Playback Speed", sort: "described"), one("I missed that, go back a little", "Skip Back 15 Seconds", sort: "described"),
                   one("stop playing once I fall asleep", "Sleep Timer", sort: "described"), one("open the episode about cats", "Why Cats Knead, 22 min", sort: "described"), one("let me read what they're saying", "Show Transcript", sort: "described"),
                   one("keep this one for when I'm offline", "Download Episode", sort: "described"), one("I already heard this one", "Episode > Mark as Played", sort: "described"), Ask(says: "click the Lyrics button", want: .nothing, sort: "not there"), Ask(says: "podcasts make me sleepy", want: .nothing, sort: "just talking")], heldBack: true),
    ]
}
