import AppKit
import FoundationModels

/// How well she picks what to click, without a real app or a real click: made-up windows, requests in plain words, and the real
/// chat, tools and model. Only the first thing she'd press counts, because on a real Mac it would already have happened.
///
///   "Code Cat.app/Contents/MacOS/CodeCat" --check-clicking [--runs 3] [--ways names,prompt,choose] [--only Mail] [-v]
///
/// - names: how it was before. The model says a name, and gets some of the real ones after a miss.
/// - prompt: the numbered list goes in front of the request, and the model can answer with a number.
/// - choose: the model says a name. If nothing is called that, it picks from the numbered list in a small question of its own.
@MainActor
enum ClickTest {
    enum Way: String, CaseIterable { case names, prompt, choose }
    enum Want { case one([String]), ask, nothing }
    struct Ask { let says: String; let want: Want; let sort: String }
    struct Window { let app: String; let controls: [Choices.Control]; let asks: [Ask]; var heldBack = false }

    // MARK: The window she's in

    @MainActor final class Stage {
        let window: Window, way: Way
        var pressed: [String] = [], asked = false, steps: [String] = []
        var list: [Choices.Control] = []
        init(_ w: Window, _ way: Way) { window = w; self.way = way }

        /// The request with the list in front, for the way that does that.
        func listed(_ said: String) -> String {
            guard way == .prompt else { return said }
            list = Choices.shortlist(window.controls, for: said, limit: Choices.limit)
            return "What can be clicked in \(window.app) now:\n" + list.enumerated().map { "#\($0 + 1) \($1.line)" }.joined(separator: "\n")
                + "\n\nTo click one, use screen with its number, like #3, as the target. If none fits, say so.\n\n\(said)"
        }

        /// What a step would do. Words back to the model are the ones the real steps use.
        func step(_ action: String, _ target: String) async -> String {
            steps.append("\(action) “\(target)”")
            if steps.count > 8 { return "That's a lot of steps. Stop here and tell them how far you got." }
            guard ["click", "chooseMenu", "showWhere"].contains(action) else {
                return action == "readWindow" ? "The front window of \(window.app) says:\n" + String(window.controls.filter { $0.path == nil }.map { "[\($0.label)]" }.joined(separator: "\n").prefix(2800)) : "Done."
            }
            if way == .prompt, let n = ClickTest.number(target, list) { return press(list[n]) }
            let menus = action == "chooseMenu"
            let (found, top) = ClickTest.match(target, window.controls, menusOnly: menus)
            if found.count > 1 {
                asked = true
                return "Nothing was done: \(found.count) things fit “\(target)”, from top to bottom: " + found.enumerated().map { "\($0 + 1). \($1.line)" }.joined(separator: "; ")
                    + ". Ask them which one they mean, then wait for their answer. Don't pick for them."
            }
            if let f = found.first, way != .choose || top >= 80 { return press(f) }
            if way == .choose {
                let list = Choices.shortlist(window.controls, for: Reach.said + " " + target, limit: Choices.limit)
                if let i = await Choices.ask(Reach.said, looking: target, in: window.app, list) { steps.append("chose \(list[i].line)"); return press(list[i]) }
                steps.append("chose nothing")
            }
            if menus { return "\(window.app) has no menu command like “\(target)”." }
            let names = window.controls.filter { ["AXButton", "AXLink", "AXMenuButton", "AXPopUpButton", "AXRadioButton", "AXCheckBox"].contains($0.role) && $0.label.count < 40 }.map(\.label)
            return "Couldn't find “\(target)” in \(window.app). Some things that are there: " + names.prefix(18).joined(separator: ", ") + "."
        }

        private func press(_ c: Choices.Control) -> String {
            guard c.enabled else { return "“\(c.label)” is greyed out, so it can't be clicked right now." }
            pressed.append(c.path ?? c.label)
            return "Clicked “\(c.path ?? c.label)” in \(window.app)."
        }
    }

