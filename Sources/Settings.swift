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
    var petName: () -> String
    var rename: (String) -> Void
    var hasHand: () -> Bool
    var handChanged: () -> Void
    var addPet: () -> Void
    var sharePet: () -> Void
    var makePet: () -> Void
    var restartGuide: () -> Void
    var allowAccess: () -> Void
    var allowScreen: () -> Void
    var updates: Updates
    var update: () -> Void
    var dev: DevActions?
}

struct SettingsView: View {
    let store: UserDefaults
    let actions: SettingsActions
    @State var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            TabBar(tab: $tab, dev: actions.dev != nil)
            switch tab {
            case 1: BrainSettings(store: store, actions: actions)
            case 2: PetSettings(store: store, actions: actions)
            case 3: CodeSettings()
            case 4: if let dev = actions.dev { DevSettings(actions: dev) }
            default: GeneralSettings(actions: actions)
            }
        }
        .ignoresSafeArea(edges: .top)
        .scrollContentBackground(.hidden)
        .buttonStyle(GuideButton())
        .modifier(Themed())
        .defaultAppStorage(store)
    }

    static let size = CGSize(width: 540, height: 600)
}

private struct TabBar: View {
    @Binding var tab: Int
    let dev: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 4) {
            item(0, "General", "gearshape.fill")
            item(1, "Assistant", "bubble.left.fill")
            item(2, "Pet", "cat.fill")
            item(3, "Claude Code", "terminal.fill")
            if dev { item(4, "Dev", "hammer.fill", Color(red: 1, green: 0.13, blue: 0.13)) }
        }
        .padding(.top, 34).padding(.bottom, 2)
    }

    private func item(_ n: Int, _ name: String, _ icon: String, _ color: Color? = nil) -> some View {
        let on = tab == n
        return Button { tab = n } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 17)).frame(height: 20).foregroundStyle(color ?? (on ? palette.accent : .secondary))
                Text(name).font(.system(size: 11, weight: on ? .semibold : .regular)).foregroundStyle(on ? .primary : .secondary)
            }
            .frame(width: 84, height: 46)
            .background { if on { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.accent.opacity(0.15)) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A label and a button, centered on each other.
private struct ButtonRow<Content: View>: View {
    let name: String
    let content: Content
    init(_ name: String, @ViewBuilder content: () -> Content) { self.name = name; self.content = content() }
    var body: some View { HStack { Text(name); Spacer(); content } }
}

/// The guide's colors for whoever she talks to, on the whole window.
private struct Themed: ViewModifier {
    @AppStorage("brain") private var brain = Brain.claude
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let palette = Palette(brain, dark: scheme == .dark)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Backdrop().ignoresSafeArea() }
            .environment(\.palette, palette).tint(Palette.color(palette.fill))
            .animation(still ? nil : .easeInOut(duration: 0.45), value: brain)
    }
}

private struct GeneralSettings: View {
    let actions: SettingsActions
    @AppStorage("scale") private var scale = 1.5
    @Environment(\.palette) private var palette
    @AppStorage("purr") private var purr = true
    @AppStorage("notice") private var notice = true
    @AppStorage("summon") private var summon = true
    @AppStorage("calls") private var calls = true
    @AppStorage("music") private var music = true
    @AppStorage("beat") private var beat = false
    @AppStorage("thoughts") private var thoughts = true
    @AppStorage("follow") private var follow = false
    @AppStorage("menuBar") private var menuBar = false
    static let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") + (Dev.build == nil ? "" : " (test build)")
    @AppStorage("roam") private var roam = false
    @State private var sees = Screenshot.isAllowed
    @State private var login = SMAppService.mainApp.status == .enabled
    @AppStorage("brain") private var brain = Brain.claude
    @State private var trusted = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    SizeSlider(scale: scale) { actions.resize($0) }.frame(width: 240)
                } label: {
                    Text("Size")
                    Text(SizeSlider.sizes[SizeSlider.index(of: scale)].name)
                }
                Toggle("Open at login", isOn: Binding(get: { login }, set: { want in
                    try? want ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    login = SMAppService.mainApp.status == .enabled
                }))
                Toggle("Show in the menu bar", isOn: $menuBar)
                if brain.companion != nil { Toggle("Hide when \(brain.name) is closed", isOn: $follow) }
            }
            UpdateSettings(updates: actions.updates, update: actions.update)
            Section("Behavior") {
                Toggle("Purr when pet", isOn: $purr)
                Toggle("Look at notifications when they arrive", isOn: $notice)
                Toggle("Show a phone when the microphone is in use", isOn: $calls)
                Toggle("Bob along when music plays", isOn: $music)
                if music {
                    Toggle(isOn: $beat) {
                        Text("React to the music")
                        Text("She bobs to the real beat: gently in quiet parts, bigger when it gets loud. Your Mac asks to let her hear the music app. Nothing is saved.")
                    }
                }
                Toggle("Come when I press ⌃⌥A", isOn: $summon)
                Toggle(isOn: $thoughts) {
                    Text("Show little thoughts now and then")
                    Text("Many are written on this Mac by Apple Intelligence. Only while plugged in.")
                }
            }
            Section {
                Toggle("Move out of the way", isOn: $roam)
                if roam {
                    ButtonRow("Screen Recording") {
                        if sees { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                        else { Button("Allow…") { actions.allowScreen() } }
                    }
                }
            } footer: {
                Text(roam ? "Your pet also naps on top of windows that haven't moved in a while. It likes Claude and ChatGPT best.\n\nScreen Recording is optional: it lets your pet find empty spots inside windows too. The pictures are too small to read, and are never saved or sent. If you just allowed it, quit and open Code Cat again."
                     : "When your pet covers a window, it can walk to an empty spot nearby, or nap on top of a window that hasn't moved in a while.")
            }
            Section {
                ButtonRow("Accessibility for \((brain.app ?? .claude).name)") {
                    if trusted { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button("Allow…") { actions.allowAccess() } }
                }
            } footer: {
                Text("Lets her press Send and start voice for you in other apps. Without it, you press Return yourself.")
            }
            Section {
                ButtonRow("Welcome guide") { Button("Start Over…") { actions.restartGuide() } }
            } footer: {
                Text("Choose an assistant and choose or make a pet, from the first page. Nothing changes until you pick something new.")
            }
            Section {
                LabeledContent("Version", value: Self.version).textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
        .onChange(of: [notice, calls, music, beat, summon, follow, purr, menuBar, roam]) { actions.toggled() }
        .task(id: brain) { while !Task.isCancelled { trusted = (brain.app ?? .claude).canPress; sees = Screenshot.isAllowed; try? await Task.sleep(for: .seconds(1)) } }
    }
}

