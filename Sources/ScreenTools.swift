import AppKit
import FoundationModels

// Tools for Apple's model, for working on the screen. Each one is small on purpose: the on-device model has little room,
// and picks better from a short list. Which ones it gets depends on what's on in Settings > Advanced (see Chat.askApple).

struct ScreenTool: Tool {
    let log: LookupLog
    let name = "screen"
    var description: String {
        "Works in the app they're using: showWhere points at a button or menu, click presses a button, link or tab, chooseMenu runs a menu command, typeText types into a text box, pressKeys presses keys, readWindow reads the front window, undo takes back your last step."
    }
    @Generable enum Action { case showWhere, click, chooseMenu, typeText, pressKeys, readWindow, undo }
    @Generable struct Arguments {
        @Guide(description: "What to do") var action: Action
        @Guide(description: "The button, link, tab or text box by the name on it, the menu command (like File > Export), or the keys (like command+s or return). Empty for readWindow and undo, and for typeText into the box they're already in.")
        var target: String
        @Guide(description: "For typeText only: the exact words to type. Empty otherwise.")
        var text: String
    }

    func call(arguments: Arguments) async throws -> String {
        if case .undo = arguments.action {} else { await Reach.openFirst() }
        var t = arguments.target.trimmingCharacters(in: .whitespacesAndNewlines)
        // "File" and "Duplicate" apart: one menu command.
        let rest = arguments.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .chooseMenu = arguments.action, !rest.isEmpty, !t.contains(">"), AX.norm(rest) != AX.norm(t) { t = t.isEmpty ? rest : "\(t) > \(rest)" }
        // The words to type, given as the box's name too: it's the search box if they said so, or the box they're in.
        if case .typeText = arguments.action, AX.norm(t) == AX.norm(rest) { t = AX.norm(await Reach.said).contains("search") ? "search" : "" }
        if let r = await Reach.rehearsal { return r("screen \(arguments.action) “\(t)” “\(arguments.text)”") }
        switch arguments.action {
        case .showWhere:
            log.onLooking(await Reach.progress("Looking for “\(t)”"))
            return await Reach.showWhere(t)
        case .click:
            log.onLooking(await Reach.progress("Clicking “\(t)”"))
            return await Reach.click(t)
        case .chooseMenu:
            log.onLooking(await Reach.progress("Choosing \(t)"))
            return await Reach.chooseMenu(t)
        case .typeText:
            log.onLooking(await Reach.progress("Typing"))
            return await Reach.type(arguments.text, into: t)
        case .pressKeys: return await Self.pressKeys(t, log)
        case .readWindow:
            log.onLooking("Reading the window…")
            return await Reach.read()
        case .undo:
            log.onLooking("Undoing…")
            return await Reach.undo()
        }
    }
}

extension ScreenTool {
    static func pressKeys(_ keys: String, _ log: LookupLog) async -> String {
        if let r = await Reach.rehearsal { return r("keys “\(keys)”") }
        log.onLooking(await Reach.progress("Pressing \(keys)"))
        return await Reach.keys(keys)
    }
}

struct WindowTool: Tool {
    let log: LookupLog
    let name = "windows"
    var description: String {
        "Switches to, hides or quits an app, or arranges its window: fill the screen, center, left or right half, top or bottom half, minimize, full screen, or the next display. list names the open apps."
    }
    @Generable enum Action { case switchTo, hide, hideOthers, quit, fill, center, leftHalf, rightHalf, topHalf, bottomHalf, minimize, fullScreen, nextDisplay, list }
    @Generable struct Arguments {
        @Guide(description: "What to do") var action: Action
        @Guide(description: "The app's name. Empty for the app they're using.") var app: String
    }

    func call(arguments: Arguments) async throws -> String {
        let picked: Reach.WindowMove = switch arguments.action {
        case .switchTo: .switchTo
        case .hide: .hide
        case .hideOthers: .hideOthers
        case .quit: .quit
        case .fill: .fill
        case .center: .center
        case .leftHalf: .leftHalf
        case .rightHalf: .rightHalf
        case .topHalf: .topHalf
        case .bottomHalf: .bottomHalf
        case .minimize: .minimize
        case .fullScreen: .fullScreen
        case .nextDisplay: .nextDisplay
        case .list: .list
        }
        let move = Self.side(in: await Reach.said, for: picked, app: arguments.app)
        if move == .switchTo { await MainActor.run { Reach.didOpen = true } }
        if let r = await Reach.rehearsal { return r("windows \(move.rawValue) “\(arguments.app)”") }
        if case .list = arguments.action {} else { log.onLooking(await Reach.progress("Arranging windows")) }
        return await Reach.window(move, arguments.app)
    }
}

