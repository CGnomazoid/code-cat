import AppKit
import ServiceManagement
import SwiftUI

/// What the settings window needs from her.
@MainActor
struct SettingsActions {
    var brainChanged: () -> Void
    var resize: (Double) -> Void
    var toggled: () -> Void
    var usePet: (PetShelf.Entry?) -> Void
    var addPet: () -> Void
    var makePet: () -> Void
    var allowAccess: () -> Void
}

struct SettingsView: View {
    let store: UserDefaults
    let actions: SettingsActions
    @State var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "gearshape", value: 0) { GeneralSettings(actions: actions) }
            Tab("Talks To", systemImage: "bubble.left", value: 1) { BrainSettings(store: store, actions: actions) }
            Tab("Pet", systemImage: "cat", value: 2) { PetSettings(actions: actions) }
            Tab("Claude Code", systemImage: "terminal", value: 3) { CodeSettings() }
        }
        .defaultAppStorage(store)
        .frame(width: 500, height: 480)
    }
}

private struct GeneralSettings: View {
    let actions: SettingsActions
    @AppStorage("scale") private var scale = 1.0
    @AppStorage("purr") private var purr = true
    @AppStorage("notice") private var notice = true
    @AppStorage("summon") private var summon = true
    @AppStorage("calls") private var calls = true
    @AppStorage("follow") private var follow = false
    @AppStorage("menuBar") private var menuBar = true
    @State private var login = SMAppService.mainApp.status == .enabled
    @AppStorage("brain") private var brain = Brain.claude
    @State private var trusted = false

