import AppKit
import FoundationModels

/// A few things she can do or check on the Mac when you ask her (Talk to Astra, or the Apple Intelligence assistant).
///
/// - Checks (disk space, battery, memory, network address, uptime, macOS version, what's busy) only read, need no
///   permission and are always there. They run fixed programs with fixed arguments: the model never writes a command.
/// - Actions (open an app or a part of System Settings, show a folder, dark or light mode, volume, Music, a shortcut) are off until
///   "Do things on your Mac" is on in Settings > Advanced. They just run, except a shortcut, which can do anything, so she asks first. The model only picks from
///   this list; it can't run a script or a command of its own. Dark and light mode (System Events) and Music each need
///   Automation, which the Mac asks for the first time. Shortcuts run with the built-in `shortcuts` command, and only
///   ones already in their list. Nothing here deletes, sends or buys, unless a shortcut of theirs does.
enum MacActions {
    // MARK: Checks

    enum Check: String, CaseIterable { case diskSpace, battery, memory, ipAddress, uptime, macOSVersion, busiestApps, shortcutNames }

    static func check(_ c: Check) async -> String {
        switch c {
        case .diskSpace:
            let home = URL(fileURLWithPath: NSHomeDirectory())
            guard let v = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
                  let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity else { return "Couldn't read the disk." }
            let f = ByteCountFormatter(); f.countStyle = .file
            return "\(f.string(fromByteCount: free)) free of \(f.string(fromByteCount: Int64(total))) on the startup disk."
        case .battery:
            let out = await run("/usr/bin/pmset", ["-g", "batt"]) ?? ""
            let lines = out.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let line = lines.first(where: { $0.contains("%") }) else { return "This Mac has no battery, or it couldn't be read." }
            let power = lines.first?.replacingOccurrences(of: "Now drawing from ", with: "").replacingOccurrences(of: "'", with: "") ?? ""
            let detail = line.split(separator: "\t").dropFirst().joined(separator: " ").replacingOccurrences(of: " present: true", with: "")
            return "Battery: \(detail). Power: \(power)."
        case .memory:
            let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
            let free = (await run("/usr/bin/memory_pressure", ["-Q"]) ?? "").split(separator: "\n").first { $0.contains("free percentage") }
            return "\(Int(total.rounded())) GB of memory. " + (free.map { $0.trimmingCharacters(in: .whitespaces) + "." } ?? "")
        case .ipAddress:
            var found: [String] = []
            for i in ["en0", "en1", "en2"] {
                if let ip = await run("/usr/sbin/ipconfig", ["getifaddr", i])?.trimmingCharacters(in: .whitespacesAndNewlines), !ip.isEmpty { found.append("\(ip) (\(i))") }
            }
            return found.isEmpty ? "No network address. The Mac may be offline." : "Address on your local network: " + found.joined(separator: ", ") + "."
        case .uptime:
            let f = DateComponentsFormatter(); f.allowedUnits = [.day, .hour, .minute]; f.unitsStyle = .full; f.maximumUnitCount = 2
            return "Up for \(f.string(from: ProcessInfo.processInfo.systemUptime) ?? "a while") since it last started."
        case .macOSVersion:
            return "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)."
        case .busiestApps:
            let out = await run("/bin/ps", ["-Aceo", "pcpu,pmem,comm", "-r"]) ?? ""
            let rows = out.split(separator: "\n").dropFirst().prefix(5).map { row -> String in
                let p = row.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
                return p.count == 3 ? "\(p[2]): \(p[0])% CPU, \(p[1])% memory" : String(row)
            }
            return rows.isEmpty ? "Couldn't see what's running." : "Busiest right now:\n" + rows.joined(separator: "\n")
        case .shortcutNames:
            let all = await shortcuts()
            return all.isEmpty ? "No shortcuts on this Mac, or the Shortcuts list couldn't be read." : "Their shortcuts: " + all.prefix(40).joined(separator: ", ")
        }
    }