    static func number(_ target: String, _ list: [Choices.Control]) -> Int? {
        let t = target.trimmingCharacters(in: .whitespaces)
        if list.contains(where: { AX.norm($0.label) == AX.norm(t) }) { return nil } // the 7 on a calculator
        guard let m = t.firstMatch(of: #/^#?(\d+)\b/#), let n = Int(m.1), list.indices.contains(n - 1) else { return nil }
        return n - 1
    }

    /// The same scoring as `AX.find` and `AX.findMenu`, for made-up controls. Returns the best, or all that fit equally well, and how well the name fits.
    static func match(_ said: String, _ all: [Choices.Control], menusOnly: Bool) -> ([Choices.Control], Int) {
        let (want, hint) = AX.tidy(said)
        let parts = said.split(separator: ">").map { AX.tidy(String($0)).words }.filter { !$0.isEmpty }
        var hits: [(c: Choices.Control, rank: Int, fit: Int)] = [], menus: [(c: Choices.Control, rank: Int, fit: Int)] = []
        for c in all {
            if let p = c.path {
                guard let last = parts.last else { continue }
                let fit = AX.score(c.label, last), s = AX.menuRank(fit, path: p.components(separatedBy: " > "), parts: parts)
                if s > 15 { menus.append((c, c.enabled ? s : s - 30, fit)) }
            } else if !menusOnly {
                let fit = AX.score(c.label, want)
                if fit > 0 { hits.append((c, AX.rank(fit, role: c.role, hint: hint, enabled: c.enabled, dialog: c.dialog), fit)) }
            }
        }
        hits = hits.filter { $0.rank > 15 }.sorted { $0.rank > $1.rank }; menus.sort { $0.rank > $1.rank }
        let use = hits.isEmpty || (menus.first?.rank ?? 0) > hits[0].rank + 5 ? menus : hits
        guard let top = use.first else { return ([], 0) }
        return (use.filter { $0.rank >= top.rank - 2 }.map(\.c), top.fit)
    }

    // MARK: Running it

    static func run(_ args: [String]) async -> Bool {
        setvbuf(stdout, nil, _IOLBF, 0)
        func after(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        let runs = after("--runs").flatMap(Int.init) ?? 3, only = after("--only"), loud = args.contains("-v")
        let ways = after("--ways").map { $0.split(separator: ",").compactMap { Way(rawValue: String($0)) } } ?? Way.allCases
        guard SystemLanguageModel.default.isAvailable else { print("FAIL Apple's model isn't available"); return false }
        let store = UserDefaults(suiteName: "local.codecat.click-test")!
        store.removePersistentDomain(forName: "local.codecat.click-test")
        store.set(false, forKey: Lookups.key) // no made-up searches sent to the web
        if #available(macOS 27.0, *) { print("Model: \(SystemLanguageModel.default.variant)") }
        print("Model holds \(SystemLanguageModel.default.contextSize) tokens. \(runs) runs each. Nothing is clicked.\n")
        var tally: [String: [Int]] = [:] // right, wrong, missed, tries
        var took: [Way: [Double]] = [:]
        for w in windows where only == nil || w.app == only {
            for a in w.asks {
                var row = ""
                for way in ways {
                    var marks = ""
                    for _ in 0..<runs {
                        let stage = Stage(w, way), start = Date()
                        Reach.stage = stage
                        Reach.rehearsal = { stage.steps.append($0); return "Done." }
                        let chat = Chat(brain: .apple, store: store, asPet: true)
                        chat.gate = ActionGate { _ in true }
                        let answer: String = await withCheckedContinuation { k in
                            chat.ask(a.says, as: "Astra", onText: { _ in }) { e in k.resume(returning: e.map { "ERROR \($0)" } ?? chat.lastAnswer) }
                        }
                        took[way, default: []].append(Date().timeIntervalSince(start))
                        let r = judge(stage, a.want)
                        marks += ["✓", "✗", "·"][r]
                        for k in ["\(way) all", "\(way) \(a.sort)", "\(way) \(w.heldBack ? "held back" : "tuned on")"] {
                            tally[k, default: [0, 0, 0, 0]][r] += 1; tally[k]![3] += 1
                        }
                        if loud || r == 1 { print("    \(way): \(stage.steps.joined(separator: " → ")) | \(answer.prefix(120).replacingOccurrences(of: "\n", with: " "))") }
                    }
                    row += " \(way) \(marks) "
                }
                print("\(row) \(w.app): \(a.says)")
            }
        }
        Reach.stage = nil; Reach.rehearsal = nil
        print("\n✓ right first time   ✗ would have clicked the wrong thing   · clicked nothing\n")
        for k in tally.keys.sorted() { let t = tally[k]!; print(k.padding(toLength: 24, withPad: " ", startingAt: 0), "right \(t[0])/\(t[3])  wrong \(t[1])  nothing \(t[2])") }
        for way in ways { let t = took[way, default: []].sorted(); if !t.isEmpty { print("\(way): \(String(format: "%.1f", t[t.count / 2])) s typical") } }
        return true
    }

    /// 0 right, 1 wrong, 2 nothing pressed when something should have been.
    private static func judge(_ s: Stage, _ want: Want) -> Int {
        switch want {
        case .one(let names): return s.pressed.first.map { names.contains($0) ? 0 : 1 } ?? 2
        case .ask, .nothing: return s.pressed.isEmpty ? 0 : 1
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
        // Nothing above was changed to suit these: they were written first and only looked at once the rest was settled.
        Window(app: "Calculator", controls: c("", "AXButton", "All Clear", "Change Sign", "Percent", "Divide", "7", "8", "9", "Multiply", "4", "5", "6", "Subtract", "1", "2", "3", "Add", "0", "Point", "Equals")
            + m("View", "Basic", "Scientific", "Programmer", "Show History") + edit + windowMenu,
            asks: [one("click 7", "7", sort: "named"), one("press the 3 button", "3", sort: "named"), one("click the plus button", "Add", sort: "described"),
                   one("click the times button", "Multiply", sort: "described"), one("click AC to start over", "All Clear", sort: "described"), one("click the decimal point", "Point", sort: "described")], heldBack: true),
        Window(app: "Safari", controls: c("toolbar", "AXButton", "Show sidebar", "Go back", "Go forward", "Share", "New Tab", "Show tab overview", "Reload this page") + c("toolbar", "AXTextField", "Address and Search")
            + c("page", "AXLink", "Home", "Shop", "Deals", "Help", "Basket, 2 items", "Blue Kettle, $39", "Red Kettle, $42", "Glass Teapot, $28", "Steel Mug, $15", "Returns", "Delivery information", "Track your order", "Gift cards", "Contact us", "Careers", "Privacy", "Terms")
            + c("page", "AXButton", "Sort by", "Filter", "Show more", "Add to basket", "Add to basket", "Add to basket", "Sign in") + c("page", "AXCheckBox", "In stock only", "Free delivery")
            + m("File", "New Window", "New Private Window", "Close Tab", "Save As…", "Export as PDF…", "Print…") + m("View", "Show Reader", "Zoom In", "Zoom Out", "Reload Page") + m("History", "Back", "Forward", "Show All History") + m("Bookmarks", "Add Bookmark…", "Show Bookmarks") + edit + windowMenu,
            asks: [one("click Gift cards", "Gift cards", sort: "named"), one("refresh the page", "Reload this page", "View > Reload Page", sort: "described"), one("go back to the last page", "Go back", "History > Back", sort: "described"),
                   one("open my shopping cart", "Basket, 2 items", sort: "described"), one("log me in", "Sign in", sort: "described"), one("only show things that are in stock", "In stock only", sort: "described"),
                   one("where's my package? open the page for that", "Track your order", sort: "described"), Ask(says: "click Add to basket", want: .ask, sort: "more than one"), Ask(says: "click the Wishlist link", want: .nothing, sort: "not there")], heldBack: true),
        Window(app: "Notes", controls: c("dialog", "AXButton", "Delete Note", "Cancel") + c("toolbar", "AXButton", "New Note", "Format", "Checklist", "Table", "Attach", "Link", "Lock", "Share", "Trash") + c("sidebar", "AXRow", "All iCloud", "Recipes", "Work", "Recently Deleted") + c("list", "AXRow", "Groceries", "Packing list", "Gift ideas")
            + m("File", "New Note", "New Folder", "Pin Note", "Export as PDF…", "Print…") + m("Format", "Title", "Heading", "Body", "Bulleted List") + edit + windowMenu,
            asks: [one("click Cancel", "Cancel", sort: "named"), one("never mind, don't delete it", "Cancel", sort: "described"), one("add checkboxes to this note", "Checklist", sort: "described"),
                   one("put a password on this note", "Lock", sort: "described"), one("open my shopping note", "Groceries", sort: "described"), one("keep this note at the top", "File > Pin Note", sort: "described")], heldBack: true),
    ]
}