    var body: some View {
        Form {
            Section {
                Picker("Size", selection: Binding(get: { scale }, set: { actions.resize($0) })) {
                    Text("Small").tag(0.75); Text("Medium").tag(1.0); Text("Large").tag(1.5); Text("Extra Large").tag(2.0)
                }
                Toggle("Open at login", isOn: Binding(get: { login }, set: { want in
                    try? want ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    login = SMAppService.mainApp.status == .enabled
                }))
                Toggle("Show in the menu bar", isOn: $menuBar)
                Toggle("Hide when Claude is closed", isOn: $follow)
            }
            Section("Behavior") {
                Toggle("Purr when petted", isOn: $purr)
                Toggle("Look at notifications when they arrive", isOn: $notice)
                Toggle("Show a phone when I'm on a call", isOn: $calls)
                Toggle("Come when I press ⌃⌥A", isOn: $summon)
            }
            Section {
                LabeledContent("Accessibility for \((brain.app ?? .claude).name)") {
                    if trusted { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button("Allow…") { actions.allowAccess() } }
                }
            } footer: {
                Text("Lets her press Send and start voice for you in other apps. Without it, you press Return yourself.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: [notice, calls, summon, follow, purr, menuBar]) { actions.toggled() }
        .task(id: brain) { while !Task.isCancelled { trusted = (brain.app ?? .claude).canPress; try? await Task.sleep(for: .seconds(1)) } }
    }
}

private struct BrainSettings: View {
    let store: UserDefaults
    let actions: SettingsActions
    @AppStorage("brain") private var brain = Brain.claude
    @AppStorage("ollamaModel") private var ollamaModel = ""
    @AppStorage("serverURL") private var serverURL = ""
    @AppStorage("serverModel") private var serverModel = ""
    @State private var key = ""
    @State private var models: [String] = []
    @State private var status: String?

    private var actsLikeCat: Binding<Bool> {
        let k = "actLikeCat-\(brain.rawValue)"
        return Binding(get: { store.object(forKey: k) as? Bool ?? brain.actsLikeCatByDefault }, set: { store.set($0, forKey: k); actions.brainChanged() })
    }

    var body: some View {
        Form {
            Section {
                Picker("Who she talks to", selection: $brain) { ForEach(Brain.allCases) { Text($0.name).tag($0) } }
            } footer: { Text(brain.about) }

            if let app = brain.app, !app.isInstalled {
                Label("\(app.name) isn't installed on this Mac.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if brain == .ollama {
                Section {
                    if models.isEmpty {
                        LabeledContent("Model") { Button("Start Ollama") { Task { await load(waking: true) } } }
                    } else {
                        Picker("Model", selection: $ollamaModel) { ForEach(models, id: \.self) { Text($0).tag($0) } }
                    }
                } footer: { status.map { Text($0) } }
            }
            if brain == .server {
                Section {
                    TextField("Address", text: $serverURL, prompt: Text("http://localhost:1234/v1"))
                    SecureField("Key", text: $key, prompt: Text("Only if it needs one"))
                        .onSubmit { Keychain.save(key) }
                    TextField("Model", text: $serverModel)
                    LabeledContent("Available models") {
                        if models.isEmpty { Button("Find Models") { Keychain.save(key); Task { await load(waking: false) } } }
                        else { Picker("Available models", selection: $serverModel) { ForEach(models, id: \.self) { Text($0).tag($0) } }.labelsHidden() }
                    }
                } footer: { Text(status ?? "Your messages go to this server. The key is kept in your Keychain.") }
            }
            if brain.app == nil {
                Section {
                    Toggle("Answer like a cat", isOn: actsLikeCat).id(brain)
                } footer: { Text("Off lets the model use its own personality.") }
            }
        }
        .formStyle(.grouped)
        .task(id: brain) {
            models = []; status = nil
            if brain == .server { key = Keychain.read() ?? "" }
            if brain == .ollama, await Ollama.isAwake() { await load(waking: false) }
        }
        .onChange(of: brain) { actions.brainChanged() }
        .onChange(of: serverURL) { models = []; status = nil }
        .onDisappear { if brain == .server { Keychain.save(key) } }
    }

    private func load(waking: Bool) async {
        status = waking ? "Starting Ollama…" : nil
        do {
            if brain == .ollama {
                if waking { try await Ollama.wake() }
                models = try await Ollama.models()
                if !models.contains(ollamaModel) { ollamaModel = models.first ?? "" }
                status = models.isEmpty ? "No chat models yet. Get one in the Ollama app." : nil
            } else {
                models = try await Server.models(serverURL)
                if !models.contains(serverModel) { serverModel = models.first ?? "" }
                status = models.isEmpty ? "The server has no models." : nil
            }
        } catch { status = error.localizedDescription }
    }
}

private struct PetSettings: View {
    let actions: SettingsActions
    @AppStorage("pet") private var chosen: String?
    @State private var added: [PetShelf.Entry] = []
    @State private var chatGPT: [PetShelf.Entry] = []

    var body: some View {
        Form {
            Section { row("Astra", nil) }
            if !added.isEmpty { Section("Your pets") { ForEach(added, id: \.sheet) { row($0.name, $0) } } }
            if !chatGPT.isEmpty { Section("From ChatGPT") { ForEach(chatGPT, id: \.sheet) { row($0.name, $0) } } }
            Section {
                Button("Make or Find Your Pet…") { actions.makePet() }
                Button("Add a Pet File…") { actions.addPet(); refresh() }
            } footer: { Text("Pets made in the ChatGPT app show up here by themselves.") }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onChange(of: chosen) { refresh() }
    }

    private func row(_ name: String, _ e: PetShelf.Entry?) -> some View {
        let on = chosen == e?.sheet.path
        return Button { actions.usePet(e) } label: {
            HStack { Text(name); Spacer(); if on { Image(systemName: "checkmark").foregroundStyle(.tint) } }.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func refresh() { added = PetShelf.added(); chatGPT = PetShelf.fromChatGPT() }
}

private struct CodeSettings: View {
    private let commands = "claude plugin marketplace add CGnomazoid/code-cat\nclaude plugin install code-cat@code-cat"
    @State private var copied = false

    var body: some View {
        Form {
            Section("Reacts to Claude Code") {
                Text("She jumps when a session finishes, droops her ears when one fails, and turns her handle coral when one needs an answer. Click her to go to it.")
                Text(commands).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Button(copied ? "Copied" : "Copy Commands") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(commands, forType: .string)
                    copied = true
                }
            }
            Section { Text("Paste those into Terminal to add the plugin. New sessions use it from then on. She's told which session it was, never what was said.").foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
    }
}

@MainActor
final class SettingsWindow {
    private var window: NSWindow?

    func show(store: UserDefaults, actions: SettingsActions, tab: Int = 0) {
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Code Cat Settings"
            w.isReleasedWhenClosed = false
            window = w
        }
        // Fresh each time, so it shows what's true now.
        if window?.isVisible != true {
            let host = NSHostingController(rootView: SettingsView(store: store, actions: actions, tab: tab))
            window?.contentViewController = host
            window?.setContentSize(CGSize(width: 500, height: 480))
            window?.center()
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    var content: NSView? { window?.contentView }
    func close() { window?.close() }
}
