import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

/// What the settings window needs from her.
@MainActor
struct SettingsActions {
    var brainChanged: () -> Void
    var resize: (Double) -> Void
    var toggled: () -> Void
    var usePet: (PetShelf.Entry?) -> Void
    let voices: CharacterVoices
    var petName: () -> String
    var rename: (String) -> Void
    var gender: () -> Gender
    var setGender: (Gender) -> Void
    /// Shows a behavior once, right now, even with its switch off.
    var demo: (BehaviorDemo) -> Void
    /// Which page is showing, so she can come down for Support the Developer.
    var pageShown: (SettingsView.Page) -> Void
    var handChanged: () -> Void
    var addPet: () -> Void
    var sharePet: () -> Void
    var makePet: () -> Void
    var restartGuide: () -> Void
    var allowAccess: () -> Void
    var allowScreen: () -> Void
    var allowHands: () -> Void = {}
    var teach: () -> Void = {}
    /// Turns on an Advanced feature, which is when the Mac asks for its permission.
    var turnOn: (Advanced.Feature) -> Void
    var updates: Updates
    var update: () -> Void
    var dev: DevActions?
}

struct SettingsView: View {
    let store: UserDefaults
    let actions: SettingsActions
    @State var tab = 0

    /// The sidebar's pages, in sidebar order. The numbers are the tabs that showSettings(tab:) opens, so they never change:
    /// Updates came later and got the next free one.
    enum Page: Int, CaseIterable, Hashable {
        case general = 0, assistant = 1, pet = 2, agents = 3, updates = 6, voice = 9, advanced = 4, feedback = 7, support = 8, developer = 5

        var name: String {
            switch self {
            case .general: "General"
            case .assistant: "Assistant"
            case .pet: "Pet"
            case .agents: "Coding Agents"
            case .updates: "Updates"
            case .voice: "Voice Mode"
            case .advanced: "Advanced"
            case .feedback: "Feedback"
            case .support: "Support the Developer"
            case .developer: "Developer"
            }
        }

        var icon: String {
            switch self {
            case .general: "gearshape"
            case .assistant: "bubble.left"
            case .pet: "cat"
            case .agents: "terminal"
            case .updates: "arrow.triangle.2.circlepath"
            case .voice: "waveform"
            case .advanced: "switch.2"
            case .feedback: "exclamationmark.bubble"
            case .support: "heart"
            case .developer: "hammer"
            }
        }

        /// The brand's colors, from blue round to orange, deep enough for a white icon.
        var colors: (UInt32, UInt32) {
            switch self {
            case .general: (0x347CFF, 0x1F5FE0)
            case .assistant: (0x6F7DFA, 0x5560DC)
            case .pet: (0xF0701E, 0xDB5512)
            case .agents: (0x4A3A30, 0x20160F)
            case .updates: (0x9A66EC, 0x7A48D2)
            case .voice: (0x30B9BB, 0x168D9C)
            case .advanced: (0xB65FD0, 0x9545B2)
            case .feedback: (0xD9882B, 0xBF6C12)
            case .support: (0xEE4C1E, 0xCF3A10)
            case .developer: (0x7A6A5E, 0x5C4E44)
            }
        }
    }

    /// Developer is only there in nightly builds. Advanced is in every build.
    private var pages: [Page] { Page.allCases.filter { $0 != .developer || actions.dev != nil } }
    private var page: Page { Page(rawValue: tab).flatMap { pages.contains($0) ? $0 : nil } ?? .general }

    /// The Mac's own sidebar and grouped forms, so it looks and behaves like any other Mac app's settings.
    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: Binding<Page?>(get: { page }, set: { if let p = $0 { tab = p.rawValue } })) {
                ForEach(pages, id: \.self) { p in
                    Label { Text(p.name) } icon: { SidebarTile(icon: p.icon, colors: p.colors) }.tag(p)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(SettingsView.sidebar)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch page {
                case .assistant: BrainSettings(store: store, actions: actions)
                case .pet: PetSettings(store: store, actions: actions)
                case .agents: CodeSettings()
                case .updates: Form { UpdateSettings(updates: actions.updates, update: actions.update) }.formStyle(.grouped)
                case .voice: VoiceSettings(actions: actions)
                case .advanced: AdvancedSettings(actions: actions)
                case .feedback: FeedbackSettings(store: store)
                case .support: SupportSettings(actions: actions)
                case .developer: if let dev = actions.dev { DevSettings(actions: dev) }
                case .general: GeneralSettings(actions: actions)
                }
            }
            .navigationTitle(page.name)
            .onChange(of: page, initial: true) { actions.pageShown(page) }
        }
        .modifier(Themed())
        .defaultAppStorage(store)
    }

    static let size = CGSize(width: 740, height: 600)
    /// Fixed, wide enough for Support the Developer with its icon. A range let the first layout come out too narrow.
    static let sidebar: CGFloat = 250
    static let shortest: CGFloat = 440
}

