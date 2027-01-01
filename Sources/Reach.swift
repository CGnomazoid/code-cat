import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Her paws on your Mac: she runs over to a button or menu, lights it up, and presses it. Or, without Click and type for you,
/// she only points. Every step is one the model asked for by name; nothing here writes a script or a command.
///
/// - Read what's on screen (Accessibility): find things by name, point at them, read the front window.
/// - Click and type for you (Accessibility): press buttons and menu items, type into the box you're in, press shortcuts, arrange windows.
/// - Peek at the screen (Screen Recording): without Accessibility, she finds words on screen by reading a screenshot, and points.
///
/// She asks before anything that sends, deletes, buys, quits or submits, stays out of password and permission windows,
/// never types in password boxes, and stops as soon as you press Escape or click her.
@MainActor
enum Reach {
    weak static var pet: Pet?
    static let spotlight = PointRing()
    static private(set) var stopped = false
    static private(set) var busy = false
    private static var steps = 0
    static var stepCount: Int { steps }
    static var maxSteps = 20
    private static var startFeet: CGPoint?
    private static var monitors: [Any] = []

    /// What she did lately, newest last, for "what did you just do?" and undo.
    struct Done { let says: String; let at: Date; let undo: (@MainActor () async -> Bool)? }
    static private(set) var history: [Done] = []

    static var canRead: Bool { pet.map { Advanced.ready(.read, $0.store) || Advanced.ready(.hands, $0.store) } ?? false }
    static var canAct: Bool { pet.map { Advanced.ready(.hands, $0.store) } ?? false }
    static var canSee: Bool { pet.map { Advanced.ready(.screen, $0.store) } ?? false }
    static var canSwitch: Bool { pet.map { Advanced.isOn(.actions, $0.store) || Advanced.ready(.hands, $0.store) } ?? false }

