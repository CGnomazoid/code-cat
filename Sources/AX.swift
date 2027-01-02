import AppKit
import ApplicationServices

/// Reading and pressing things in other apps with Accessibility. Only used when Read what's on screen or
/// Click and type for you is on in Settings > Advanced, and the Mac allows it. Nothing here leaves the Mac.
///
/// Coordinates: Accessibility measures from the top left of the main screen. Everything this file hands out
/// is in AppKit's, from the bottom left, like the rest of Code Cat.
@MainActor
enum AX {
    static let systemWide = AXUIElementCreateSystemWide()

    /// Whether the Mac lets her read and press things in this app. From macOS 27.3 people can allow single apps. Never asks.
    static func mayUse(_ bundleID: String?) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        guard #available(macOS 27.3, *), let bundleID else { return true }
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleID] as CFDictionary)
    }

    /// From macOS 27.3 the plain "trusted" is yes once any one app is allowed, so it says nothing about the others.
    static var asksPerApp: Bool { if #available(macOS 27.3, *) { true } else { false } }

    /// Allowed in every app, not just some.
    static var everywhere: Bool {
        guard AXIsProcessTrusted() else { return false }
        guard #available(macOS 27.3, *) else { return true }
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: kAXTrustedCheckTargetAllApplications] as CFDictionary)
    }

    /// The Mac's own question about every app, the access other computer-use apps have. It can show nothing when Code Cat is
    /// already on the list for a few apps, so the card in System Settings goes with it.
    static func askForEverywhere() {
        var ask: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if #available(macOS 27.3, *) { ask[kAXTrustedCheckOptionTargetBundleIdentifier as String] = kAXTrustedCheckTargetAllApplications }
        _ = AXIsProcessTrustedWithOptions(ask as CFDictionary)
    }

    private static var woken: [pid_t: Double] = [:]

    /// Electron apps (Claude, Slack, VS Code) keep their windows' contents hidden until asked. Asks, and waits for them to show up.
    static func wake(_ a: NSRunningApplication) async {
        let pid = a.processIdentifier, e = app(a), fresh = woken[pid] == nil
        guard AXUIElementSetAttributeValue(e, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success else { return }
        let used = ProcessInfo.processInfo.systemUptime
        woken[pid] = used
        if fresh {
            for _ in 0..<12 {
                if let w = frontWindow(of: a), showsPage(w) { break }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        // It slows the app a little, so not for longer than needed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            MainActor.assumeIsolated {
                guard woken[pid] == used else { return }
                woken[pid] = nil
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, kCFBooleanFalse)
            }
        }
    }

    /// Whether a window's web page has filled in. Its title bar is there from the start, so that says nothing.
    private static func showsPage(_ w: AXUIElement) -> Bool {
        var queue = [w], seen = 0, inPage = false
        while !queue.isEmpty, seen < 400 {
            let e = queue.removeFirst(); seen += 1
            let r = role(e)
            if r == "AXWebArea", !inPage { inPage = true; queue = children(e); continue }
            if inPage, ["AXButton", "AXLink", "AXStaticText", "AXTextArea"].contains(r) { return true }
            queue += children(e)
        }
        return false
    }

    // MARK: Reading one element

    /// How long a busy app gets to answer, in seconds, so it can't freeze her. The limit only holds for the one element
    /// it's set on, not for what's inside it, so everything that talks to an app sets it. Otherwise it's six seconds each time.
    static let patience: Float = 0.4

    static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        AXUIElementSetMessagingTimeout(e, patience)
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    /// Whether an app is answering at all right now.
    static func answers(_ app: AXUIElement) -> Bool {
        var v: CFTypeRef?
        AXUIElementSetMessagingTimeout(app, patience)
        return AXUIElementCopyAttributeValue(app, "AXRole" as CFString, &v) != .cannotComplete
    }

    static func string(_ e: AXUIElement, _ name: String) -> String? {
        guard let s = value(e, name) as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    static func bool(_ e: AXUIElement, _ name: String) -> Bool? { (value(e, name) as? NSNumber)?.boolValue }

    static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = value(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func elements(_ e: AXUIElement, _ name: String) -> [AXUIElement] {
        guard let a = value(e, name) as? [AnyObject] else { return [] }
        return a.compactMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }

    static func children(_ e: AXUIElement) -> [AXUIElement] { elements(e, "AXChildren") }
    static func role(_ e: AXUIElement) -> String { string(e, "AXRole") ?? "" }
    static func subrole(_ e: AXUIElement) -> String { string(e, "AXSubrole") ?? "" }
    static func isEnabled(_ e: AXUIElement) -> Bool { bool(e, "AXEnabled") ?? true }

    static func pid(_ e: AXUIElement) -> pid_t {
        var p: pid_t = 0
        AXUIElementGetPid(e, &p)
        return p
    }

    /// Password boxes. She never types in them, never reads them, and Teach mode never keeps what's typed there.
    static func isSecure(_ e: AXUIElement) -> Bool {
        role(e) == "AXSecureTextField" || subrole(e) == "AXSecureTextField"
    }

    /// Where it is on screen, or nil for things with no place, like the items of a menu that's closed.
    static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = value(e, "AXPosition"), let s = value(e, "AXSize"),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(s as! AXValue, .cgSize, &sz), sz.width > 1, sz.height > 1 else { return nil }
        return flip(CGRect(origin: pt, size: sz))
    }

    /// Between Accessibility's top-left coordinates and AppKit's bottom-left ones. The same math works both ways.
    static func flip(_ r: CGRect) -> CGRect {
        let top = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
    }

    /// What people would call it: its title, its description, the text beside it. Never what's typed in a text box.
    static func label(_ e: AXUIElement) -> String {
        let r = role(e)
        if let t = string(e, "AXTitle") { return t }
        if let d = string(e, "AXDescription") { return d }
        if ["AXStaticText", "AXLink", "AXHeading", "AXMenuButton", "AXPopUpButton", "AXRadioButton", "AXCell"].contains(r), let v = string(e, "AXValue") { return v }
        if let t = element(e, "AXTitleUIElement").flatMap({ string($0, "AXValue") ?? string($0, "AXTitle") }) { return t }
        if let p = string(e, "AXPlaceholderValue") { return p }
        if let h = string(e, "AXHelp") { return h }
        // Links and cells often keep their words one level down.
        if ["AXLink", "AXCell", "AXRow", "AXButton"].contains(r) {
            for c in children(e).prefix(4) where role(c) == "AXStaticText" { if let v = string(c, "AXValue") { return v } }
        }
        return ""
    }

    // MARK: Doing things

    /// True once the app has the press, even if it's too busy to say so: a button that opens a dialog often doesn't answer
    /// until the dialog closes. Clicking as well would press it twice.
    @discardableResult static func press(_ e: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(e, patience)
        return took(AXUIElementPerformAction(e, "AXPress" as CFString))
    }
    nonisolated static func took(_ r: AXError) -> Bool { r == .success || r == .cannotComplete }

    @discardableResult static func set(_ e: AXUIElement, _ name: String, _ on: Bool) -> Bool {
        let v: CFBoolean = on ? kCFBooleanTrue : kCFBooleanFalse
        AXUIElementSetMessagingTimeout(e, patience)
        return AXUIElementSetAttributeValue(e, name as CFString, v) == .success
    }

    /// Moves and sizes a window. The size goes twice, because a window can't grow past the screen's edge from where it was.
    @discardableResult static func setFrame(_ w: AXUIElement, _ r: CGRect) -> Bool {
        let top = flip(r)
        var pt = top.origin, sz = top.size
        guard let p = AXValueCreate(.cgPoint, &pt), let s = AXValueCreate(.cgSize, &sz) else { return false }
        AXUIElementSetMessagingTimeout(w, patience)
        let a = AXUIElementSetAttributeValue(w, "AXSize" as CFString, s)
        let b = AXUIElementSetAttributeValue(w, "AXPosition" as CFString, p)
        AXUIElementSetAttributeValue(w, "AXSize" as CFString, s)
        return a == .success || b == .success
    }

    // MARK: Apps and windows

    /// The app they're using. Code Cat's own windows don't count: talking to her shouldn't make her forget where you were.
    static var lastOther: NSRunningApplication?
    static func frontApp() -> NSRunningApplication? {
        if let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != getpid() { return f }
        return lastOther.flatMap { $0.isTerminated ? nil : $0 }
    }

    static func app(_ a: NSRunningApplication) -> AXUIElement {
        let e = AXUIElementCreateApplication(a.processIdentifier)
        AXUIElementSetMessagingTimeout(e, patience)
        return e
    }

    static func frontWindow(of a: NSRunningApplication) -> AXUIElement? {
        let e = app(a)
        return element(e, "AXFocusedWindow") ?? element(e, "AXMainWindow") ?? elements(e, "AXWindows").first
    }

    /// The window of an app that sits at this frame, for a window found with CGWindowList.
    static func window(of a: NSRunningApplication, at f: CGRect) -> AXUIElement? {
        let all = elements(app(a), "AXWindows")
        return all.first { frame($0).map { abs($0.minX - f.minX) < 6 && abs($0.maxY - f.maxY) < 6 && abs($0.width - f.width) < 8 } ?? false }
            ?? all.first { frame($0)?.intersects(f) ?? false }
    }

    /// The element under a point on screen, from any app.
    static func element(at p: CGPoint) -> AXUIElement? {
        let top = NSScreen.screens.first?.frame.height ?? 0
        var e: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(p.x), Float(top - p.y), &e) == .success else { return nil }
        return e
    }

    /// What has the keyboard in this app. Asked of the app itself: the Mac-wide question isn't answered when only some apps are allowed.
    static func focused(in a: NSRunningApplication) -> AXUIElement? { element(app(a), "AXFocusedUIElement") }

    /// The window an element is in, and that window's title.
    static func windowOf(_ e: AXUIElement) -> AXUIElement? {
        if role(e) == "AXWindow" { return e }
        return element(e, "AXWindow") ?? element(e, "AXTopLevelUIElement")
    }

    /// The address of the page in the front browser window, straight from the page itself.
    static func frontPageURL() -> URL? {
        guard let a = frontApp(), mayUse(a.bundleIdentifier), let w = frontWindow(of: a) else { return nil }
        var queue = [w], seen = 0
        while !queue.isEmpty, seen < 400 {
            let e = queue.removeFirst(); seen += 1
            if role(e) == "AXWebArea" {
                if let u = value(e, "AXURL") as? URL { return u }
                if let s = value(e, "AXURL") as? String, let u = URL(string: s) { return u }
            }
            queue += children(e)
        }
        return nil
    }

    // MARK: Finding things by name

    /// Something she found: kept by number, so the element itself never leaves this file.
    struct Found {
        let id: Int
        let role: String
        let label: String
        let frame: CGRect?
        let enabled: Bool
        var path: String?     // "File > Export…" for menu items
        var inDialog = false
        var score = 0
        var dialogText = ""   // the words of the sheet or alert it's in, to tell an OK that deletes from one that doesn't
        let app: String       // bundle ID
        let appName: String
        var kind: String { Self.kinds[role] ?? "item" }
        static let kinds = ["AXButton": "button", "AXMenuItem": "menu item", "AXMenuBarItem": "menu", "AXCheckBox": "checkbox", "AXRadioButton": "tab or option",
                            "AXPopUpButton": "pop-up menu", "AXMenuButton": "menu button", "AXLink": "link", "AXTextField": "text box", "AXTextArea": "text box",
                            "AXComboBox": "text box", "AXCell": "cell", "AXRow": "row", "AXStaticText": "text", "AXDisclosureTriangle": "disclosure arrow",
                            "AXSlider": "slider", "AXImage": "picture", "AXTab": "tab"]
    }

    private static var kept: [Int: AXUIElement] = [:]
    private static var nextID = 1
    static func keep(_ e: AXUIElement) -> Int {
        if kept.count > 600 { kept = [:] } // a fresh search each question, so old ones can go
        nextID += 1; kept[nextID] = e
        return nextID
    }
    static func element(_ id: Int) -> AXUIElement? { kept[id] }

    static let clickable: Set<String> = ["AXButton", "AXMenuItem", "AXMenuBarItem", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
                                         "AXLink", "AXTextField", "AXTextArea", "AXComboBox", "AXCell", "AXRow", "AXDisclosureTriangle", "AXTab",
                                         "AXStaticText", "AXImage", "AXSlider", "AXIncrementor", "AXColorWell"]
    nonisolated static let typable: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]

    /// Words people add that aren't part of the name: "the Export button".
    nonisolated static func tidy(_ said: String) -> (words: String, role: String?) {
        var w = " " + said.lowercased().replacingOccurrences(of: "“", with: "").replacingOccurrences(of: "”", with: "").replacingOccurrences(of: "\"", with: "") + " "
        var role: String?
        let hints: [(String, String)] = [(" button ", "AXButton"), (" link ", "AXLink"), (" checkbox ", "AXCheckBox"), (" check box ", "AXCheckBox"),
                                         (" tab ", "AXRadioButton"), (" field ", "AXTextField"), (" text box ", "AXTextField"), (" box ", "AXTextField"),
                                         (" menu item ", "AXMenuItem"), (" pop-up ", "AXPopUpButton"), (" dropdown ", "AXPopUpButton"), (" icon ", "AXButton")]
        for (h, r) in hints where w.contains(h) { role = role ?? r; w = w.replacingOccurrences(of: h, with: " ") }
        for filler in [" the ", " a ", " an ", " on ", " called ", " named ", " labeled ", " labelled ", " that says ", " says "] {
            w = w.replacingOccurrences(of: filler, with: " ")
        }
        return (w.split(separator: " ").joined(separator: " "), role)
    }

    nonisolated static func norm(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined(separator: " ")
            .split(separator: " ").joined(separator: " ")
    }

    /// How well a name fits what was asked, 0 to 100.
    nonisolated static func score(_ label: String, _ want: String) -> Int {
        let l = norm(label), w = norm(want)
        guard !l.isEmpty, !w.isEmpty else { return 0 }
        if l == w { return 100 }
        if l.count > 80 { return l.contains(w) && w.count > 6 ? 30 : 0 } // a paragraph isn't a button
        if l.hasPrefix(w + " ") || l.hasSuffix(" " + w) { return 80 }
        if l.contains(w) { return w.count >= 3 ? 60 : 0 }
        let lw = Set(l.split(separator: " ")), ww = w.split(separator: " ")
        let hit = ww.filter { lw.contains($0) }.count
        if hit == ww.count { return 50 }
        return hit > 0 && hit * 2 >= ww.count && ww.count > 1 ? 20 + hit * 5 : 0
    }

    /// One of the controls on her list, ready to press.
    static func found(_ c: Choices.Control, in a: NSRunningApplication) -> Found? {
        guard let e = c.element else { return nil }
        // A closed menu's commands have no place of their own, so the menu lights up.
        let top = c.path.flatMap { p in element(app(a), "AXMenuBar").flatMap { children($0).first { p.hasPrefix((string($0, "AXTitle") ?? "?") + " > ") } } }
        return Found(id: keep(e), role: c.role, label: c.label, frame: frame(top ?? e), enabled: isEnabled(e), path: c.path, inDialog: c.dialog, dialogText: c.words,
                     app: a.bundleIdentifier ?? "", appName: a.localizedName ?? "the app")
    }

    /// How good a match is once what it is and where it is count too.
    nonisolated static func rank(_ fit: Int, role r: String, hint: String?, enabled: Bool, hidden: Bool = false, window: Int = 0, dialog: Bool) -> Int {
        var s = fit
        if let hint { s += (r == hint || (hint == "AXTextField" && typable.contains(r))) ? 15 : -10 }
        if r == "AXButton" || r == "AXMenuItem" || r == "AXLink" { s += 8 }
        if r == "AXStaticText" || r == "AXImage" { s -= 12 }
        if !enabled { s -= 30 }
        if hidden { s -= 40 }   // off screen
        s -= window * 5         // the window in front first
        if dialog { s += 10 }   // an open sheet is usually what they mean
        return s
    }

    /// Finds things in the app's front window (and its other windows) by what they're called, best match first.
    /// Gives up after a few thousand elements or a second and a half, so a huge web page can't freeze her.
    static func find(_ said: String, in a: NSRunningApplication, typing: Bool = false, limit: Int = 5) -> [Found] {
        let (want, roleHint) = tidy(said)
        guard !want.isEmpty else { return [] }
        let appEl = app(a)
        var roots: [AXUIElement] = []
        if let w = element(appEl, "AXFocusedWindow") { roots.append(w) }
        for w in elements(appEl, "AXWindows") where !roots.contains(where: { CFEqual($0, w) }) { roots.append(w) }
        var scored: [(Int, AXUIElement, String, String, Bool, String)] = []
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        var seen = 0
        for (number, root) in roots.prefix(4).enumerated() {
            var queue: [(AXUIElement, Bool, String)] = [(root, false, "")]
            while !queue.isEmpty, seen < 5000, ProcessInfo.processInfo.systemUptime < deadline {
                let (e, inDialog, dialogText) = queue.removeFirst(); seen += 1
                let r = role(e), sub = subrole(e)
                var dialog = inDialog, words = dialogText
                if r == "AXSheet" || sub == "AXDialog" || sub == "AXSystemDialog" || sub == "AXFloatingWindow" && r == "AXWindow" {
                    dialog = true; words = text(of: e, limit: 600, nodes: 120)
                }
                if clickable.contains(r) || typable.contains(sub) {
                    let okRole = typing ? (typable.contains(r) || typable.contains(sub)) && !isSecure(e) : true
                    if okRole {
                        let name = label(e), fit = score(name, want)
                        if fit > 0 {
                            let s = rank(fit, role: r, hint: roleHint, enabled: isEnabled(e), hidden: frame(e) == nil, window: number, dialog: dialog)
                            scored.append((s, e, r, name, dialog, words))
                        }
                    }
                }
                // Not into closed menus: those are for chooseMenu.
                if r != "AXMenu" && r != "AXMenuBar" { queue += children(e).map { ($0, dialog, words) } }
            }
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(limit).filter { $0.0 > 15 }.map {
            Found(id: keep($0.1), role: $0.2, label: $0.3, frame: frame($0.1), enabled: isEnabled($0.1), inDialog: $0.4, score: $0.0, dialogText: $0.5,
                  app: a.bundleIdentifier ?? "", appName: a.localizedName ?? "the app")
        }
    }

    /// How well a menu command fits once the menus it's in count too: every earlier part has to fit somewhere along the way.
    nonisolated static func menuRank(_ fit: Int, path: [String], parts: [String]) -> Int {
        guard fit > 0, parts.count > 1 else { return fit }
        return parts.dropLast().allSatisfy { p in path.dropLast().contains { score($0, p) >= 50 } } ? fit + 20 : fit - 40
    }

    /// Every command in the app's menus, without opening them. Not the Apple menu.
    static func menuItems(of a: NSRunningApplication) async -> [(path: [String], item: AXUIElement)] {
        guard let bar = element(app(a), "AXMenuBar") else { return [] }
        var out: [([String], AXUIElement)] = [], seen = 0
        let end = ProcessInfo.processInfo.systemUptime + 1
        var breath = Choices.Breath()
        func walk(_ menu: AXUIElement, _ path: [String]) async {
            // History and Bookmarks can hold a thousand.
            for item in children(menu).prefix(60) where seen < 1500 && ProcessInfo.processInfo.systemUptime < end {
                seen += 1
                await breath.take()
                guard let title = string(item, "AXTitle") else { continue }
                if let sub = children(item).first(where: { role($0) == "AXMenu" }) { if path.count < 3 { await walk(sub, path + [title]) } }
                else { out.append((path + [title], item)) }
            }
        }
        for top in children(bar) {
            guard let title = string(top, "AXTitle"), title != "Apple", let menu = children(top).first(where: { role($0) == "AXMenu" }) else { continue }
            await walk(menu, [title])
        }
        return out
    }

    /// A menu command, by its name or its path ("File > Export…", "Export", "view then show sidebar").
    /// Menus don't have to be open: their items can be read and pressed from the menu bar.
    static func findMenu(_ said: String, in a: NSRunningApplication) -> [Found] {
        guard let bar = element(app(a), "AXMenuBar") else { return [] }
        let parts = said.replacingOccurrences(of: "→", with: ">").replacingOccurrences(of: " then ", with: ">").replacingOccurrences(of: "|", with: ">")
            .split(separator: ">").map { tidy(String($0)).words }.filter { !$0.isEmpty }
        guard let last = parts.last else { return [] }
        var out: [(Int, AXUIElement, String, CGRect?)] = []
        var seen = 0
        func walk(_ menu: AXUIElement, _ path: [String], _ topFrame: CGRect?, depth: Int) {
            for item in children(menu) where seen < 3000 {
                seen += 1
                let title = string(item, "AXTitle") ?? ""
                guard !title.isEmpty else { continue }
                let here = path + [title]
                var s = menuRank(score(title, last), path: here, parts: parts)
                if s > 15 {
                    if !isEnabled(item) { s -= 30 }
                    out.append((s, item, here.joined(separator: " > "), topFrame))
                }
                if depth < 3, let sub = children(item).first(where: { role($0) == "AXMenu" }) { walk(sub, here, topFrame, depth: depth + 1) }
            }
        }
        for top in children(bar) {
            let title = string(top, "AXTitle") ?? ""
            guard !title.isEmpty, title != "Apple" || parts.count > 1 else { continue }
            if parts.count == 1, score(title, last) >= 80, role(top) == "AXMenuBarItem" {
                out.append((70, top, title, frame(top))) // "open the File menu"
            }
            if let menu = children(top).first(where: { role($0) == "AXMenu" }) { walk(menu, [title], frame(top), depth: 1) }
        }
        return out.sorted { $0.0 > $1.0 }.prefix(5).map {
            var f = Found(id: keep($0.1), role: role($0.1), label: string($0.1, "AXTitle") ?? "", frame: $0.3, enabled: isEnabled($0.1),
                          app: a.bundleIdentifier ?? "", appName: a.localizedName ?? "the app")
            f.path = $0.2
            f.score = $0.0
            return f
        }
    }

    // MARK: Reading a window

    /// The words in a window, top to bottom as the app lists them: text, headings, buttons, what's in text boxes.
    /// Password boxes are skipped.
    static func text(of root: AXUIElement, limit: Int = 4000, nodes: Int = 4000) -> String {
        var out: [String] = [], total = 0, seen = 0
        var queue = [root]
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        while !queue.isEmpty, seen < nodes, total < limit, ProcessInfo.processInfo.systemUptime < deadline {
            let e = queue.removeFirst(); seen += 1
            let r = role(e)
            if isSecure(e) { continue }
            var line: String?
            switch r {
            case "AXStaticText", "AXHeading": line = string(e, "AXValue") ?? string(e, "AXTitle") ?? string(e, "AXDescription")
            case "AXTextArea", "AXTextField", "AXComboBox": line = string(e, "AXValue").map { v in (label(e).isEmpty ? "" : label(e) + ": ") + v }
            case "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton":
                let l = label(e); line = l.isEmpty ? nil : "[\(l)]"
            case "AXImage": line = string(e, "AXDescription").map { "(picture: \($0))" }
            default: break
            }
            if let l = line?.replacingOccurrences(of: "\n\n\n", with: "\n\n"), !l.isEmpty, out.last != l {
                out.append(l); total += l.count + 1
            }
            if r != "AXMenuBar" && r != "AXMenu" { queue += children(e) }
        }
        let s = out.joined(separator: "\n")
        return s.count > limit ? String(s.prefix(limit)) + "…" : s
    }

    // MARK: Places she keeps out of

    /// Apps she never clicks or types in: sign-in and password prompts, permission questions, password managers.
    static let offLimits: Set<String> = ["com.apple.SecurityAgent", "com.apple.loginwindow", "com.apple.coreautha", "com.apple.LocalAuthentication.UIAgent",
                                         "com.apple.UserNotificationCenter", "com.apple.accessibility.universalAccessAuthWarn", "com.apple.keychainaccess",
                                         "com.apple.Passwords", "com.apple.CoreServicesUIAgent", "com.apple.tccd", "com.apple.ScreenContinuity"]
    static let passwordApps = ["com.1password", "com.agilebits", "com.bitwarden", "com.lastpass", "com.dashlane", "com.keepersecurity", "org.keepassxc", "com.nordpass"]

    /// Nil when she may work there; otherwise what to tell them.
    static func offLimitsReason(_ a: NSRunningApplication, window: AXUIElement? = nil) -> String? {
        let id = a.bundleIdentifier ?? ""
        if id == Bundle.main.bundleIdentifier || a.processIdentifier == getpid() { return "That's my own window. You can click it yourself." }
        if offLimits.contains(id) || passwordApps.contains(where: { id.hasPrefix($0) }) {
            return "I stay out of password and permission windows. That one's yours to answer."
        }
        if id == "com.apple.systempreferences" || id == "com.apple.Settings" {
            let title = (window ?? frontWindow(of: a)).flatMap { string($0, "AXTitle") } ?? ""
            if title.localizedCaseInsensitiveContains("privacy") || title.localizedCaseInsensitiveContains("password") || title.localizedCaseInsensitiveContains("users") {
                return "I don't change privacy, password or account settings. You can do that one yourself."
            }
        }
        return nil
    }
}
