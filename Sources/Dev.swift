import AppKit
import ServiceManagement
import SwiftUI

/// Tools for trying things out, on the Developer page of Settings. Only in builds made from nightly
/// (or another branch that isn't main), never in a release: build.sh leaves CodeCatBranch out of those.
enum Dev {
    /// Such as "nightly 1a2b3c4". build.sh writes it.
    static let build = Bundle.main.object(forInfoDictionaryKey: "CodeCatBranch") as? String
}

/// Puts her back the way a new install finds her. Deleting the app alone doesn't: macOS keeps its settings in ~/Library.
enum Reset {
    static var bundleID: String { Bundle.main.bundleIdentifier ?? "local.codecat" }
    static let signUpKeys = ["welcomed", "brain", "petNames", "petGenders", "scale", "pet", "roam", "askedForScreen", "guideWaiting", "picked", "phoneOffered", "stayPut", "pinnedApp", "browseOffered", "browseAsked"]

    /// Everything she keeps on this Mac: every setting, the server key, Open at login, her folder in Application Support
    /// and the system's caches for her. Pets made in ChatGPT belong to ChatGPT, so they stay. So do permissions; that's its own reset.
    static func wipe(keepPets: Bool) {
        UserDefaults.standard.removePersistentDomain(forName: bundleID)
        CFPreferencesAppSynchronize(bundleID as CFString)
        Keychain.save("")
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        let fm = FileManager.default
        let mine = URL.applicationSupportDirectory.appending(path: "Code Cat", directoryHint: .isDirectory)
        if keepPets {
            for f in (try? fm.contentsOfDirectory(at: mine, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent != "Pets" { try? fm.removeItem(at: f) }
        } else {
            try? fm.removeItem(at: mine)
        }
        let lib = URL.libraryDirectory
        for place in [URL.cachesDirectory.appending(path: bundleID), lib.appending(path: "HTTPStorages/\(bundleID)"),
                      lib.appending(path: "HTTPStorages/\(bundleID).binarycookies"), lib.appending(path: "Saved Application State/\(bundleID).savedState")] {
            try? fm.removeItem(at: place)
        }
    }

    /// Run by the new copy that relaunch opens, before anything reads a setting, in case the old one wrote something on its way out.
    static func onLaunch(_ args: [String]) {
        guard Dev.build != nil else { return }
        if args.contains("--fresh") { wipe(keepPets: false) }
        else if args.contains("--fresh-keep-pets") { wipe(keepPets: true) }
        else if args.contains("--fresh-sign-up") { signUpKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) } }
    }