    static func setUp(_ p: Pet) {
        pet = p
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.processIdentifier != getpid() else { return }
            MainActor.assumeIsolated { AX.lastOther = a }
        }
    }

    // MARK: A task, step by step

    /// Before each step. Nil to go ahead; otherwise what to tell the model instead.
    static func begin() -> String? {
        guard let pet else { return "Something went wrong. Try again." }
        if !busy {
            busy = true; stopped = false; steps = 0
            startFeet = pet.feet
            pet.onTask = true
            if pet.bar.mode == .compose { pet.setBar(.handle) } // her text box would hold her in place and keep the keyboard
            if pet.roaming.perch != nil { pet.getDown() }
            watchForStop()
        }
        if stopped { return "They stopped you. Do nothing more, and say you stopped." }
        steps += 1
        if steps > maxSteps { return "That's a lot of steps. Stop here and tell them how far you got." }
        return nil
    }

    /// When the answer is done, stopped or closed. She wanders back to where she was.
    static func finish() {
        guard busy else { return }
        busy = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        spotlight.hide(after: 1.5)
        guard let pet else { return }
        pet.onTask = false
        if let home = startFeet, hypot(home.x - pet.feet.x, home.y - pet.feet.y) > 60 { pet.goingHome = (home, pet.now + 6) }
        startFeet = nil
    }

    /// Escape, clicking her, or closing her bubble.
    static func stop() {
        guard busy, !stopped else { return }
        stopped = true
        pet?.stopRunning()
        spotlight.hide()
        pet?.pendingAction?(false)
        pet?.play(.sad)
    }

    private static func watchForStop() {
        // Anywhere, once Accessibility is allowed; in her own windows always.
        if let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { e in
            if e.keyCode == UInt16(kVK_Escape) { MainActor.assumeIsolated { stop() } }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { e in
            guard e.keyCode == UInt16(kVK_Escape) else { return e }
            let swallow = MainActor.assumeIsolated { () -> Bool in
                guard busy else { return false }
                stop()
                return true
            }
            return swallow ? nil : e
        }) { monitors.append(l) }
    }

    static let stoppedLine = "They stopped you. Do nothing more, and say you stopped."

    // MARK: Moving and showing

    /// Runs to stand beside it, so she doesn't cover it. Back when she's there, or stopped.
    static func walk(to r: CGRect) async {
        guard let pet else { return }
        let w = pet.catSize.width, h = pet.catSize.height
        let area = pet.screenArea(at: CGPoint(x: r.midX, y: r.midY))
        var x = r.minX - w * 0.58
        if x - w / 2 < area.minX { x = r.maxX + w * 0.58 }
        let to = pet.fit(CGPoint(x: x, y: r.midY - h * 0.45), in: area)
        let far = hypot(to.x - pet.feet.x, to.y - pet.feet.y)
        guard far > 8 else { return }
        if pet.isCalm || pet.hidden { pet.move(feet: to); return }
        pet.stopRunning()
        pet.run = Pet.Run(to: { to }, speed: max(650, far / 0.9), until: pet.now + 2.5) { [weak pet] _ in pet?.move(feet: to) }
        let end = ProcessInfo.processInfo.systemUptime + 3
        while pet.run != nil, !stopped, ProcessInfo.processInfo.systemUptime < end { try? await Task.sleep(for: .milliseconds(40)) }
        pet.roaming.placed = pet.now
    }

    static func show(_ r: CGRect, warn: Bool = false, for seconds: Double? = nil) async {
        await walk(to: r)
        guard !stopped else { return }
        spotlight.show(r, warn: warn, for: seconds)
    }

    static func confirm(_ plan: String) async -> Bool {
        guard let pet else { return false }
        if !pet.bubble.isOpen { pet.bubble.model.problem = nil; pet.bubble.model.busy = false; pet.bubble.open() } // say() would end the task
        return await pet.confirmAction(plan)
    }

    /// Her own windows let a real click through to what's under them.
    static func passThrough(_ f: () -> Void) {
        guard let pet else { return f() }
        let panels: [NSWindow] = [pet.panel, pet.bubble.panel, pet.thought.panel]
        let was = panels.map(\.ignoresMouseEvents)
        panels.forEach { $0.ignoresMouseEvents = true }
        f()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { MainActor.assumeIsolated { zip(panels, was).forEach { $0.ignoresMouseEvents = $1 } } }
    }

    static func remember(_ says: String, undo: (@MainActor () async -> Bool)? = nil) {
        history.append(Done(says: says, at: .now, undo: undo))
        if history.count > 30 { history.removeFirst() }
    }

    /// Brings an app to the front and waits until it's there, so keys go to it and not to her.
    static func activate(_ a: NSRunningApplication) async {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != a.processIdentifier else { return }
        a.activate()
        for _ in 0..<25 {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == a.processIdentifier { break }
            try? await Task.sleep(for: .milliseconds(40))
        }
        try? await Task.sleep(for: .milliseconds(120))
    }

    static func running(_ bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    /// An open app by the name people use: "safari", "Mail", "vs code".
    static func running(named said: String) -> NSRunningApplication? {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
        return apps.map { ($0, AX.score($0.localizedName ?? "", said)) }.filter { $0.1 >= 50 }.max { $0.1 < $1.1 }?.0
    }

    // MARK: The steps she can take

    private static var needRead: String { "You can't see into their apps yet. They can turn on Read what's on screen in Settings > Advanced, and then you can find and point at things." }
    private static var needHands: String { "You can point but not click or type yet. They can turn on Click and type for you in Settings > Advanced." }
    private static func notAllowed(_ a: NSRunningApplication) -> String {
        "The Mac hasn't let Code Cat use \(a.localizedName ?? "that app") yet. They can allow it in System Settings > Privacy & Security > Accessibility."
    }

    private static func front() -> (NSRunningApplication?, String?) {
        guard let a = AX.frontApp() else { return (nil, "Couldn't tell which app they're using. Ask them to click on it first.") }
        return (a, nil)
    }

    /// The best of what's in the window and what's in the menus.
    static func best(_ said: String, in a: NSRunningApplication) -> AX.Found? {
        let hits = AX.find(said, in: a), menus = AX.findMenu(said, in: a)
        let h = hits.first, m = menus.first
        if let h, let m { return m.score > h.score + 5 || (h.frame == nil && m.score >= 50) ? m : h }
        return h ?? m
    }

    /// When nothing fits, the names of some things that are there, so she can try again or ask.
    private static func nothing(_ said: String, _ a: NSRunningApplication) -> String {
        var names: [String] = []
        if let w = AX.frontWindow(of: a) {
            var queue = [w], seen = 0
            while !queue.isEmpty, seen < 1500, names.count < 18 {
                let e = queue.removeFirst(); seen += 1
                if ["AXButton", "AXLink", "AXMenuButton", "AXPopUpButton", "AXRadioButton", "AXCheckBox"].contains(AX.role(e)) {
                    let l = AX.label(e)
                    if !l.isEmpty, l.count < 40, !names.contains(l), AX.frame(e) != nil { names.append(l) }
                }
                queue += AX.children(e)
            }
        }
        return "Couldn't find “\(said)” in \(a.localizedName ?? "that app")." + (names.isEmpty ? "" : " Some things that are there: " + names.joined(separator: ", ") + ".")
    }

    /// "Show me where Export is": she runs over and lights it up. Works with Read what's on screen, or with Peek at the screen.
    static func showWhere(_ said: String) async -> String {
        if let s = begin() { return s }
        let (app, problem) = front()
        guard let app else { return problem! }
        if canRead, AX.mayUse(app.bundleIdentifier) {
            guard let f = best(said, in: app), let r = f.frame else { return nothing(said, app) }
            await show(r, for: 7)
            if stopped { return stoppedLine }
            pet?.play(.curious)
            let what = f.path.map { "menu item \($0) (the menu it's in is lit up)" } ?? "\(f.kind) “\(f.label)”"
            return "You're pointing at the \(what) in \(f.appName). Say briefly where it is."
        }
        if canSee, let pet {
            let lines = await ScreenText.lines(in: ScreenText.frontWindowFrame(without: pet.ownPanels), without: pet.ownPanels)
            guard let hit = lines.map({ ($0, AX.score($0.text, AX.tidy(said).words)) }).filter({ $0.1 >= 50 }).max(by: { $0.1 < $1.1 })?.0 else {
                return "Couldn't spot “\(said)” on their screen."
            }
            await show(hit.frame, for: 7)
            pet.play(.curious)
            return "You're pointing at the words “\(hit.text)” on their screen. Say briefly where it is."
        }
        return canRead ? notAllowed(app) : needRead
    }

    /// "Click Export": she finds it, runs over, lights it up, and presses it.
    static func click(_ said: String) async -> String {
        if let s = begin() { return s }
        let (app, problem) = front()
        guard let app else { return problem! }
        if let no = AX.offLimitsReason(app) { return no }
        if canRead, AX.mayUse(app.bundleIdentifier) {
            guard let f = best(said, in: app) else {
                return canSee && canAct ? await clickWords(said, app) : nothing(said, app)
            }
            return await press(f)
        }
        if canSee, canAct { return await clickWords(said, app) }
        return canRead ? notAllowed(app) : needRead
    }

    /// Presses something she found, after showing it, and after asking if it sends, deletes, buys or quits.
    static func press(_ f: AX.Found) async -> String {
        guard let pet, let el = AX.element(f.id) else { return "Lost track of it. Try again." }
        guard let app = running(f.app) else { return "\(f.appName) closed." }
        if let no = AX.offLimitsReason(app, window: AX.windowOf(el)) { return no }
        let name = f.path ?? f.label
        if !f.enabled {
            if let r = f.frame { await show(r, warn: true, for: 3) }
            return "“\(name)” is greyed out, so it can't be clicked right now."
        }
        let risk = Risk.check(f.label, dialog: f.dialogText) ?? f.path.flatMap { Risk.check($0) }
        if let r = f.frame { await show(r, warn: risk != nil) }
        if stopped { return stoppedLine }
        guard canAct, AX.mayUse(f.app) else {
            pet.play(.curious); spotlight.hide(after: 5)
            return canAct ? notAllowed(app) + " You pointed at it instead." : "You pointed at “\(name)”. " + needHands
        }
        if risk != nil {
            guard await confirm("Click “\(name)” in \(f.appName)") else {
                spotlight.hide()
                return "They said not now, so nothing was clicked. Don't try again unless they ask."
            }
        }
        if stopped { return stoppedLine }
        pet.play(.paw)
        try? await Task.sleep(for: .milliseconds(300))
        var pressed = AX.press(el)
        if !pressed, let r = f.frame {
            await activate(app)
            passThrough { Keys.click(at: CGPoint(x: r.midX, y: r.midY)) }
            pressed = true
        }
        spotlight.hide(after: 0.5)
        guard pressed else { pet.play(.sad); return "Pressing “\(name)” didn't work." }
        remember("Clicked “\(name)” in \(f.appName)", undo: undoInApp(app))
        try? await Task.sleep(for: .milliseconds(250)) // let the app react before the next step looks
        return "Clicked “\(name)” in \(f.appName)."
    }

    /// Without Accessibility's names: a click on words read from a screenshot. Needs both Peek at the screen and Click and type for you.
    private static func clickWords(_ said: String, _ app: NSRunningApplication) async -> String {
        guard let pet else { return "" }
        let lines = await ScreenText.lines(in: ScreenText.frontWindowFrame(without: pet.ownPanels), without: pet.ownPanels)
        guard let hit = lines.map({ ($0, AX.score($0.text, AX.tidy(said).words)) }).filter({ $0.1 >= 60 }).max(by: { $0.1 < $1.1 })?.0 else {
            return "Couldn't spot “\(said)” on their screen."
        }
        let risk = Risk.check(hit.text)
        await show(hit.frame, warn: risk != nil)
        if stopped { return stoppedLine }
        if risk != nil, !(await confirm("Click “\(hit.text)”")) { spotlight.hide(); return "They said not now, so nothing was clicked." }
        pet.play(.paw)
        await activate(app)
        passThrough { Keys.click(at: CGPoint(x: hit.frame.midX, y: hit.frame.midY)) }
        spotlight.hide(after: 0.5)
        remember("Clicked “\(hit.text)”")
        return "Clicked the words “\(hit.text)”."
    }

    /// "File > Export…", or just "Export": the menu lights up and the command runs, without opening the menu.
    static func chooseMenu(_ said: String) async -> String {
        if let s = begin() { return s }
        let (app, problem) = front()
        guard let app else { return problem! }
        if let no = AX.offLimitsReason(app) { return no }
        guard canRead else { return needRead }
        guard AX.mayUse(app.bundleIdentifier) else { return notAllowed(app) }
        guard let f = AX.findMenu(said, in: app).first else {
            return "\(app.localizedName ?? "That app") has no menu command like “\(said)”."
        }
        return await press(f)
    }

    /// Types into the box they're in, or into the one named. Never in password boxes, and never presses Return.
    static func type(_ text: String, into said: String) async -> String {
        if let s = begin() { return s }
        guard canAct else { return needHands }
        let (app, problem) = front()
        guard let app else { return problem! }
        if let no = AX.offLimitsReason(app) { return no }
        guard AX.mayUse(app.bundleIdentifier) else { return notAllowed(app) }
        guard !text.isEmpty else { return "Nothing to type." }
        var into = "the text box"
        if !said.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let f = AX.find(said, in: app, typing: true).first, let el = AX.element(f.id) else { return nothing(said, app) }
            if let r = f.frame { await show(r) }
            if stopped { return stoppedLine }
            await activate(app)
            if !AX.set(el, "AXFocused", true), let r = f.frame { passThrough { Keys.click(at: CGPoint(x: r.midX, y: r.midY)) } }
            into = "“\(f.label)”"
            try? await Task.sleep(for: .milliseconds(150))
        } else {
            await activate(app)
            if let f = AX.focused(), let r = AX.frame(f) { await show(r) }
        }
        guard let focus = AX.focused(), AX.pid(focus) == app.processIdentifier else {
            return "The keyboard isn't in a text box in \(app.localizedName ?? "that app"). Ask them to click where the text should go, or name the box."
        }
        if AX.isSecure(focus) || IsSecureEventInputEnabled() {
            spotlight.hide()
            return "That's a password box. You never type passwords; they'll need to type it themselves."
        }
        if stopped { return stoppedLine }
        pet?.play(.paw)
        let ok = await Keys.type(text)
        spotlight.hide(after: 0.5)
        guard ok else { return stopped ? stoppedLine : "Stopped typing: macOS started guarding the keyboard, as it does for passwords." }
        let short = text.count > 40 ? String(text.prefix(38)) + "…" : text
        remember("Typed “\(short)” in \(app.localizedName ?? "an app")", undo: undoInApp(app))
        return "Typed it into \(into) in \(app.localizedName ?? "the app"). Return wasn't pressed, so nothing was sent."
    }

    /// A keyboard shortcut, like command+s. Ones that quit, close, delete or send are asked first.
    static func keys(_ said: String) async -> String {
        if let s = begin() { return s }
        guard canAct else { return needHands }
        guard let combo = Keys.parse(said) else { return "“\(said)” isn't a key you know. Write it like command+s or shift+tab." }
        let (app, problem) = front()
        guard let app else { return problem! }
        if let no = AX.offLimitsReason(app) { return no }
        guard AX.mayUse(app.bundleIdentifier) else { return notAllowed(app) }
        let search = AX.focused().map { AX.subrole($0) == "AXSearchField" } ?? false
        if Keys.risky(combo, app: app.bundleIdentifier ?? "", inSearchField: search) != nil {
            guard await confirm("Press \(combo.says) in \(app.localizedName ?? "this app")") else {
                return "They said not now, so the keys weren't pressed."
            }
        }
        if stopped { return stoppedLine }
        await activate(app)
        pet?.play(.paw)
        Keys.press(combo)
        remember("Pressed \(combo.says) in \(app.localizedName ?? "an app")", undo: combo.key == "z" ? nil : undoInApp(app))
        try? await Task.sleep(for: .milliseconds(250))
        return "Pressed \(combo.says) in \(app.localizedName ?? "the app")."
    }

    /// The words in the front window, so she can answer questions about it. Stays on this Mac.
    static func read() async -> String {
        let (app, problem) = front()
        guard let app, let pet else { return problem ?? "" }
        if canRead, AX.mayUse(app.bundleIdentifier), let w = AX.frontWindow(of: app) {
            let words = AX.text(of: w, limit: 2800)
            let title = AX.string(w, "AXTitle").map { " “\($0)”" } ?? ""
            return words.isEmpty ? "The front window of \(app.localizedName ?? "the app")\(title) has no text you can read." :
                "The front window of \(app.localizedName ?? "the app")\(title) says:\n\(words)"
        }
        if canSee {
            let lines = await ScreenText.lines(in: ScreenText.frontWindowFrame(without: pet.ownPanels), without: pet.ownPanels)
            let words = lines.map(\.text).joined(separator: "\n")
            return words.isEmpty ? "Couldn't read anything in the front window." : "Words in the front window of \(app.localizedName ?? "the app"), read from the screen:\n\(String(words.prefix(2800)))"
        }
        return canRead ? notAllowed(app) : needRead
    }

    /// The last thing she did, taken back if she can.
    static func undo() async -> String {
        if let s = begin() { return s }
        guard let last = history.last else { return "You haven't done anything yet to undo." }
        guard let undo = last.undo else { return "“\(last.says)” can't be undone by you." }
        history.removeLast()
        return await undo() ? "Undid: \(last.says)." : "Tried to undo “\(last.says)”, but the app had nothing to undo."
    }

    /// Edit > Undo in that app, if it's there and not greyed out.
    static func undoInApp(_ a: NSRunningApplication) -> @MainActor () async -> Bool {
        { [weak a] in
            guard let a, !a.isTerminated, let item = AX.findMenu("Edit > Undo", in: a).first(where: { $0.path?.hasPrefix("Edit") == true }),
                  item.enabled, let el = AX.element(item.id) else { return false }
            await activate(a)
            return AX.press(el)
        }
    }

    static var whatIDid: String {
        guard !history.isEmpty else { return "Nothing yet." }
        let f = RelativeDateTimeFormatter()
        return history.suffix(8).map { "\($0.says) (\(f.localizedString(for: $0.at, relativeTo: .now)))" }.joined(separator: "\n")
    }

    // MARK: Apps and windows

    enum WindowMove: String, CaseIterable { case switchTo, hide, hideOthers, quit, fill, center, leftHalf, rightHalf, topHalf, bottomHalf, minimize, fullScreen, nextDisplay, list }

    static func window(_ move: WindowMove, _ appName: String) async -> String {
        if let s = begin() { return s }
        let named = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        if move == .list {
            let names = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }.compactMap(\.localizedName)
            return "Open apps: " + names.joined(separator: ", ")
        }
        let app = named.isEmpty ? AX.frontApp() : running(named: named)
        if move == .switchTo {
            guard canSwitch else { return "You can't switch apps yet. They can turn on Do things on your Mac in Settings > Advanced." }
            if app == nil, let url = MacActions.findApp(named) {
                let a = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
                return a == nil ? "Couldn't open \(named)." : "Opened \(a?.localizedName ?? named)."
            }
            guard let a = app else { return "\(named) isn't open or installed." }
            await activate(a)
            remember("Switched to \(a.localizedName ?? named)")
            return "Switched to \(a.localizedName ?? named)."
        }
        guard let a = app else { return named.isEmpty ? "Couldn't tell which app they mean." : "\(named) isn't open." }
        let name = a.localizedName ?? "the app"
        switch move {
        case .hide:
            guard canSwitch else { return "You can't hide apps yet. They can turn on Do things on your Mac in Settings > Advanced." }
            a.hide()
            remember("Hid \(name)") { a.unhide() }
            return "Hid \(name)."
        case .hideOthers:
            guard canSwitch else { return "You can't hide apps yet. They can turn on Do things on your Mac in Settings > Advanced." }
            let others = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != a && $0.processIdentifier != getpid() && !$0.isHidden }
            others.forEach { $0.hide() }
            remember("Hid everything but \(name)") { others.forEach { $0.unhide() }; return true }
            return "Hid \(others.count) other apps."
        case .quit:
            guard canSwitch else { return "You can't quit apps yet. They can turn on Do things on your Mac in Settings > Advanced." }
            if let no = AX.offLimitsReason(a) { return no }
            guard await confirm("Quit \(name)") else { return "They said not now, so \(name) is still open." }
            return a.terminate() ? "Asked \(name) to quit. If something isn't saved, it will ask them." : "\(name) didn't quit."
        default: break
        }
        guard canAct else { return needHands }
        guard AX.mayUse(a.bundleIdentifier) else { return notAllowed(a) }
        if let no = AX.offLimitsReason(a) { return no }
        guard let w = AX.frontWindow(of: a) else { return "\(name) has no window open." }
        let before = AX.frame(w)
        if let r = before { await walk(to: CGRect(x: r.midX - 1, y: r.maxY - 30, width: 2, height: 2)) } // by its title bar
        if stopped { return stoppedLine }
        pet?.play(.paw)
        switch move {
        case .minimize:
            AX.set(w, "AXMinimized", true)
            remember("Minimized \(name)") { AX.set(w, "AXMinimized", false) }
            return "Minimized \(name)'s window."
        case .fullScreen:
            let on = !(AX.bool(w, "AXFullScreen") ?? false)
            AX.set(w, "AXFullScreen", on)
            remember("\(on ? "Made" : "Took") \(name) \(on ? "full screen" : "out of full screen")") { AX.set(w, "AXFullScreen", !on) }
            return on ? "Made \(name) full screen." : "Took \(name) out of full screen."
        default: break
        }
        guard let was = before else { return "Couldn't tell where \(name)'s window is." }
        let screens = NSScreen.screens
        let here = screens.first { $0.frame.contains(CGPoint(x: was.midX, y: was.midY)) } ?? NSScreen.main ?? screens[0]
        var area = here.visibleFrame
        if move == .nextDisplay {
            guard screens.count > 1, let i = screens.firstIndex(of: here) else { return "There's only one display." }
            area = screens[(i + 1) % screens.count].visibleFrame
        }
        let to: CGRect = switch move {
        case .fill: area
        case .leftHalf: CGRect(x: area.minX, y: area.minY, width: area.width / 2, height: area.height)
        case .rightHalf: CGRect(x: area.midX, y: area.minY, width: area.width / 2, height: area.height)
        case .topHalf: CGRect(x: area.minX, y: area.midY, width: area.width, height: area.height / 2)
        case .bottomHalf: CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height / 2)
        case .center: CGRect(x: area.midX - min(was.width, area.width) / 2, y: area.midY - min(was.height, area.height) / 2,
                             width: min(was.width, area.width), height: min(was.height, area.height))
        default: CGRect(x: area.minX + (was.minX - here.visibleFrame.minX) / here.visibleFrame.width * area.width,
                        y: area.minY + (was.minY - here.visibleFrame.minY) / here.visibleFrame.height * area.height,
                        width: min(was.width, area.width), height: min(was.height, area.height))
        }
        guard AX.setFrame(w, to) else { return "\(name) wouldn't let its window move." }
        let words = ["fill": "filled the screen with", "center": "centered", "leftHalf": "put on the left half", "rightHalf": "put on the right half",
                     "topHalf": "put on the top half", "bottomHalf": "put on the bottom half", "nextDisplay": "moved to the next display"][move.rawValue] ?? "moved"
        remember("Window: \(words) \(name)") { AX.setFrame(w, was) }
        return "Done: \(words) \(name)'s window."
    }
}

