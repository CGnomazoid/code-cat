import AppKit
import SwiftUI

/// Tools for trying things out. Only in builds made from a branch other than main, never in a release.
enum Dev {
    /// Such as "nightly 1a2b3c4". build.sh writes it.
    static let build = Bundle.main.object(forInfoDictionaryKey: "CodeCatBranch") as? String
}

@MainActor
struct DevActions {
    var resetSignUp: () -> Void
    var resetAll: () -> Void
    var resetPermissions: () -> Void
    var guide: (WelcomePage) -> Void
    var phone: (Calls.Kind?) -> Void
    var play: (Anim) -> Void
    var moment: (String) -> Void
    var hear: (String) -> Void
    var think: () -> Void
    var findSpot: () -> Void
    var nap: () -> Void
    var facts: () -> String
}

struct DevSettings: View {
    let actions: DevActions
    private enum Ask: String, Identifiable { case signUp, all, permissions; var id: String { rawValue } }
    @State private var ask: Ask?
    @State private var phone = "real"
    @State private var copied = false
    private let pages: [(String, WelcomePage)] = [("Name", .name), ("Assistant", .talk), ("Look and size", .start), ("Bring a pet", .have), ("Make a pet", .make), ("Website", .website), ("Stay out of the way", .space), ("See the screen", .see)]

    var body: some View {
        Form {
            Section("Start fresh") {
                row("Sign-up only", "Forgets the name, AI, pet and size, then opens like the first time.") { Button("Reset…") { ask = .signUp } }
                row("Everything", "Also forgets every setting, her spot and the server key.") { Button("Full Reset…") { ask = .all } }
                row("Permissions", "Your Mac asks again for Accessibility, Microphone and Screen Recording.") { Button("Reset…") { ask = .permissions } }
            }
            Section("Welcome guide") {
                row("Open at") { ForEach(pages.prefix(3), id: \.0) { p in Button(p.0) { actions.guide(p.1) } } }
                row("") { ForEach(pages.dropFirst(3).prefix(3), id: \.0) { p in Button(p.0) { actions.guide(p.1) } } }
                row("") { ForEach(pages.dropFirst(6), id: \.0) { p in Button(p.0) { actions.guide(p.1) } } }
            }
            Section("Try her out") {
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
                row("Thought", "Needs the switch in General. Works on battery and during calls.") { Button("Think Now") { actions.think() } }
                row("Empty space", "Checks right away, even with the switch off. She says so if she stays.") {
                    Button("Find a Spot") { actions.findSpot() }
                    Button("Nap on a Window") { actions.nap() }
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
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(ask == .all ? "Forget everything?" : ask == .permissions ? "Reset her permissions?" : "Start sign-up over?",
                            isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { a in
            Button(a == .permissions ? "Reset Permissions" : "Reset and Reopen", role: .destructive) {
                switch a { case .signUp: actions.resetSignUp(); case .all: actions.resetAll(); case .permissions: actions.resetPermissions() }
            }
        } message: { a in
            Text(a == .permissions ? "She closes and opens again. You'll be asked the next time she needs one." : "She closes and opens again. Pets you've added stay on this Mac. You can't undo this.")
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
            resetSignUp: { [weak self] in self?.forgetSignUp(); self?.reopen() },
            resetAll: { [weak self] in
                Keychain.save("")
                self?.store.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "local.codecat")
                self?.reopen()
            },
            resetPermissions: { [weak self] in
                let p = Process()
                p.executableURL = URL(filePath: "/usr/bin/tccutil")
                p.arguments = ["reset", "All", Bundle.main.bundleIdentifier ?? "local.codecat"]
                do { try p.run(); p.waitUntilExit() } catch {}
                self?.reopen()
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
            facts: { [weak self] in
                guard let self else { return "" }
                let i = Bundle.main.infoDictionary ?? [:]
                return """
                Code Cat \(i["CFBundleShortVersionString"] ?? "?"), \(Dev.build ?? "?")
                macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
                Assistant: \(self.brain.rawValue), pet art rows: \(self.sprites.hasGaze ? "with gaze" : "basic"), size: \(self.scale)
                Accessibility: \(self.brain.app?.canPress ?? false), Screen Recording: \(Screenshot.isAllowed), moves out of the way: \(self.store.bool(forKey: "roam"))
                Using the microphone: \(Calls.listeners().joined(separator: ", "))
                Playing sound: \(Calls.sounds().filter(\.isPlaying).map(\.bundle).joined(separator: ", "))
                Beat: \(self.groove.beat.map { "\(Int((60 / $0.length).rounded())) a minute" } ?? "none"), energy: \(self.groove.energy.map { "\(Int($0 * 100))%" } ?? "not heard")
                """
            })
    }

    func forgetSignUp() { for k in ["welcomed", "brain", "petNames", "scale", "pet", "roam", "askedForScreen", "guideWaiting", "picked"] { store.removeObject(forKey: k) } }

    /// Closes and opens again, so it starts the way a new launch does.
    private func reopen() {
        let c = NSWorkspace.OpenConfiguration()
        c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, _ in exit(0) }
    }
}