/// A label and a button, centered on each other.
private struct ButtonRow<Content: View>: View {
    let name: String
    let content: Content
    init(_ name: String, @ViewBuilder content: () -> Content) { self.name = name; self.content = content() }
    var body: some View { HStack { Text(name); Spacer(); content } }
}

/// The assistant's color on switches. Not on buttons: tinted button text came out dim orange on dark gray.
/// The window itself stays the Mac's own.
private struct Themed: ViewModifier {
    @AppStorage("brain") private var brain = Brain.claude
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let palette = Palette(brain, dark: scheme == .dark)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.palette, palette)
            .toggleStyle(SwitchToggleStyle(tint: Palette.color(palette.fill)))
            .animation(still ? nil : .easeInOut(duration: 0.45), value: brain)
    }
}

private struct GeneralSettings: View {
    let actions: SettingsActions
    @AppStorage("scale") private var scale = 1.5
    @Environment(\.palette) private var palette
    @AppStorage("purr") private var purr = true
    @AppStorage("notice") private var notice = true
    @AppStorage("calls") private var calls = true
    @AppStorage("music") private var music = true
    @AppStorage("thoughts") private var thoughts = true
    @AppStorage("follow") private var follow = false
    @AppStorage("menuBar") private var menuBar = false
    @AppStorage("roam") private var roam = false
    @AppStorage("perch") private var perch = true
    @AppStorage("hideFullScreen") private var hideFullScreen = true
    @AppStorage(FullScreen.key) private var skipList = FullScreen.defaultSkip
    @State private var login = SMAppService.mainApp.status == .enabled
    @AppStorage("brain") private var brain = Brain.claude