extension WindowTool {
    /// The small model mixes up the halves, so when they name exactly one, that's the one. With two, like "Safari on the left half
    /// and Notes on the right half", it's the one named in the same part as the app.
    static func side(in said: String, for picked: Reach.WindowMove, app: String = "") -> Reach.WindowMove {
        let halves: [(String, Reach.WindowMove)] = [("left", .leftHalf), ("right", .rightHalf), ("top", .topHalf), ("bottom", .bottomHalf)]
        guard [.fill, .center, .leftHalf, .rightHalf, .topHalf, .bottomHalf].contains(picked) else { return picked }
        func named(_ s: String) -> [Reach.WindowMove] {
            let words = AX.norm(s)
            return halves.filter { h in ["\(h.0) half", "\(h.0) side"].contains { words.contains($0) } }.map(\.1)
        }
        let all = named(said), name = AX.norm(app)
        if all.count > 1, !name.isEmpty {
            let parts = said.replacingOccurrences(of: " and ", with: ",", options: .caseInsensitive).split(separator: ",").map(String.init)
            let its = parts.filter { (" " + AX.norm($0) + " ").contains(" " + name + " ") }.flatMap(named)
            return its.count == 1 ? its[0] : picked
        }
        return all.count == 1 ? all[0] : picked
    }
}

struct WatchTool: Tool {
    let log: LookupLog
    let name = "watch"
    var description: String {
        "Keeps an eye on something and tells them when it happens: a download finishing, a build finishing, an app quitting, a web page changing, a timer or reminder running out, or a focus session. list and stop manage the watches."
    }
    @Generable enum Action { case downloadFinishes, buildFinishes, appQuits, pageChanges, timer, focus, list, stop }
    @Generable struct Arguments {
        @Guide(description: "What to watch for") var action: Action
        @Guide(description: "The app's name for appQuits, the web address for pageChanges (empty for the page they're on), how long or what time for timer or focus (like 10 minutes or 5:30pm), or which watch to stop (empty for all). Empty otherwise.")
        var detail: String
    }

    func call(arguments: Arguments) async throws -> String {
        // "Skip this song" sometimes lands here, as a web page to watch.
        if [.pageChanges, .appQuits].contains(arguments.action), await Reach.said.range(of: "^\\W*(?:please )?(?:skip|next)(?: (?:this|the))?(?: (?:song|track|one))?(?: please)?\\W*$", options: [.regularExpression, .caseInsensitive]) != nil {
            if let r = await Reach.rehearsal { return r("macAction nextTrack “” (they asked to skip)") }
            guard let plan = await MacActions.plan(.nextTrack, "") else { return "Couldn't skip." }
            return await plan.run()
        }
        if let r = await Reach.rehearsal { return r("watch \(arguments.action) “\(arguments.detail)”") }
        let d = arguments.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind: Watchers.Ask = switch arguments.action {
        case .downloadFinishes: .download
        case .buildFinishes: .build
        case .appQuits: .app
        case .pageChanges: .page
        case .timer: .timer
        case .focus: .focus
        case .list: .list
        case .stop: .stop
        }
        // Their own words for a timer: the small model changes numbers and drops what it's for.
        return await Watchers.handle(kind, d, said: Reach.said)
    }
}

struct LessonTool: Tool {
    let log: LookupLog
    let name = "lessons"
    var description: String { "Tasks they taught you by doing them once while you watched. list names them; run does one again, step by step." }
    @Generable enum Action { case list, run }
    @Generable struct Arguments {
        @Guide(description: "What to do") var action: Action
        @Guide(description: "The lesson's name, for run. Empty for list.") var name: String
    }

    func call(arguments: Arguments) async throws -> String {
        switch arguments.action {
        case .list:
            let all = await Lessons.names()
            return all.isEmpty ? "They haven't taught you anything yet. They can right-click you and choose Teach Me." : "Lessons: " + all.joined(separator: ", ")
        case .run:
            log.onLooking("Doing “\(arguments.name)”…")
            return await Lessons.run(named: arguments.name, log: log)
        }
    }
}

extension Reach {
    /// "Step 3: Clicking Export…", once a task has more than one step.
    @MainActor static func progress(_ s: String) -> String { busy ? "Step \(stepCount + 1): \(s)…" : s + "…" }
}