    /// Quits, waits until she's really gone, then opens a new copy with these arguments.
    /// Opening the new one right away, as before, let the old one write her spot and size back.
    static func relaunch(_ args: [String] = []) {
        let p = Process()
        p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", """
            pid=$1; app=$2; shift 2
            while /bin/kill -0 "$pid" 2>/dev/null; do /bin/sleep 0.2; done
            if [ $# -gt 0 ]; then exec /usr/bin/open -n "$app" --args "$@"; else exec /usr/bin/open -n "$app"; fi
            """, "code-cat-relaunch", "\(getpid())", Bundle.main.bundleURL.path] + args
        do { try p.run() } catch { NSLog("Code Cat: couldn't reopen: \(error)") }
        exit(0)
    }
}

@MainActor
struct DevActions {
    var resetSignUp: () -> Void
    var resetAll: (_ keepPets: Bool) -> Void
    var resetPermissions: () -> Void
    var guide: (WelcomePage) -> Void
    var phone: (Calls.Kind?) -> Void
    var play: (Anim) -> Void
    var moment: (String) -> Void
    var hear: (String) -> Void
    var think: () -> Void
    var findSpot: () -> Void
    var nap: () -> Void
    var showOff: () -> Void
    var facts: () -> String
}

/// Every window the app has, for tracking down one that shows where it shouldn't, like a white bar after a display change.
@MainActor
enum WindowList {
    static func describe() -> String {
        let screens = NSScreen.screens.enumerated().map { i, s in
            "screen \(i) \(s.localizedName): \(NSStringFromRect(s.frame)), scale \(s.backingScaleFactor)"
        }
        let windows = NSApp.windows.map { w in
            let name = w.title.isEmpty ? String(describing: type(of: w)) : "\(type(of: w)) \"\(w.title)\""
            let on = w.screen.flatMap { s in NSScreen.screens.firstIndex(of: s) }.map { "screen \($0)" } ?? "no screen"
            let shown = w.isVisible ? "shown" : "hidden"
            let solid = w.isOpaque ? "OPAQUE" : "clear"
            return "\(name): \(NSStringFromRect(w.frame)), \(on), \(shown), level \(w.level.rawValue), \(solid), alpha \(w.alphaValue)"
        }
        return (screens + windows).joined(separator: "\n")
    }

    /// Writes the list to the log when the displays change, and calls out any window that would show as a solid block.
    static func logScreenChange() {
        record.notice("displays changed:\n\(describe(), privacy: .public)")
        for w in NSApp.windows where w.isVisible && w.isOpaque && !w.styleMask.contains(.titled) {
            record.error("solid borderless window on screen: \(String(describing: type(of: w)), privacy: .public) \(NSStringFromRect(w.frame), privacy: .public)")
        }
    }
}

struct DevSettings: View {
    let actions: DevActions
    private enum Ask: String, Identifiable { case signUp, all, permissions; var id: String { rawValue } }
    @State private var ask: Ask?
    @State private var phone = "real"
    @State private var copied = false
    @State private var copiedWindows = false
    private let pages: [(String, WelcomePage)] = [("First page", .name), ("Second page", .start), ("Bring a pet", .have), ("Make a pet", .make), ("Website", .website), ("Allow the screen", .see)]

    var body: some View {
        let g = Gender.current
        Form {
            Section {
                row("Reset Code Cat", "Like a brand new install: every setting, the sign-up, \(g.hers) spot, the server key and Open at login.") { Button("Reset…") { ask = .all } }
                row("Sign-up only", "Forgets the name, gender, AI, pet and size, then opens like the first time.") { Button("Reset…") { ask = .signUp } }
                row("Permissions", "Turns off everything in Advanced. Your Mac asks again when you turn one back on.") { Button("Reset…") { ask = .permissions } }
            } header: { Text("Start fresh") } footer: {
                Text("Dragging Code Cat to the Trash leaves \(g.hers) settings behind, so a new copy skips the welcome guide. Reset Code Cat clears them.")
            }
            Section("Welcome guide") {
                row("Open at") { ForEach(pages.prefix(3), id: \.0) { p in Button(p.0) { actions.guide(p.1) } } }
                row("") { ForEach(pages.dropFirst(3).prefix(3), id: \.0) { p in Button(p.0) { actions.guide(p.1) } } }
            }
            Section("Try \(g.her) out") {
                Picker("Phone", selection: $phone) {
                    Text("Real microphone use").tag("real"); Text("On a call").tag("call"); Text("Claude").tag("claude"); Text("ChatGPT").tag("chatGPT"); Text("Another app's microphone").tag("app"); Text("Unknown microphone").tag("other"); Text("Music").tag("music")
                }
                .onChange(of: phone) {
                    actions.phone(["call": .call, "claude": .ai(DesktopApp.claude.bundleID), "chatGPT": .ai(DesktopApp.chatGPT.bundleID), "other": .other,
                                   "app": .app("/System/Applications/VoiceMemos.app"), "music": .music("/System/Applications/Music.app")][phone])
                }
                row("Move") {
                    Menu("Play…") {
                        ForEach(Anim.allCases, id: \.self) { a in Button("\(a)".capitalized) { actions.play(a) } }
                        Divider()
                        ForEach(["Lick", "Yawn", "Sleep", "Wake"], id: \.self) { m in Button(m) { actions.moment(m) } }
                    }
                    .fixedSize()
                }
                row("Thought", "Needs the switch in General. Works during calls too.") { Button("Think Now") { actions.think() } }
                row("Empty space", "Checks right away, even with the switch off. \(g.She) says so if \(g.she) stays.") {
                    Button("Find a Spot") { actions.findSpot() }
                    Button("Nap on a Window") { actions.nap() }
                }
                row("Computer use", "\(g.She) looks up a word, writes it down in TextEdit and arranges the windows, all from plain requests, and checks each one. Press Escape to stop.") {
                    Button("Show Off") { actions.showOff() }
                }
                row("Claude Code") {
                    Button("Finished") { actions.hear("done") }
                    Button("Failed") { actions.hear("failed") }
                    Button("Needs you") { actions.hear("needs") }
                }
            }
            Section("This build") {
                row(Dev.build ?? "Unknown") {
                    Button(copied ? "Copied" : "Copy Details") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(actions.facts(), forType: .string)
                        copied = true
                    }
                }
                row("Windows", "Every window \(g.she) has, with where it is and whether it's see-through. Paste it in when a window shows up where it shouldn't.") {
                    Button(copiedWindows ? "Copied" : "Copy Window List") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(WindowList.describe(), forType: .string)
                        copiedWindows = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(ask == .all ? "Reset Code Cat?" : ask == .permissions ? "Reset \(g.hers) permissions?" : "Start sign-up over?",
                            isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { a in
            switch a {
            case .all:
                Button("Reset Everything", role: .destructive) { actions.resetAll(false) }
                Button("Reset but Keep My Pets") { actions.resetAll(true) }
            case .signUp:
                Button("Reset and Reopen", role: .destructive) { actions.resetSignUp() }
            case .permissions:
                Button("Reset Permissions", role: .destructive) { actions.resetPermissions() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { a in
            switch a {
            case .all: Text("\(g.She) quits and opens again like a new install, starting with the welcome guide. Reset Everything also deletes pets you added; pets made in ChatGPT stay. You can't undo this.")
            case .signUp: Text("\(g.She) closes and opens again. Pets you've added stay on this Mac. You can't undo this.")
            case .permissions: Text("\(g.She) closes and opens again. You'll be asked the next time \(g.she) needs one.")
            }
        }
    }

    private func row(_ name: String, _ more: String? = nil, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) { Text(name); if let more { Text(more).font(.caption).foregroundStyle(.secondary) } }
            Spacer()
            buttons()
        }
    }
}

extension Pet {
    var devActions: DevActions? {
        guard Dev.build != nil else { return nil }
        return DevActions(
            resetSignUp: { [weak self] in self?.forgetSignUp(); Reset.relaunch(["--fresh-sign-up"]) },
            resetAll: { keepPets in
                Reset.wipe(keepPets: keepPets)
                Reset.relaunch([keepPets ? "--fresh-keep-pets" : "--fresh"])
            },
            resetPermissions: {
                let p = Process()
                p.executableURL = URL(filePath: "/usr/bin/tccutil")
                p.arguments = ["reset", "All", Reset.bundleID]
                do {
                    try p.run(); p.waitUntilExit()
                    if p.terminationStatus != 0 { record.error("resetting permissions: tccutil ended with \(p.terminationStatus)") }
                } catch { record.error("resetting permissions: \(error.localizedDescription, privacy: .public)") }
                for f in Advanced.Feature.allCases {
                    UserDefaults.standard.set(false, forKey: f.rawValue) // back to needing none
                    UserDefaults.standard.removeObject(forKey: f.rawValue + "Asked")
                }
                UserDefaults.standard.set(true, forKey: "advancedSetUp")
                for k in ["askedForScreen", "guideWaiting", "browseOffered", "browseAsked"] { UserDefaults.standard.removeObject(forKey: k) } // so each offer and the Mac's questions come like the first time
                Reset.relaunch()
            },
            guide: { [weak self] page in self?.restartWelcome(); self?.welcome.model?.page = page },
            phone: { [weak self] in self?.pretendCall = $0; self?.nextCallCheck = 0 },
            play: { [weak self] in self?.play($0) },
            moment: { [weak self] m in
                guard let self else { return }
                switch m {
                case "Lick": self.act("licking", self.sprites.lick(times: 2))
                case "Yawn": self.act("yawning", self.sprites.yawn)
                case "Sleep": self.fallAsleep()
                default: self.wake()
                }
            },
            hear: { [weak self] in self?.hear(URL(string: "code-cat://\($0)?id=dev")!) },
            think: { [weak self] in self?.think(anyway: true) },
            findSpot: { [weak self] in self?.findSpotNow() },
            nap: { [weak self] in self?.napNow() },
            showOff: { [weak self] in if let self { Task { await ShowOff.perform(self) } } },
            facts: { [weak self] in
                guard let self else { return "" }
                let i = Bundle.main.infoDictionary ?? [:]
                return """
                Code Cat \(i["CFBundleShortVersionString"] ?? "?"), \(Dev.build ?? "?")
                macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
                Assistant: \(self.brain.rawValue), pet art rows: \(self.sprites.hasGaze ? "with gaze" : "basic"), size: \(self.scale)
                Accessibility: \(self.brain.app?.trusted ?? false) (Paste and send \(self.store.bool(forKey: "advPress") ? "on" : "off")), Screen Recording: \(Screenshot.isAllowed) (Peek \(self.store.bool(forKey: "advScreen") ? "on" : "off")), moves out of the way: \(self.store.bool(forKey: "roam")), perches: \(self.store.bool(forKey: "perch")), stays put: \(self.store.bool(forKey: "stayPut"))
                Using the microphone: \(Calls.listeners().joined(separator: ", "))
                Playing sound: \(Calls.sounds().filter(\.isPlaying).map(\.bundle).joined(separator: ", "))
                Beat: \(self.groove.beat.map { "\(Int((60 / $0.length).rounded())) a minute" } ?? "none"), energy: \(self.groove.energy.map { "\(Int($0 * 100))%" } ?? "not heard")
                """
            })
    }

    func forgetSignUp() { for k in Reset.signUpKeys { store.removeObject(forKey: k) } }
}