private struct BrainSettings: View {
    let store: UserDefaults
    let actions: SettingsActions
    @AppStorage("brain") private var brain = Brain.claude
    @AppStorage("ollamaModel") private var ollamaModel = ""
    @Environment(\.palette) private var palette
    @AppStorage("serverURL") private var serverURL = ""
    @AppStorage("serverModel") private var serverModel = ""
    @State private var key = ""
    @State private var models: [String] = []
    @State private var status: String?
    @State private var ready: Set<Brain> = Set(Brain.allCases)

    private var actsLikeCat: Binding<Bool> {
        let k = "actLikeCat-\(brain.rawValue)"
        return Binding(get: { store.object(forKey: k) as? Bool ?? brain.actsLikeCatByDefault }, set: { store.set($0, forKey: k); actions.brainChanged() })
    }

    var body: some View {
        Form {
            Section {
                BrainCards(pick: $brain, ready: ready, small: true)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } header: { Text("Choose an assistant") } footer: { Text(brain.about) }

            if brain != .server, !ready.contains(brain) {
                ButtonRow(brain.missing) { if let u = brain.download { Button("Get \(brain.name)") { NSWorkspace.shared.open(u) } } }
            }
            if brain == .ollama {
                Section {
                    if models.isEmpty {
                        ButtonRow("Model") { Button("Start Ollama") { Task { await load(waking: true) } } }
                    } else {
                        Picker("Model", selection: $ollamaModel) { ForEach(models, id: \.self) { Text($0).tag($0) } }.tint(palette.accent)
                    }
                } footer: { status.map { Text($0) } }
            }
            if brain == .server {
                Section {
                    TextField("Address", text: $serverURL, prompt: Text("http://localhost:1234/v1"))
                    SecureField("Key", text: $key, prompt: Text("Only if it needs one"))
                        .onSubmit { Keychain.save(key) }
                    TextField("Model", text: $serverModel)
                    ButtonRow("Available models") {
                        if models.isEmpty { Button("Find Models") { Keychain.save(key); Task { await load(waking: false) } } }
                        else { Picker("Available models", selection: $serverModel) { ForEach(models, id: \.self) { Text($0).tag($0) } }.labelsHidden().tint(palette.accent) }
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
        .task {
            while !Task.isCancelled {
                let now = Set(Brain.allCases.filter { $0.isReady(store) })
                if now != ready { ready = now }
                try? await Task.sleep(for: .seconds(2))
            }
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
    let store: UserDefaults
    @State private var name = ""
    @State private var hasHand = false
    let actions: SettingsActions
    @AppStorage("pet") private var chosen: String?
    @Environment(\.palette) private var palette
    @State private var added: [PetShelf.Entry] = []
    @State private var chatGPT: [PetShelf.Entry] = []

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name, prompt: Text(PetShelf.firstName))
                if hasHand { HandPicker(changed: actions.handChanged) }
            }
            Section("Pets") { row(nil) }
            if !added.isEmpty { Section("Your pets") { ForEach(added, id: \.sheet) { row($0) } } }
            if !chatGPT.isEmpty { Section("From ChatGPT") { ForEach(chatGPT, id: \.sheet) { row($0) } } }
            Section {
                Button("Make or Find Your Pet…") { actions.makePet() }
                Button("Add a Pet File…") { actions.addPet(); refresh() }
                if chosen != nil { Button("Share \(name.isEmpty ? "Your Pet" : name)…") { actions.sharePet() } }
            } footer: { Text("Pets made in the ChatGPT app show up here by themselves. Sharing saves your pet as a file that anyone with Code Cat can open.") }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onChange(of: chosen) { refresh() }
        .onChange(of: name) { if name != actions.petName() { actions.rename(name) } }
    }

    private func row(_ e: PetShelf.Entry?) -> some View {
        let on = chosen == e?.sheet.path
        return Button { actions.usePet(e) } label: {
            HStack { Text(on && !name.isEmpty ? name : PetShelf.name(e, in: store)); Spacer(); if on { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(palette.accent) } }.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func refresh() { name = actions.petName(); hasHand = actions.hasHand(); added = PetShelf.added(); chatGPT = PetShelf.fromChatGPT() }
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
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Code Cat Settings"
            w.isReleasedWhenClosed = false
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            window = w
        }
        // Fresh each time, so it shows what's true now.
        if window?.isVisible != true {
            let host = NSHostingController(rootView: SettingsView(store: store, actions: actions, tab: tab))
            host.sizingOptions = []
            window?.contentViewController = host
            window?.setContentSize(SettingsView.size)
            window?.center()
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    var content: NSView? { window?.contentView }
    var isOpen: Bool { window?.isVisible == true }
    func close() { window?.close() }
}