    var body: some View {
        let g = actions.gender(), name = actions.petName()
        Form {
            Section { BrandBanner(version: actions.updates.mine.description) }
            Section {
                LabeledContent {
                    SizeSlider(scale: scale) { actions.resize($0) }.frame(width: 220)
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
            Section {
                behavior("Purr when pet", $purr, .purr)
                behavior("Look at notifications when they arrive", $notice, .notice)
                behavior("Show a phone when the microphone is in use", $calls, .call)
                behavior("Bob along when music plays", $music, .music)
                behavior("Show little thoughts now and then", $thoughts, .thought, more: "\(g.She) picks one that suits what you're doing.")
            } header: { Text("Behavior") } footer: {
                Text("Demo shows each one right now, even when it's off. The music demo shuffles your library in Spotify or Music, and your Mac asks once if Code Cat may do that.")
            }
            Section {
                Toggle("Move out of the way", isOn: $roam)
                Toggle("Hang out on your apps", isOn: $perch)
            } footer: {
                Text(movingFooter(name, g))
            }
            Section {
                Toggle("Hide when an app goes full screen", isOn: $hideFullScreen)
                if hideFullScreen {
                    let skips = FullScreen.skipped(skipList)
                    ForEach(skips.filter(FullScreen.isInstalled), id: \.self) { id in
                        HStack(spacing: 8) {
                            Image(nsImage: FullScreen.icon(id)).resizable().frame(width: 20, height: 20)
                            Text("Except \(FullScreen.name(id))")
                            Spacer()
                            Button("Remove") { skipList = skips.filter { $0 != id }.joined(separator: ",") }.controlSize(.small)
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Add App…") {
                            if let id = FullScreen.pickApp(), !skips.contains(id) { skipList = (skips + [id]).joined(separator: ",") }
                        }
                    }
                }
            } footer: {
                Text(hideFullScreen ? "That includes a video you make full screen in your browser. \(g.She) stays out over the apps listed here."
                     : "When it's off, \(g.she) stays on screen over full-screen apps and videos.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: [notice, calls, music, follow, purr, menuBar, roam, perch, hideFullScreen]) { actions.toggled() }
    }

    /// A switch with a Demo button beside it.
    private func behavior(_ title: String, _ on: Binding<Bool>, _ show: BehaviorDemo, more: String? = nil) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let more { Text(more).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer()
            Button("Demo") { actions.demo(show) }.controlSize(.small)
                .accessibilityLabel("Demo: \(title)")
            Toggle(title, isOn: on).labelsHidden() // the page's own switch, in the assistant's color
        }
    }

    private func movingFooter(_ name: String, _ g: Gender) -> String {
        let moving = roam ? "When \(name) covers a window, \(g.she) walks to an empty spot nearby. To find empty spots inside windows too, turn on Peek at the screen in Advanced."
            : "When \(name) covers a window, \(g.she) can walk to an empty spot nearby."
        return perch ? moving + " \(g.She) sits on top of any app you stay in for a minute or two. To pick an app for \(g.her), or keep \(g.her) in one place, right-click \(g.her) and open Where Should I Sit?" : moving
    }
}

/// Its own page, so it never mixes with the features. She comes down from her perch to ask (see Begging.swift).
private struct SupportSettings: View {
    let actions: SettingsActions

    var body: some View {
        let name = actions.petName()
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Code Cat is free, and I make it on my own.").font(.headline)
                    Text("Tips help pay for the yearly Apple Developer account that keeps Code Cat signed and checked by Apple, so updates go in without new permission prompts, and could bring it to the App Store. Someday I might make an iPhone app too, so you can take \(name) with you, with more than a widget can do.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button { NSWorkspace.shared.open(Support.page) } label: { Label("Buy \(name) Treats…", systemImage: "heart.fill") }
                        .mainButton().controlSize(.large).padding(.top, 4)
                }
                .padding(.vertical, 6)
            } footer: { Text("Opens Buy Me a Coffee in your browser.") }
        }
        .formStyle(.grouped)
    }
}

/// Everything that needs a permission from the Mac, then the welcome guide. All off at first, so Code Cat never asks unless they want it to.
/// Turning one on asks for that one permission. If it's taken away later, it turns itself off again.
private struct AdvancedSettings: View {
    let actions: SettingsActions
    @AppStorage("advPress") private var press = false
    @AppStorage("advScreen") private var screen = false
    @AppStorage("beat") private var beat = false
    @AppStorage("advBrowse") private var browse = false
    @AppStorage("advActions") private var macActions = false
    @AppStorage("advRead") private var read = false
    @AppStorage("advHands") private var hands = false
    @AppStorage("advTerminal") private var terminal = false
    @AppStorage(Advanced.skipKey) private var skipAsking = false
    @State private var askToSkip = false
    @AppStorage("offerExplain") private var offerExplain = true
    @AppStorage("autoSend") private var autoSend = true
    @AppStorage("music") private var music = true
    @AppStorage("brain") private var brain = Brain.claude
    @State private var allowed: Set<Advanced.Feature> = []
    @State private var askToRestart = false

    private var app: DesktopApp { brain.app ?? .claude }

    var body: some View {
        let g = Gender.current
        Form {
            Section {
                Text("Code Cat works without any of these. Each one needs a permission, and your Mac only asks when you turn it on.")
                    .foregroundStyle(.secondary)
            }
            feature(.press, $press) {
                if press, allowed.contains(.press) { Toggle("Send right away", isOn: $autoSend) }
            } footer: {
                Text(press && allowed.contains(.press) ? (autoSend ? "Turn off Send right away to look your message over in \(app.name) before it goes." : "\(g.She) pastes your message into \(app.name), then leaves it for you to send.")
                     : "Without it, your message is copied and a new chat opens in \(app.name). Press ⌘V, then Return.")
            }
            feature(.screen, $screen) {} footer: {
                Text("Without it, the screenshot button lets you click a window or a screen to send. If you just allowed it, quit and open Code Cat again.")
            }
            feature(.music, $beat) {} footer: {
                if !music { Text("Works while Bob along when music plays is on, in General.") }
            }
            feature(.browse, $browse) {
                ButtonRow("Demo") {
                    HStack {
                        Button("Web Page") { actions.demo(.browse) }
                        Button("Video") { actions.demo(.video) }
                    }
                }
            } footer: {
                Text("Works in Safari, Chrome, Arc, Edge and Brave. Firefox only shares the page you're on with Accessibility, so it's left out. Your Mac asks once for each browser. \(g.She) only gets the page's address, and \(g.hers) phone opens that site's home page, signed out. Private and incognito windows are skipped in Chrome, Edge and Brave. In the Apple TV app and other streaming apps, \(g.she) watches along even with this off, since that needs no permission.")
            }
            feature(.actions, $macActions) {} footer: {
                Text("Right-click \(g.her) and choose Talk to, then ask, like \"open youtube.com\", \"play my Focus playlist\" or \"run Movie Night\". \(g.She) picks from a short list and says what \(g.she) did. Before running a shortcut, \(g.she) shows its name and waits for Do It, since a shortcut can do anything. Shortcuts must already be in your Shortcuts app. Nothing is deleted, sent or bought, unless one of your shortcuts does that. Checks like disk space and battery work even with this off.")
            }
            feature(.terminal, $terminal) {} footer: {
                Text("Ask, like \"how big is my Documents folder?\" or \"find PDFs in Downloads\". Commands run in a sandbox that can't write, go online or start other programs. \(g.She) can't open hidden files, your Library folder or your photo library, where passwords and other apps' data are. \(g.She) uses Apple's model for this, so nothing leaves your Mac, and it can get a command wrong, so look at it before you choose Run It.")
            }
            feature(.read, $read) {
                if read { Toggle("Offer to explain a window when I drop \(g.her) on it", isOn: $offerExplain) }
            } footer: {
                Text("Ask \(g.her) \"where's Export?\" or \"what does this window say?\". Right-click \(g.her) and choose What's This? for the window you're in. Without this, and with Peek at the screen on, \(g.she) finds words by reading a screenshot instead. Password boxes are never read.")
            }
            feature(.hands, $hands) {
                if hands, allowed.contains(.hands) {
                    ButtonRow("Lessons") { Button("Teach a Task…") { actions.teach() } }
                }
            } footer: {
                Text("Ask, like \"click Export\", \"choose File > Duplicate\", \"type hello in the search box\", \"press command+s\" or \"put Safari on the left half\". \(g.She) runs over, lights up what \(g.she)'ll press, and asks first before anything that sends, deletes, buys or quits. Press Escape or click \(g.her) to stop. \(g.She) stays out of password and permission windows. Without this, \(g.she) points instead of clicking. What you type while teaching \(g.her) is kept in the lesson, on this Mac only; password boxes are skipped.")
            }
            Section {
                // Turning it on only opens the question; it stays off unless they say yes.
                Toggle(isOn: Binding(get: { skipAsking }, set: { if $0 { askToSkip = true } else { skipAsking = false } })) {
                    Label("Dangerously Skip Permissions", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text("\(g.She) stops asking and goes ahead with everything you've turned on above.")
                }
                .alert("Are you sure?", isPresented: $askToSkip) {
                    Button("Skip Permissions", role: .destructive) { skipAsking = true }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("\(g.She) won't ask before \(g.she) runs a Terminal command or a shortcut, or clicks something that sends, deletes, buys or quits. \(g.She) can misunderstand you, and some of that can't be undone. You can turn this off at any time.")
                }
            } footer: {
                Text("Terminal commands still can't change anything, and \(g.she) still stays out of password windows. Press Escape or click \(g.her) to stop \(g.her) while \(g.she)'s clicking or typing. Your Mac's own permission questions still appear.")
            }
            Section {
                ButtonRow("Welcome guide") {
                    Button("Start Over…") { askToRestart = true }
                        .alert("Start the welcome guide over?", isPresented: $askToRestart) {
                            Button("Start Over") { actions.restartGuide() }.keyboardShortcut(.defaultAction)
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("It opens on the first page. Nothing changes until you pick something new.")
                        }
                }
            } footer: {
                Text("Choose an assistant and choose or make a pet, from the first page. Nothing changes until you pick something new.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: [press, screen, beat, browse, macActions, read, hands, terminal, autoSend]) { actions.toggled() }
        .task(id: brain) {
            while !Task.isCancelled {
                let now = Set(Advanced.Feature.allCases.filter { $0 == .press ? app.trusted : Advanced.allowed($0) })
                if now != allowed { allowed = now }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func feature<Extra: View, Foot: View>(_ f: Advanced.Feature, _ on: Binding<Bool>, @ViewBuilder extra: () -> Extra, @ViewBuilder footer: () -> Foot) -> some View {
        Section {
            Toggle(isOn: Binding(get: { on.wrappedValue }, set: { if $0 { actions.turnOn(f) } else { on.wrappedValue = false } })) {
                Text(f.title)
                Text("\(f.about) Needs \(f.permission).")
            }
            if on.wrappedValue, ![.music, .browse, .actions, .terminal].contains(f) {
                ButtonRow(f == .press ? "Accessibility for \(app.name)" : f.permission) {
                    if [.read, .hands].contains(f), AX.asksPerApp, !AX.everywhere {
                        Text(AXIsProcessTrusted() ? "Only some apps" : "Not allowed yet").foregroundStyle(.secondary)
                        Button("Allow…") { allow(f) }
                    }
                    else if allowed.contains(f) { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button("Allow…") { allow(f) } }
                }
            }
            extra()
        } footer: { footer() }
    }

    private func allow(_ f: Advanced.Feature) {
        switch f {
        case .press: actions.allowAccess()
        case .screen: actions.allowScreen()
        case .read, .hands: actions.allowHands()
        case .dictation, .music, .browse, .actions, .terminal: break
        }
    }
}

private struct VoiceSettings: View {
    let actions: SettingsActions
    @AppStorage("advDictation") private var dictation = false
    @State private var allowed = Advanced.allowed(.dictation)

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { dictation }, set: {
                    if $0 { actions.turnOn(.dictation) } else { dictation = false }
                })) {
                    Text(Advanced.Feature.dictation.title)
                    Text(Advanced.Feature.dictation.about)
                }
                if dictation {
                    ButtonRow("Microphone") {
                        if allowed {
                            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Button("Allow…") {
                                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                                    actions.turnOn(.dictation)
                                } else {
                                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                                }
                            }
                        }
                    }
                    SpeechOptions()
                }
            } footer: {
                Text("Voice Mode downloads Kokoro for your pet’s voice on first use. Your Mac reads replies while it’s loading.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: dictation) { actions.toggled() }
        .task {
            while !Task.isCancelled {
                allowed = Advanced.allowed(.dictation)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

private struct SpeechOptions: View {
    @AppStorage(DictationEngine.key) private var selection = DictationEngine.apple
    @AppStorage("tinyVocabulary") private var vocabulary = ""
    private let setup = DictationSetup.shared

    var body: some View {
        let _ = setup.version
        let tinySizeMB = Int((Double(DictationEngine.tinyDownloadBytes) / 1_000_000).rounded())
        Picker("Speech recognition", selection: $selection) {
            Text(DictationEngine.apple.title).tag(DictationEngine.apple)
            let suffix = DictationEngine.tiny.installed ? "" : " (\(tinySizeMB) MB)"
            Text(DictationEngine.tiny.title + suffix).tag(DictationEngine.tiny)
        }
        .onAppear {
            if selection == .tiny && !DictationEngine.tiny.installed { setup.start(.tiny) }
        }
        .onChange(of: selection) {
            if selection == .tiny {
                setup.start(.tiny)
            } else {
                setup.cancel()
                Task { await LocalSpeech.shared.release() }
            }
        }
        if selection == .tiny {
            if setup.loading {
                HStack {
                    ProgressView(setup.status)
                    Spacer()
                    Button("Cancel") {
                        setup.cancel()
                        selection = .apple
                    }
                }
            } else if let problem = setup.error {
                Text(problem).foregroundStyle(.secondary)
                Button("Retry Download") { setup.start(.tiny) }
            } else if DictationEngine.tiny.installed {
                ButtonRow("Model") {
                    Button("Remove TinyASR Model…") { setup.removeTinyModel() }
                }
            }
            TextField("Vocabulary", text: $vocabulary, prompt: Text("Code Cat, SwiftUI, GitHub"))
            Text("Live English dictation on this Mac. Downloads once when selected. Tap again to finish.")
                .font(.caption).foregroundStyle(.secondary)
            Link("TinyASR details and license", destination: URL(string: "https://github.com/dkaraush/tinyasr")!)
                .font(.caption)
        }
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
    @AppStorage(ServerHands.key) private var serverHands = false
    @State private var key = ""
    @State private var models: [String] = []
    @State private var status: String?
    @State private var ready: Set<Brain> = Set(Brain.allCases)

    private var actsLikeCat: Binding<Bool> {
        let k = "actLikeCat-\(brain.rawValue)"
        return Binding(get: { store.object(forKey: k) as? Bool ?? brain.actsLikeCatByDefault }, set: { store.set($0, forKey: k); actions.brainChanged() })
    }

    private var lookUp: Binding<Bool> {
        Binding(get: { Lookups.isOn(store) }, set: { store.set($0, forKey: Lookups.key); actions.brainChanged() })
    }

    var body: some View {
        Form {
            Section {
                BrainCards(pick: $brain, ready: ready, small: true)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } header: { Text("Choose an assistant") } footer: { Text(brain.about) }

            if brain != .server, !ready.contains(brain) || brain.usesWebsite {
                ButtonRow(brain.missing) { if let u = brain.download { Button("Get \(brain.name)") { NSWorkspace.shared.open(u) } } }
            }
            if brain == .ollama {
                Section { LocalModelMenu(list: true) } footer: { Text("Your pet answers with this model, right on your Mac.") }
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
                Section {
                    Toggle("Let it use your Mac", isOn: $serverHands)
                } footer: {
                    Text("This model can then do what's switched on in Settings > Advanced, like Read what's on screen and Click and type for you. The words in windows it reads go to this server. Your pet still asks before anything that sends, deletes, buys or quits, and Escape stops it.")
                }
            }
            if brain.app == nil {
                Section {
                    Toggle("Answer like a cat", isOn: actsLikeCat).id(brain)
                } footer: { Text("Off lets the model use its own personality.") }
            }
            if brain == .apple || ready.contains(.apple) {
                Section {
                    Toggle("Look things up online", isOn: lookUp)
                } footer: {
                    Text("For Apple Intelligence, and for Talk to your pet in its right-click menu. When a question needs it, the search goes to DuckDuckGo, Wikipedia, Hacker News or Apple Support, and pages are read on your Mac. Nothing else leaves your Mac, and no permission is needed.")
                }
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

private struct VoicePicker: View {
    let store: UserDefaults
    let pet: String?
    let voices: CharacterVoices
    @State private var pending = ""
    @State private var confirm = false
    @State private var downloading = false
    @State private var failed = false
    @State private var selected: String

    init(store: UserDefaults, pet: String?, voices: CharacterVoices) {
        self.store = store
        self.pet = pet
        self.voices = voices
        _selected = State(initialValue: CharacterVoices.voice(for: pet, in: store))
    }

    var body: some View {
        Picker("Voice", selection: Binding(get: { selected }, set: choose)) {
            ForEach(CharacterVoices.choices, id: \.self) { voice in
                Text(CharacterVoices.name(voice)).tag(voice)
            }
        }
        .disabled(downloading)
        .onAppear { selected = CharacterVoices.voice(for: pet, in: store) }
        .alert("Download the voice model?", isPresented: $confirm) {
            Button("Download") { download() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Code Cat will download Kokoro and the selected voice from Hugging Face. Speech runs on your Mac.")
        }
        .alert("Couldn't load the voice", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and try again. Your pet's previous voice is still selected.")
        }
        if downloading {
            ProgressView("Preparing " + CharacterVoices.name(pending) + "…").controlSize(.small)
        }
    }

    private func choose(_ voice: String) {
        guard voice != selected else { return }
        pending = voice
        if voices.prepared.contains(voice) { download() }
        else { confirm = true }
    }

    private func download() {
        downloading = true
        let voice = pending
        Task {
            defer { downloading = false }
            guard await voices.prepare(voice) else { failed = true; return }
            CharacterVoices.save(voice, for: pet, in: store)
            selected = voice
        }
    }
}

private struct PetSettings: View {
    let store: UserDefaults
    @State private var name = ""
    @State private var gender = Gender.unset
    let actions: SettingsActions
    @AppStorage("pet") private var chosen: String?
    @Environment(\.palette) private var palette
    @State private var builtIn: [PetShelf.Entry] = []
    @State private var added: [PetShelf.Entry] = []
    @State private var chatGPT: [PetShelf.Entry] = []

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name, prompt: Text(PetShelf.firstName))
                LabeledContent("Gender") { GenderToggle(gender: $gender, size: 26) }
                HandPicker(changed: actions.handChanged) // every pet gets picked up by it
                VoicePicker(store: store, pet: chosen, voices: actions.voices).id(chosen)
            }
            BubbleSettings()
            Section("Pets") { row(nil); ForEach(builtIn, id: \.sheet) { row($0) } }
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
        .onChange(of: gender) { if gender != actions.gender() { actions.setGender(gender) } }
    }

    private func row(_ e: PetShelf.Entry?) -> some View {
        let on = chosen == e?.sheet.path
        return Button { actions.usePet(e) } label: {
            HStack { Text(on && !name.isEmpty ? name : PetShelf.name(e, in: store)); Spacer(); if on { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(palette.accent) } }.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func refresh() { name = actions.petName(); gender = actions.gender(); builtIn = PetShelf.builtIn(); added = PetShelf.added(); chatGPT = PetShelf.fromChatGPT() }
}

/// Claude Code, Codex, OpenCode, Pi and Hermes: one way to set each up, all telling the pet the same few things.
private struct CodeSettings: View {
    private struct Agent { let name, how, commands: String }
    private static let script = "curl -fsSL https://raw.githubusercontent.com/CGnomazoid/code-cat/main/agents/install.sh | sh -s"
    private let g = Gender.current
    @State private var copied: String?

    private var agents: [Agent] {
        [
            Agent(name: "Claude Code", how: "A plugin. Click \(g.her) to go to the session in the Claude app, or to its terminal.",
                  commands: "claude plugin marketplace add CGnomazoid/code-cat\nclaude plugin install code-cat@code-cat"),
            Agent(name: "Codex", how: "Hooks in your Codex settings. Afterwards, type /hooks in Codex and trust them.", commands: Self.script + " codex"),
            Agent(name: "OpenCode", how: "A plugin file. \(g.She) can tell when a session finishes, fails or asks permission.", commands: Self.script + " opencode"),
            Agent(name: "Pi", how: "An extension. Pi doesn't ask permission by itself, so \(g.she) only waits with you when another extension asks you something.", commands: Self.script + " pi"),
            Agent(name: "Hermes", how: "A plugin, turned on for you if Hermes is installed.", commands: Self.script + " hermes"),
        ]
    }

    var body: some View {
        Form {
            Section { Text("\(g.She) jumps when a session finishes, droops \(g.hers) ears when one fails, and sits waiting when one needs an answer. Click \(g.her) to go to it.") }
            ForEach(agents, id: \.name) { a in
                Section(a.name) {
                    Text(a.how)
                    Text(a.commands).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    Button(copied == a.name ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(a.commands, forType: .string)
                        copied = a.name
                    }
                }
            }
            Section { Text("Paste those into Terminal. New sessions use it from then on. \(g.She)'s told which session it was and which app it's in, never what was said.").foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
    }
}

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var store: UserDefaults?
    var onClose: () -> Void = {}

    func show(store: UserDefaults, actions: SettingsActions, tab: Int = 0) {
        self.store = store
        if window == nil {
            // Taller or shorter, like System Settings, but always the same width.
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Code Cat Settings"
            w.isReleasedWhenClosed = false
            w.toolbarStyle = .unified
            w.contentMinSize = CGSize(width: SettingsView.size.width, height: SettingsView.shortest)
            w.contentMaxSize = CGSize(width: SettingsView.size.width, height: .greatestFiniteMagnitude)
            w.delegate = self
            window = w
        }
        // Fresh each time, so it shows what's true now.
        if window?.isVisible != true {
            let host = NSHostingController(rootView: SettingsView(store: store, actions: actions, tab: tab))
            host.sizingOptions = []
            host.sceneBridgingOptions = [.title, .toolbars]
            window?.contentViewController = host
            let saved = store.double(forKey: "settingsHeight"), room = (NSScreen.main?.visibleFrame.height ?? 900) - 60
            window?.setContentSize(CGSize(width: SettingsView.size.width, height: min(max(saved > 0 ? saved : SettingsView.size.height, SettingsView.shortest), room)))
            window?.center()
        }
        // She has no Dock icon, so the polite activate() can leave the window looking inactive even though it takes clicks.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in self?.window?.makeKey() } // once the app is really in front
    }

    var content: NSView? { window?.contentView }
    var isOpen: Bool { window?.isVisible == true }
    var frame: NSRect? { window?.isVisible == true ? window?.frame : nil }
    var windowNumber: Int? { window?.isVisible == true ? window?.windowNumber : nil }
    func move(to p: NSPoint) { window?.setFrameOrigin(p) }
    func setFrame(_ r: NSRect) { window?.setFrame(r, display: true) }
    func windowWillClose(_ n: Notification) { onClose() }
    /// Opens at the height they left it.
    func windowDidEndLiveResize(_ n: Notification) {
        guard let w = window else { return }
        store?.set(w.contentRect(forFrameRect: w.frame).height, forKey: "settingsHeight")
    }
    func close() { window?.close() }
}