/// Words on buttons and menus that send, delete, buy, quit or give something away. She asks before pressing these.
enum Risk {
    static let words = ["send", "send now", "delete", "remove", "erase", "trash", "move to trash", "bin", "buy", "buy now", "purchase", "pay", "place order", "order",
                        "checkout", "check out", "submit", "post", "publish", "tweet", "share", "quit", "don t save", "dont save", "discard", "sign out",
                        "log out", "logout", "uninstall", "format", "reset", "empty", "transfer", "wire", "invite", "accept", "agree", "allow", "install",
                        "subscribe", "unsubscribe", "replace", "overwrite", "restart", "shut down", "shutdown", "reply", "reply all", "forward", "confirm",
                        "book", "reserve", "donate", "merge", "push", "deploy", "approve", "sign", "archive", "block", "report", "unfollow", "leave",
                        "end call", "hang up", "decline", "reject", "revoke", "grant", "authorize", "permanently", "upload", "force quit", "close account",
                        "deactivate", "cancel order", "cancel subscription", "unsend", "withdraw", "rsvp", "call", "facetime", "venmo", "cash out"]
    static let plain = ["ok", "okay", "yes", "continue", "done", "proceed", "go", "i agree", "next", "got it", "sure"]

    /// What makes it risky, or nil. An OK in an alert that talks about deleting counts too.
    static func check(_ label: String, dialog: String = "") -> String? {
        let l = AX.norm(label)
        if let w = hit(l) { return w }
        if plain.contains(l), let w = hit(AX.norm(dialog)) { return w }
        return nil
    }