    /// A fixed program with fixed arguments, no shell. Gives up after `seconds`.
    static func run(_ path: String, _ args: [String], seconds: Double = 5) async -> String? {
        await withCheckedContinuation { (k: CheckedContinuation<String?, Never>) in
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            let once = Once()
            p.terminationHandler = { _ in
                let d = out.fileHandleForReading.readDataToEndOfFile()
                once.run { k.resume(returning: String(decoding: d, as: UTF8.self)) }
            }
            do { try p.run() } catch { return once.run { k.resume(returning: nil) } }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
                if p.isRunning { p.terminate() }
                once.run { k.resume(returning: nil) }
            }
        }
    }

    // MARK: Actions

    enum Kind: String { case openApp, openWebsite, openSettings, showFolder, darkMode, lightMode, setVolume, mute, playMusic, pauseMusic, nextTrack, previousTrack, runShortcut }

    /// What she'll do, worked out before she asks, so the question says exactly what will happen.
    struct Plan: Sendable {
        let says: String   // "Open Safari"
        var asks = false   // only shortcuts, since a shortcut can do anything
        let run: @MainActor @Sendable () async -> String
    }

    @MainActor static func plan(_ kind: Kind, _ detail: String) async -> Plan? {
        let d = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .openApp:
            guard let app = findApp(d) else { return nil }
            let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            return Plan(says: "Open \(name)") {
                guard let a = try? await NSWorkspace.shared.openApplication(at: app, configuration: .init()) else { return "\(name) didn't open." }
                // Until it's in front, or her next step would land in the app that was there before.
                for _ in 0..<50 where !(a.isFinishedLaunching && NSWorkspace.shared.frontmostApplication?.processIdentifier == a.processIdentifier) {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                return "Opened \(name)."
            }
        case .openWebsite:
            guard let url = webAddress(d) else { return nil }
            let shown = (url.host() ?? d).replacingOccurrences(of: "www.", with: "") + (url.path().count > 1 ? url.path() : "")
            return Plan(says: "Open \(shown) in your browser") {
                NSWorkspace.shared.open(url) ? "Opened \(shown) in their browser." : "The browser didn't open \(shown)."
            }
        case .openSettings:
            let (name, id) = pane(d)
            return Plan(says: "Open System Settings" + (id == nil ? "" : " to \(name)")) {
                let u = id.flatMap { URL(string: "x-apple.systempreferences:" + $0) } ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")
                return NSWorkspace.shared.open(u) ? "Opened System Settings\(id == nil ? "" : " to \(name)")." : "System Settings didn't open."
            }
        case .showFolder:
            guard let f = folder(d) else { return nil }
            return Plan(says: "Show your \(f.0) folder in Finder") {
                NSWorkspace.shared.open(f.1) ? "Showed \(f.0) in Finder." : "Finder didn't open \(f.0)."
            }
        case .darkMode, .lightMode:
            let dark = kind == .darkMode
            return Plan(says: "Switch your Mac to \(dark ? "Dark" : "Light") Mode") {
                let ok = appleScript("tell application \"System Events\" to tell appearance preferences to set dark mode to \(dark)")
                return ok ? "Switched to \(dark ? "Dark" : "Light") Mode." : "That didn't work. The Mac may need Code Cat allowed for System Events in System Settings > Privacy & Security > Automation."
            }
        case .setVolume:
            guard let n = Int(d.filter(\.isNumber)).map({ min(100, max(0, $0)) }) else { return nil }
            return Plan(says: "Set the volume to \(n)%") {
                appleScript("set volume output volume \(n) without output muted") ? "Volume is at \(n)%." : "The volume didn't change."
            }
        case .mute:
            return Plan(says: "Mute your Mac") {
                appleScript("set volume with output muted") ? "Muted." : "Couldn't mute."
            }
        case .playMusic:
            guard !d.isEmpty else {
                return Plan(says: "Play Music") { appleScript("tell application \"Music\" to play") ? "Music is playing." : musicTrouble }
            }
            return Plan(says: "Play “\(d)”") { await playInMusic(d) }
        case .pauseMusic:
            return Plan(says: "Pause the music") {
                if CatalogMusic.isPlaying { CatalogMusic.pause(); return "Paused." }
                return appleScript("tell application \"Music\" to pause") ? "Paused." : musicTrouble
            }
        case .nextTrack:
            return Plan(says: "Skip to the next song") {
                if CatalogMusic.isPlaying { return await CatalogMusic.next() ? "Skipped." : "That was the last one." }
                return appleScript("tell application \"Music\" to next track") ? "Skipped." : musicTrouble
            }
        case .previousTrack:
            return Plan(says: "Go back a song") {
                if CatalogMusic.isPlaying { return await CatalogMusic.previous() ? "Went back." : "That was the first one." }
                return appleScript("tell application \"Music\" to previous track") ? "Went back." : musicTrouble
            }
        case .runShortcut:
            let all = await shortcuts()
            let want = d.lowercased()
            guard !want.isEmpty, let name = all.first(where: { $0.lowercased() == want }) ?? all.first(where: { $0.lowercased().contains(want) })
                    ?? all.first(where: { want.contains($0.lowercased()) && $0.count > 3 }) else { return nil }
            return Plan(says: "Run your shortcut “\(name)”", asks: true) {
                Task.detached { _ = await run("/usr/bin/shortcuts", ["run", name], seconds: 60) }
                return "Started the shortcut “\(name)”."
            }
        }
    }

    static let musicTrouble = "Music didn't answer. The Mac may need Code Cat allowed for Music in System Settings > Privacy & Security > Automation."

    /// Their library first (a song, playlist or artist, in the Music app). Then Apple Music's catalog with MusicKit. Without
    /// MusicKit, the exact song opens in Music for them to press play, and only as a last resort a search.
    @MainActor static func playInMusic(_ what: String) async -> String {
        let q = what.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Music"
            set hits to (every track of library playlist 1 whose name is "\(q)")
            if hits is {} then set hits to (every track of library playlist 1 whose name contains "\(q)")
            if hits is not {} then
                play item 1 of hits
                return "Playing " & name of item 1 of hits & " by " & artist of item 1 of hits & "."
            end if
            set lists to (every user playlist whose name contains "\(q)")
            if lists is not {} then
                play item 1 of lists
                return "Playing the playlist " & name of item 1 of lists & "."
            end if
            set hits to (every track of library playlist 1 whose artist contains "\(q)")
            if hits is not {} then
                play item 1 of hits
                return "Playing " & name of item 1 of hits & " by " & artist of item 1 of hits & "."
            end if
            return ""
        end tell
        """
        var problem: NSDictionary?
        let said = NSAppleScript(source: script)?.executeAndReturnError(&problem).stringValue ?? ""
        if problem == nil, !said.isEmpty { return said }
        if let played = await CatalogMusic.play(what) { return played }
        if let opened = await CatalogMusic.openInMusic(what) { return opened }
        if problem != nil { return musicTrouble }
        var c = URLComponents(string: "music://music.apple.com/search")!
        c.queryItems = [.init(name: "term", value: what)]
        guard let u = c.url, NSWorkspace.shared.open(u) else { return "It isn't in their library, and Music's search didn't open." }
        return "It isn't in their library, so Music is showing a search for it. They can press play there."
    }

    /// Their shortcuts, from the built-in shortcuts command. No permission needed.
    static func shortcuts() async -> [String] {
        (await run("/usr/bin/shortcuts", ["list"]) ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Standard Additions (volume) run inside Code Cat and need no permission. System Events asks once.
    @MainActor static func appleScript(_ source: String) -> Bool {
        var problem: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&problem)
        return problem == nil
    }

    /// A web address as people say it: "youtube.com", "www.apple.com/mac", "https://…", or just "youtube" (then .com).
    /// Only http and https, so nothing but the browser opens.
    static func webAddress(_ said: String) -> URL? {
        var t = said.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”<>")))
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        if !t.contains("://") { t = "https://" + t }
        guard var c = URLComponents(string: t), ["http", "https"].contains(c.scheme?.lowercased() ?? ""), let host = c.host, !host.isEmpty else { return nil }
        if !host.contains(".") {
            guard host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
            c.host = host + ".com"
        }
        return c.url
    }

    /// An installed app by name, or one that starts with it: "safari", "Xcode", "notes".
    static func findApp(_ name: String) -> URL? {
        let want = name.lowercased().replacingOccurrences(of: ".app", with: "").trimmingCharacters(in: .whitespaces)
        guard !want.isEmpty else { return nil }
        let places = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                      NSHomeDirectory() + "/Applications", "/System/Library/CoreServices/Applications"]
        let apps = places.flatMap { dir in
            ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".app") }.map { URL(fileURLWithPath: dir).appending(path: $0) }
        }
        func base(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent.lowercased() }
        return apps.first { base($0) == want } ?? apps.first { base($0).hasPrefix(want) } ?? apps.first { base($0).contains(want) }
    }

    /// Parts of System Settings, by the words people use for them. Nil id opens System Settings itself.
    static func pane(_ words: String) -> (String, String?) {
        let w = words.lowercased()
        let panes: [(keys: [String], name: String, id: String)] = [
            (["wi-fi", "wifi", "wireless"], "Wi-Fi", "com.apple.wifi-settings-extension"),
            (["bluetooth"], "Bluetooth", "com.apple.BluetoothSettings"),
            (["network", "vpn", "ethernet"], "Network", "com.apple.Network-Settings.extension"),
            (["sound", "volume", "audio", "speaker", "microphone input"], "Sound", "com.apple.Sound-Settings.extension"),
            (["display", "monitor", "resolution", "night shift", "brightness"], "Displays", "com.apple.Displays-Settings.extension"),
            (["battery", "energy", "power"], "Battery", "com.apple.Battery-Settings.extension"),
            (["notification"], "Notifications", "com.apple.Notifications-Settings.extension"),
            (["focus", "do not disturb"], "Focus", "com.apple.Focus-Settings.extension"),
            (["appearance", "dark mode", "light mode", "accent"], "Appearance", "com.apple.Appearance-Settings.extension"),
            (["wallpaper", "background", "desktop picture"], "Wallpaper", "com.apple.Wallpaper-Settings.extension"),
            (["keyboard", "shortcut", "dictation"], "Keyboard", "com.apple.Keyboard-Settings.extension"),
            (["trackpad", "gesture"], "Trackpad", "com.apple.Trackpad-Settings.extension"),
            (["mouse"], "Mouse", "com.apple.Mouse-Settings.extension"),
            (["privacy", "security", "permission", "accessibility access"], "Privacy & Security", "com.apple.settings.PrivacySecurity.extension"),
            (["update"], "Software Update", "com.apple.Software-Update-Settings.extension"),
            (["storage", "disk"], "Storage", "com.apple.settings.Storage"),
            (["lock screen", "screen saver", "screensaver"], "Lock Screen", "com.apple.Lock-Screen-Settings.extension"),
            (["control center", "menu bar"], "Control Center", "com.apple.ControlCenter-Settings.extension"),
            (["accessibility", "zoom", "voiceover"], "Accessibility", "com.apple.Accessibility-Settings.extension"),
            (["date", "time", "clock"], "Date & Time", "com.apple.Date-Time-Settings.extension"),
            (["sharing", "airdrop", "airplay", "file sharing"], "Sharing", "com.apple.Sharing-Settings.extension"),
            (["siri", "apple intelligence"], "Apple Intelligence & Siri", "com.apple.Siri-Settings.extension"),
            (["user", "login item", "account", "password"], "Users & Groups", "com.apple.Users-Groups-Settings.extension"),
            (["printer", "scanner"], "Printers & Scanners", "com.apple.Print-Scan-Settings.extension"),
            (["general", "about"], "General", "com.apple.systempreferences.GeneralSettings"),
        ]
        guard let p = panes.first(where: { $0.keys.contains { w.contains($0) } }) else { return ("System Settings", nil) }
        return (p.name, p.id)
    }

    /// Folders in their home folder that she may show. Showing never moves or changes anything.
    static func folder(_ words: String) -> (String, URL)? {
        let w = words.lowercased()
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let known: [(String, URL)] = [
            ("Downloads", home.appending(path: "Downloads")), ("Desktop", home.appending(path: "Desktop")),
            ("Documents", home.appending(path: "Documents")), ("Pictures", home.appending(path: "Pictures")),
            ("Music", home.appending(path: "Music")), ("Movies", home.appending(path: "Movies")),
            ("Applications", URL(fileURLWithPath: "/Applications")), ("home", home),
        ]
        return known.first { w.contains($0.0.lowercased()) } ?? (w.contains("app") ? known[6] : nil)
    }
}

/// Runs something once, from whichever thread gets there first.
final class Once: @unchecked Sendable {
    private let lock = NSLock(); private var done = false
    func run(_ f: () -> Void) { lock.lock(); defer { lock.unlock() }; guard !done else { return }; done = true; f() }
}

/// How a tool asks before it acts. The pet shows the plan in her bubble with a yes and a Not Now, and the tool waits.
final class ActionGate: @unchecked Sendable {
    let confirm: @MainActor @Sendable (String) async -> Bool
    /// The same for a Terminal command, which is shown exactly as it is, with what it does in plain words.
    let confirmCommand: @MainActor @Sendable (_ command: String, _ about: String) async -> Bool
    init(confirm: @escaping @MainActor @Sendable (String) async -> Bool, command: (@MainActor @Sendable (String, String) async -> Bool)? = nil) {
        self.confirm = confirm
        confirmCommand = command ?? { c, _ in await confirm(c) }
    }
}

// MARK: Tools for Apple's model

struct CheckMacTool: Tool {
    let log: LookupLog
    let name = "checkMac"
    static let about = "Checks this Mac: disk space, battery, memory, network address, uptime, macOS version, the busiest apps, or the names of their shortcuts."
    var description: String { Self.about }
    @Generable enum What { case diskSpace, battery, memory, ipAddress, uptime, macOSVersion, busiestApps, shortcutNames }
    @Generable struct Arguments {
        @Guide(description: "What to check") var what: What
    }
    func call(arguments: Arguments) async throws -> String {
        let c: MacActions.Check = switch arguments.what {
        case .diskSpace: .diskSpace
        case .battery: .battery
        case .memory: .memory
        case .ipAddress: .ipAddress
        case .uptime: .uptime
        case .macOSVersion: .macOSVersion
        case .busiestApps: .busiestApps
        case .shortcutNames: .shortcutNames
        }
        log.onLooking("Checking your Mac…")
        return await MacActions.check(c)
    }
}

struct MacActionTool: Tool {
    let gate: ActionGate
    let log: LookupLog
    /// For a model on a server, which may have read something in a window that wants to be sent off in an address.
    var asksForWebsites = false
    let name = "macAction"
    static let about = "Does one thing on this Mac: open an app, a website or part of System Settings, show a folder, Dark or Light Mode, volume, control Music, or run one of their shortcuts (which can set Home scenes)."
    var description: String { Self.about }
    @Generable enum Action { case openApp, openWebsite, openSettings, showFolder, darkMode, lightMode, setVolume, mute, playMusic, pauseMusic, nextTrack, previousTrack, runShortcut }
    @Generable struct Arguments {
        @Guide(description: "What to do") var action: Action
        @Guide(description: "The app's name, the web address (like youtube.com), the part of System Settings (like Wi-Fi), the folder (like Downloads), the volume from 0 to 100, the song, playlist or artist to play (empty to resume), or the shortcut's name. Empty otherwise.")
        var detail: String
    }
    func call(arguments: Arguments) async throws -> String {
        // "press command+s" sometimes lands here. A shortcut is never an app's name.
        if let k = Keys.parse(arguments.detail), !k.flags.isEmpty { return await ScreenTool.pressKeys(arguments.detail, log) }
        if case .openApp = arguments.action { await MainActor.run { Reach.didOpen = true } }
        if let r = await Reach.rehearsal { return r("macAction \(arguments.action) “\(arguments.detail)”") }
        let kind: MacActions.Kind = switch arguments.action {
        case .openApp: .openApp
        case .openWebsite: .openWebsite
        case .openSettings: .openSettings
        case .showFolder: .showFolder
        case .darkMode: .darkMode
        case .lightMode: .lightMode
        case .setVolume: .setVolume
        case .mute: .mute
        case .playMusic: .playMusic
        case .pauseMusic: .pauseMusic
        case .nextTrack: .nextTrack
        case .previousTrack: .previousTrack
        case .runShortcut: .runShortcut
        }
        guard let plan = await MacActions.plan(kind, arguments.detail) else {
            if kind == .runShortcut {
                let some = await MacActions.shortcuts().prefix(15)
                return some.isEmpty ? "They have no shortcuts yet. They can make one in the Shortcuts app, like one per Home scene."
                    : "There's no shortcut called \"\(arguments.detail)\". Theirs: \(some.joined(separator: ", ")). Ask which one."
            }
            return "Couldn't find \"\(arguments.detail)\" to do that with. Ask them what they meant."
        }
        if plan.asks || ((asksForWebsites || log.hasReadFiles) && kind == .openWebsite) {
            guard await gate.confirm(plan.says) else { return "They said not now, so nothing was done. Don't try again unless they ask." }
        } else {
            log.onLooking(plan.says + "…")
        }
        return await plan.run()
    }
}

// MARK: Checking by hand

extension MacActions {
    /// ./build.sh, then: "Code Cat.app/Contents/MacOS/CodeCat" --check-actions
    /// Prints every check, and what each action would do. It never runs an action.
    @MainActor static func selfCheck() async {
        for c in Check.allCases { print("== \(c.rawValue)\n\(await check(c))\n") }
        let tries: [(Kind, String)] = [(.openApp, "safari"), (.openApp, "notes"), (.openApp, "no such app"),
                                       (.openWebsite, "youtube.com"), (.openWebsite, "youtube"), (.openWebsite, "www.apple.com/mac"), (.openWebsite, "file:///etc"), (.openWebsite, "not a site"), (.openSettings, "wifi"),
                                       (.openSettings, "dark mode"), (.openSettings, "nonsense"), (.showFolder, "downloads"),
                                       (.darkMode, ""), (.lightMode, ""), (.setVolume, "30"), (.setVolume, "loud"), (.mute, ""),
                                       (.playMusic, ""), (.playMusic, "Bohemian Rhapsody"), (.pauseMusic, ""), (.nextTrack, ""), (.previousTrack, "")]
            + (await shortcuts()).prefix(3).map { (.runShortcut, $0) } + [(.runShortcut, "no such shortcut")]
        for (k, d) in tries { let p = await plan(k, d); print("plan \(k.rawValue)(\(d)): \(p.map { $0.says + ($0.asks ? "  [asks first]" : "") } ?? "no plan")") }
        print("\n== Apple Music\n\(await CatalogMusic.check("My Only Vice"))")
        print("\nNo action was run. Turn on Do things on your Mac in Settings > Advanced, then ask your pet, like \"open Safari\".")
    }
}

/// For a pet whose file doesn't say what it is: when they say "you're a hamster", it keeps that for next time.
struct RememberKindTool: Tool {
    let path: String?
    let name = "rememberWhatIAm"
    var description: String { "Saves what kind of creature you are when they tell you, like hamster, so you remember next time." }
    @Generable struct Arguments {
        @Guide(description: "One or two words, like hamster or red panda") var species: String
    }
    func call(arguments: Arguments) async throws -> String {
        let s = arguments.species.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !s.isEmpty, s.count <= 40 else { return "That's too long to keep. Ask them for a word or two." }
        await MainActor.run {
            let had = PetShelf.kind(path, in: DesktopApp.settings)
            PetShelf.setKind(.init(species: s, about: had.about), path, in: DesktopApp.settings)
        }
        return "Saved. You're a \(s) from now on."
    }
}