    private static func hit(_ s: String) -> String? {
        let padded = " " + s + " "
        return words.first { padded.contains(" " + $0 + " ") }
    }
}

// MARK: Checking by hand

extension Reach {
    /// ./build.sh, then: "Code Cat.app/Contents/MacOS/CodeCat" --check-hands [words to look for]
    /// Reads the app in front after three seconds (switch to it), and prints what she'd find. It never clicks, types or moves anything.
    @MainActor static func selfCheck(_ words: [String]) async {
        var fails = 0
        func expect(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
        print("== Keys")
        for (said, want) in [("command+s", "⌘S"), ("cmd-shift-z", "⇧⌘Z"), ("⌘Q", "⌘Q"), ("return", "↩"), ("ctrl option right", "⌃⌥→"), ("f5", "F5"), ("page down", "Page Down"), ("-", "-")] {
            expect(Keys.parse(said)?.says == want, "\(said) -> \(Keys.parse(said)?.says ?? "nil")")
        }
        expect(Keys.parse("hyper x") == nil, "unknown keys are refused")
        expect(Keys.risky(Keys.parse("command+q")!, app: "com.apple.Safari", inSearchField: false) != nil, "⌘Q asks first")
        expect(Keys.risky(Keys.parse("return")!, app: "com.apple.MobileSMS", inSearchField: false) != nil, "Return in Messages asks first")
        expect(Keys.risky(Keys.parse("return")!, app: "com.apple.Notes", inSearchField: false) == nil, "Return in Notes just goes")
        expect(Keys.risky(Keys.parse("command+c")!, app: "com.apple.Safari", inSearchField: false) == nil, "⌘C just goes")
        print("\n== Asking first")
        expect(Risk.check("Send") != nil, "Send")
        expect(Risk.check("Move to Trash") != nil, "Move to Trash")
        expect(Risk.check("Don't Save") != nil, "Don't Save")
        expect(Risk.check("Buy Now") != nil, "Buy Now")
        expect(Risk.check("OK", dialog: "Are you sure you want to delete 3 items?") != nil, "OK under a delete question")
        expect(Risk.check("OK", dialog: "Export finished.") == nil, "OK under a harmless note")
        expect(Risk.check("Save") == nil, "Save just goes")
        expect(Risk.check("Sender settings") == nil, "words only count whole")
        print("\n== Names")
        expect(AX.score("Export…", "export") == 100, "Export… fits export")
        expect(AX.score("Export as PDF…", "export") == 80, "Export as PDF… fits export a little less")
        expect(AX.tidy("the Export button").words == "export" && AX.tidy("the Export button").role == "AXButton", "the Export button")
        print("\n== Permissions")
        print("Accessibility allowed:", AXIsProcessTrusted(), " Screen Recording:", Screenshot.isAllowed)
        print("Read what's on screen:", canRead, " Click and type for you:", canAct, " Peek:", canSee)
        print("Lessons:", Lessons.names())
        print("\nSwitch to the app to read. Reading it in 3 seconds…")
        try? await Task.sleep(for: .seconds(3))
        guard let app = AX.frontApp() else { print("No app in front."); exit(fails == 0 ? 0 : 1) }
        print("\n== \(app.localizedName ?? "?") (\(app.bundleIdentifier ?? "?"))")
        if let no = AX.offLimitsReason(app) { print("Off limits:", no) }
        guard AX.mayUse(app.bundleIdentifier) else { print("The Mac doesn't let Code Cat read this app."); exit(fails == 0 ? 0 : 1) }
        if let w = AX.frontWindow(of: app) { print(String(AX.text(of: w, limit: 1200))) }
        for want in words.isEmpty ? ["OK", "File > Close", "search"] : words {
            let found = AX.find(want, in: app).prefix(3).map { "\($0.kind) “\($0.label)” \($0.score)\($0.frame == nil ? " (hidden)" : "")" }
            let menus = AX.findMenu(want, in: app).prefix(3).map { "\($0.path ?? "") \($0.score)\($0.enabled ? "" : " (greyed out)")" }
            print("\n\(want):\n  window: \(found.isEmpty ? "nothing" : found.joined(separator: "; "))\n  menus: \(menus.isEmpty ? "nothing" : menus.joined(separator: "; "))")
        }
        print("\nNothing was clicked or typed.")
        exit(fails == 0 ? 0 : 1)
    }
}
