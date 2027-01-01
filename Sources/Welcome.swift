import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Two pages: a name and an assistant, then its look and whether it moves out of the way. From there it helps people swap Astra for their own pet: one they already have, or a new one made in ChatGPT.
@MainActor
struct WelcomeActions {
    var usePet: (PetShelf.Entry?) -> Void
    var talkTo: (Brain) -> Void
    var setUpServer: () -> Void
    var resize: (Double) -> Void
    var rename: (String) -> Void
    var setGender: (Gender) -> Void         // for the pet on the desktop now
    var roam: (_ on: Bool, _ seeing: Bool) -> Void // seeing: asks for Screen Recording right away
    var preview: (PetShelf.Entry?) -> Void   // shows a pet on the desktop before it's chosen
    var close: () -> Void
    var refit: () -> Void = {}               // after the page asks for a taller window
}

/// Who draws a new pet: ChatGPT's pet maker, or Claude with code. Each is offered only when its app is on this Mac.
enum PetArtist: Equatable { case chatGPT, claude }

enum WelcomePage: Equatable { case name, start, have, make, website, ready, see, phone }

@MainActor
final class WelcomeModel: ObservableObject {
    @Published var page: WelcomePage
    @Published var found: [PetShelf.Entry] = []
    @Published var shelf: [PetShelf.Entry] = []    // the pets in the first page's row, after Astra
    @Published var petPath = DesktopApp.settings.string(forKey: "pet") // the one picked there; nothing is Astra
    var back = WelcomePage.name                   // where Back goes from making a pet: the first page
    @Published var fresh: PetShelf.Entry?          // the one to show off on the last page
    @Published var makerOn = PetMaker.isOn
    @Published var problem: String?
    @Published var name = ""
    @Published var gender = Gender.unset           // the pet they're naming on the first page
    @Published var madeGender: Gender?            // the one they're making, once they've picked
    @Published var details = ""
    @Published var style = PetMaker.styles[0]
    @Published var artist = PetArtist.chatGPT
    @Published var pocket: PocketPet?              // for the iPhone page
    @Published var size = 1.5
    @Published var floor = WelcomeView.floor      // grows when a page has more in it than fits
    var tallest = CGFloat.greatestFiniteMagnitude  // the most the screen allows, set by the window
    var sized = false                             // they've dragged the window to a height of their own, so it stays there
    @Published private(set) var chosen: Sprites?  // the pet they picked in the guide
    @Published var roams = false                  // moves out of the way
    var original = PetShelf.firstName             // what it's called before the guide changes it
    @Published var pick: Brain                    // sets the guide's colors too
    @Published private(set) var ready: Set<Brain> = []
    private(set) var brain: Brain                 // the one in use
    let hasApp: Bool
    let hasClaude: Bool
    private let isReady: (Brain) -> Bool
    var canSee: () -> Bool = { Screenshot.isAllowed }
    private let place: URL
    private var known: Set<String>

    init(page: WelcomePage = .name, brain: Brain = .claude, place: URL = PetShelf.chatGPT, hasApp: Bool = DesktopApp.chatGPT.isInstalled,
         hasClaude: Bool = DesktopApp.claude.isInstalled, isReady: @escaping (Brain) -> Bool = { $0.isReady(.standard) }) {
        self.page = page; self.brain = brain; pick = brain; self.isReady = isReady; self.place = place; self.hasApp = hasApp; self.hasClaude = hasClaude
        known = Set(PetShelf.fromChatGPT(in: place).map(\.sheet.path))
        look()
        artist = !hasApp && hasClaude ? .claude : .chatGPT
        // Without the Claude app, starts on one they do have.
        if brain == .claude, !ready.contains(.claude), let here = BrainCards.main(ready).first(where: ready.contains) { pick = here }
    }

    /// Notices pets ChatGPT finishes while the guide is open.
    func look() {
        makerOn = PetMaker.isOn
        let able = Set(Brain.allCases.filter(isReady))
        if able != ready { ready = able }
        let now = PetShelf.fromChatGPT(in: place)
        if now.map(\.sheet) != found.map(\.sheet) || now.map(\.name) != found.map(\.name) { found = now }
        let all = PetShelf.builtIn() + PetShelf.added() + now
        if all.map(\.sheet) != shelf.map(\.sheet) { shelf = all }
        // A file that's still being saved won't open yet; the next look gets it.
        guard let new = now.first(where: { !known.contains($0.sheet.path) }), (try? PetShelf.open(new)) != nil else { return }
        known.insert(new.sheet.path)
        if page != .name, page != .start, page != .see { show(new) }
    }

    /// Leaves the first page.
    func next() {
        brain = pick
        if let e = brought { brought = nil; show(e) } else { page = .start }
    }

    /// Back to the first page, with the new pet picked in its row.
    func use(_ s: Sprites, path: String? = nil) {
        if let path { petPath = path }
        chosen = s; name = s.name; original = s.name; page = .name
    }

    /// A pet picked in the first page's row. Its name starts out as the one it has.
    func choosePet(_ e: PetShelf.Entry?, _ s: Sprites, called: String) {
        petPath = e?.sheet.path; s.name = called; chosen = s; name = ""; original = called
    }

    /// For people who also want their pet on their iPhone. Opened from her menu or a thought, not part of the guide.
    func offerPhone(_ s: Sprites?) -> Bool {
        pocket = s.flatMap(PocketPet.init)
        if pocket != nil { page = .phone }
        return pocket != nil
    }

    var petName: String { let n = PetShelf.tidy(name); return n.isEmpty ? original : n }
    /// A name typed here goes to whichever pet they end up with.
    func name(for e: PetShelf.Entry) -> String { petName == original ? e.name : petName }

    func show(_ e: PetShelf.Entry) { fresh = e; problem = nil; page = .ready }

    /// A pet file opened from the Finder. It waits until the first questions are answered.
    func bring(_ e: PetShelf.Entry) { if page == .name { brought = e } else { show(e) } }
    private var brought: PetShelf.Entry?

    func add(_ file: URL) {
        do { show(try PetShelf.add(file)) } catch { problem = error.localizedDescription }
    }

    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.codePet, .png, .webP, .zip]
        p.canChooseDirectories = true
        p.message = "Choose a pet file, or your pet's picture sheet, zip or folder"
        if p.runModal() == .OK, let f = p.url { add(f) }
    }
}

struct WelcomeView: View {
    @ObservedObject var model: WelcomeModel
    let actions: WelcomeActions
    let current: Sprites
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    /// From the bottom of the window up to where she stands, at the least. A page with more in it makes it taller, up to what the screen holds.
    static let floor: CGFloat = 574
    static func size(for scale: Double, floor: CGFloat = WelcomeView.floor) -> CGSize { CGSize(width: 580, height: floor + 104 * scale + 40) }

    private var palette: Palette { Palette(model.pick, dark: scheme == .dark) }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.page {
                case .name: meet
                case .start: start
                case .have: page(padded: false) { have.frame(maxWidth: .infinity) }
                case .make: make
                case .website: website
                case .ready: page(padded: false) { ready.frame(maxWidth: .infinity) }
                case .see: page(padded: false) { see.frame(maxWidth: .infinity) }
                case .phone: page(padded: false) { phone.frame(maxWidth: .infinity) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(model.page).transition(.opacity)
            footer
        }
        .frame(height: model.floor - 38) // she stands above this, with her buttons in between
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background { ZStack(alignment: .bottom) { Backdrop(); Spotlight(size: model.size, floor: model.floor) } }
        .onPreferenceChange(Overflow.self) { more in DispatchQueue.main.async { fit(more) } }
        .environment(\.palette, palette).tint(palette.accent)
        .animation(still ? nil : .easeInOut(duration: 0.45), value: model.pick)
        .animation(still ? nil : .easeInOut(duration: 0.22), value: model.page)
        .ignoresSafeArea()
        .onChange(of: model.page == .ready ? model.fresh?.sheet : nil) { _, new in actions.preview(new == nil ? nil : model.fresh) }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(2)); model.look() } }
    }

    /// Taller for a page that doesn't fit, and back down for one that does, never under the usual height.
    private func fit(_ more: CGFloat) {
        guard !model.sized else { return }
        // Never past what the screen allows, or growing and being cut back would chase each other.
        let want = min(model.tallest, max(min(Self.floor, model.tallest), (model.floor + more).rounded()))
        guard abs(more) > 2, abs(want - model.floor) > 2 else { return }
        model.floor = want
        actions.refit()
    }

    private var footer: some View {
        HStack(spacing: 10) {
            switch model.page {
            case .name:
                Text("1 of 2").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Continue", action: next).buttonStyle(GuideButton(main: true)).keyboardShortcut(.defaultAction)
            case .start:
                Button("Back") { model.page = .name }.buttonStyle(GuideButton())
                Text("2 of 2").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Finish") { actions.close() }.buttonStyle(GuideButton(main: true)).keyboardShortcut(.defaultAction)
            case .phone:
                Spacer()
                Button("Done") { actions.close() }.buttonStyle(GuideButton())
            default:
                Button("Back") { model.problem = nil; model.page = model.page == .website ? .make : model.back }.buttonStyle(GuideButton())
                Spacer()
                if model.page == .make, model.hasApp, model.artist == .chatGPT {
                    ProgressView().controlSize(.small)
                    Text("Watching for your new pet").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    private func next() {
        guard model.page == .name else { return }
        actions.rename(model.petName)
        actions.setGender(model.gender)
        actions.talkTo(model.pick)
        model.next()
    }

    // MARK: Pages

    private var meet: some View {
        page {
            VStack(spacing: 0) {
                // Right under her, as if they were her name tag.
                HStack(spacing: 10) {
                    NameField(name: $model.name, original: model.original, done: next)
                    GenderToggle(gender: $model.gender, size: 40)
                }
                Text("Pick a pet, give it a name, and choose the AI that answers when you ask it something.")
                    .foregroundStyle(.primary.opacity(0.7)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                bubbles.padding(.top, 14)
                ownPet.padding(.top, 14)
                if let p = model.problem {
                    Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                }
                // The choices down the left, and the demo of the one picked, big, on the right.
                HStack(alignment: .top, spacing: 16) {
                    BrainCards(pick: $model.pick, ready: model.ready, small: true, vertical: true).frame(width: 190)
                    VStack(alignment: .leading, spacing: 10) {
                        if model.ready.contains(model.pick) { Demo(.ask(model.pick), sprites: shown).frame(maxWidth: .infinity) }
                        about(model.pick)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 20)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var shown: Sprites { model.chosen ?? current }

    /// Astra, the pets that come with her and any they've added, each in a bubble.
    private var bubbles: some View {
        // One row while they fit, then more, so every pet shows without scrolling.
        let count = model.shelf.count + 1, rows = (count + 5) / 6, across = (count + rows - 1) / rows
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(PetBubble.size + 8), spacing: 2), count: across), spacing: 10) {
            PetBubble(entry: nil, name: PetShelf.name(nil, in: DesktopApp.settings), on: model.petPath == nil) { choose(nil, $0) }
            ForEach(model.shelf, id: \.sheet) { e in
                PetBubble(entry: e, name: PetShelf.name(e, in: DesktopApp.settings), on: model.petPath == e.sheet.path) { choose(e, $0) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Making one of their own, in words and with a button. As one more bubble after the pets, people took it for another pet.
    private var ownPet: some View {
        VStack(spacing: 8) {
            Button { model.back = .name; model.page = .make } label: {
                HStack(spacing: 14) {
                    Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(palette.gradient, in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Make your own pet").font(.title3.weight(.semibold))
                        Text("Turn a photo of your real pet into one like these").font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(palette.accent)
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
            }
            .buttonStyle(CardButton())
            .accessibilityElement(children: .ignore).accessibilityLabel("Make your own pet from a photo").accessibilityAddTraits(.isButton)
            HStack(spacing: 4) {
                Text("Already have a pet file?").foregroundStyle(.secondary)
                Button("Import it…", action: importPet).buttonStyle(.plain).foregroundStyle(palette.accent).fontWeight(.medium)
            }
            .font(.callout)
        }
    }

    /// A pet file someone sent them, or one they made elsewhere. It joins the row, picked.
    private func importPet() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.codePet, .png, .webP, .zip]
        p.canChooseDirectories = true
        p.message = "Choose a pet file, or a pet's picture sheet, zip or folder"
        guard p.runModal() == .OK, let f = p.url else { return }
        do {
            let e = try PetShelf.add(f)
            model.problem = nil
            model.look()
            if let s = try? PetShelf.open(e) { choose(e, s) }
        } catch { model.problem = error.localizedDescription }
    }

    /// She swaps right away, up above the window.
    private func choose(_ e: PetShelf.Entry?, _ s: Sprites) {
        guard model.petPath != e?.sheet.path else { return }
        actions.usePet(e)
        model.gender = Gender.of(e?.sheet.path, in: DesktopApp.settings)
        model.choosePet(e, s, called: PetShelf.name(e, in: DesktopApp.settings))
    }

    /// What the chosen one does, and how to get it if it's missing.
    private func about(_ b: Brain) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(b.about).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !model.ready.contains(b) || b.usesWebsite {
                Text(b.missing).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                if let u = b.download { Button("Get \(b.name)") { NSWorkspace.shared.open(u) }.buttonStyle(GuideButton()) }
                if b == .server { Button("Set It Up…") { actions.talkTo(b); actions.setUpServer() }.buttonStyle(GuideButton()) }
            }
            if b == .ollama, model.ready.contains(b) { LocalModelMenu().padding(.top, 2) }
        }
        .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var start: some View {
        page {
            VStack(spacing: 0) {
                headline("Make \(model.petName) yours", "You can change all of this later in Settings.")
                sizes.padding(.top, 16)
                outOfTheWay.padding(.top, 10)
            }
            .padding(.horizontal, 20).frame(maxWidth: .infinity)
        }
    }

    /// Off unless they turn it on. It needs no permission: peeking at the screen as well is in Settings > Advanced.
    private var outOfTheWay: some View {
        let who = model.petName
        return VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { model.roams }, set: { model.roams = $0; actions.roam($0, false) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Move out of my way").font(.headline)
                    Text("\(who) walks to an empty spot when \(model.gender.she) covers a window").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
        }
        .padding(14).background { Panel() }
        .animation(still ? nil : .easeInOut(duration: 0.2), value: model.roams)
    }

    private var have: some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Bring your pet over", model.found.isEmpty ? "ChatGPT hasn't saved any pets on this Mac." : "ChatGPT saved these on this Mac. Pick one.")
            if !model.found.isEmpty {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 12)], spacing: 12) {
                        ForEach(model.found, id: \.sheet) { e in PetCard(entry: e) { model.show(e) } }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: min(260, CGFloat((model.found.count + 3) / 4) * 150))
            }
            drop("\(model.found.isEmpty ? "Drop" : "Or drop") your pet's file here", "The picture sheet with all its poses (PNG or WebP), or a .codepet file, zip or folder", tall: model.found.isEmpty)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "desktopcomputer.and.arrow.down").foregroundStyle(palette.accent).accessibilityHidden(true)
                Text("Made it on another computer? Its folder is in **.codex/pets** inside your home folder there. Zip it, then drop the zip here.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout).padding(.horizontal, 4)
        }
        .padding(.horizontal, 32)
    }

    private var make: some View {
        page {
            title("Make your pet", model.artist == .claude
                  ? "Claude draws a cartoon of your pet from a photo. It can take a while, and it counts toward your Claude plan's limits."
                  : "ChatGPT draws it from a photo. It can take a while, and it counts toward your ChatGPT plan's limits.")
            if model.hasApp && model.hasClaude {
                Picker("Make it with", selection: $model.artist) {
                    Text("ChatGPT").tag(PetArtist.chatGPT)
                    Text("Claude").tag(PetArtist.claude)
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
            }
            about
            if model.artist == .claude {
                step(2, "Send your photo and this prompt") {
                    Text("Claude opens with the prompt filled in. **Drag your photo into the chat**, then press Return.")
                    let p = PetMaker.claudePrompt(name: model.name, details: model.details, style: model.style, gender: model.madeGender ?? .unset)
                    HStack {
                        Button("Open in Claude") { NSWorkspace.shared.open(PetMaker.claudeLink(p)) }.buttonStyle(GuideButton(main: true))
                        CopyButton(text: p)
                    }
                    PromptBox(text: p, height: 64)
                }
                bringBack(3, "Claude")
            } else if model.hasApp {
                step(2, "Turn on ChatGPT's pet maker", done: model.makerOn) {
                    if model.makerOn { Text("It's on.").foregroundStyle(.secondary) } else {
                        Text("You only do this once. In ChatGPT's settings, choose **Pets**, then **Create pet**. When a new chat opens, come back here.")
                        Button("Open ChatGPT Settings") { NSWorkspace.shared.open(PetMaker.settings) }.buttonStyle(GuideButton())
                    }
                }
                step(3, "Send your photo and this prompt") {
                    Text("ChatGPT opens with the prompt filled in. **Drag your photo into the chat**, then press Return.")
                    Demo(.photo, sprites: current).frame(width: 300, height: 170)
                    let p = PetMaker.prompt(name: model.name, details: model.details, style: model.style, gender: model.madeGender ?? .unset)
                    HStack {
                        Button("Open in ChatGPT") { NSWorkspace.shared.open(PetMaker.link(p)) }.buttonStyle(GuideButton(main: true))
                        CopyButton(text: p)
                    }
                    PromptBox(text: p, height: 64)
                }
                bringBack(4, "ChatGPT")
            } else {
                step(2, "Get the ChatGPT app") {
                    Text("It has a pet maker built in.")
                    Button("Download ChatGPT") { NSWorkspace.shared.open(PetMaker.download) }.buttonStyle(GuideButton(main: true))
                }
            }
            Button("Use the ChatGPT website instead") { model.page = .website }.buttonStyle(.plain).foregroundStyle(palette.accent).fontWeight(.medium)
                .frame(maxWidth: .infinity)
        }
    }

    /// The download goes through Import, a file picker, so the Mac never asks to let Code Cat into Downloads.
    private func bringBack(_ n: Int, _ who: String) -> some View {
        step(n, "Bring it into Code Cat") {
            Text("When \(who) gives you a download, click **Import** and pick it. The .zip is fine as it is, no need to open it.")
            Button("Import…") { model.choose() }.buttonStyle(GuideButton(main: true))
            if let p = model.problem { Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
        .dropDestination(for: URL.self) { files, _ in
            guard let f = files.first else { return false }
            model.add(f)
            return true
        }
    }

    private var website: some View {
        page {
            title("Make it on the website", "This also works on your phone, but it's more hit or miss than the app. You may need a few tries.")
            about
            step(2, "Send your photo and this prompt") {
                Text("Copy the prompt, open ChatGPT, attach your photo and paste.")
                let p = PetMaker.websitePrompt(name: model.name, details: model.details, style: model.style, gender: model.madeGender ?? .unset)
                HStack {
                    CopyButton(text: p, main: true)
                    Button("Open chatgpt.com") { NSWorkspace.shared.open(PetMaker.website) }.buttonStyle(GuideButton())
                }
                PromptBox(text: p, height: 80)
            }
            step(3, "Bring the picture back") {
                drop("Drop the finished picture here", "Download it from ChatGPT first. A screenshot won't work.")
            }
        }
    }

    @ViewBuilder private var ready: some View {
        if let e = model.fresh, let s = try? PetShelf.open(e) {
            let called = model.name(for: e)
            VStack(spacing: 0) {
                headline("Here's \(called)!", "Purring and closing its eyes when petted works for every pet.\nThe petting hand is only drawn for \(PetShelf.firstName), but a hand picks up any pet you drag.", big: true)
                Button {
                    actions.usePet(e); actions.rename(called)
                    if let g = model.madeGender { actions.setGender(g) }
                    model.gender = Gender.of(e.sheet.path, in: DesktopApp.settings)
                    s.name = called; model.use(s, path: e.sheet.path)
                } label: { Text("Use \(called)").font(.title3.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 3) }
                    .buttonStyle(GuideButton(main: true)).keyboardShortcut(.defaultAction).padding(.top, 26)
            }
            .padding(.horizontal, 32)
        }
    }

    /// While System Settings is open. Goes back by itself once it's allowed.
    private var see: some View {
        VStack(spacing: 0) {
            IconTile(icon: "eye.fill", palette: palette, size: 52).padding(.bottom, 14)
            headline("Turn on Code Cat", "This is optional. Changed your mind? Just click Back.")
            VStack(spacing: 12) {
                step(1, "Open System Settings") {
                    Text("Click **Open System Settings** in your Mac's message. If you don't see it, use this button.")
                    Button("Open System Settings") { actions.roam(true, true) }.buttonStyle(GuideButton())
                }
                step(2, "Turn on the switch next to Code Cat") {
                    Text("Your Mac calls this **Screen & System Audio Recording**, but Code Cat doesn't record anything. If your Mac wants to quit and reopen Code Cat, let it. \(model.petName) will bring you right back here.")
                }
            }
            .padding(.top, 20)
        }
        .padding(.horizontal, 52)
        .task {
            while !Task.isCancelled {
                if model.canSee() { model.page = .start; return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder private var phone: some View {
        if let p = model.pocket {
            VStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Color(red: 0.75, green: 0.89, blue: 0.96))
                    Circle().fill(Color(red: 1, green: 0.79, blue: 0.3)).frame(width: 30).offset(x: -46, y: -70)
                    Image(decorative: p.picture, scale: 1).resizable().interpolation(p.isPixels ? .none : .high).scaledToFit()
                        .frame(height: 104).padding(.bottom, 12).offset(x: 12)
                }
                .frame(width: 162, height: 162)
                .overlay(alignment: .topLeading) {
                    Text(p.name).font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(Color(red: 0.08, green: 0.15, blue: 0.23))
                        .lineLimit(1).frame(maxWidth: 122, alignment: .leading).padding(20)
                }.clipShape(.rect(cornerRadius: 34, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 14, y: 7)
                .scaleEffect(0.72).frame(width: 117, height: 117)
                .accessibilityElement().accessibilityLabel("A widget with \(p.name) in it")
                headline("Take \(p.name) with you?", "Claude can put \(p.name) on your iPhone's Home Screen. Tap to pet, and the mood changes through the day.\(p.isRedrawn ? " The widget redraws \(p.name) by itself, so your pet's picture doesn't have to go on the web." : "")").padding(.top, 18)
                VStack(spacing: 12) {
                    step(1, "Ask Claude to make it") {
                        Text("Claude opens with the request filled in. Press Return to send it.")
                        HStack {
                            Button("Open in Claude") {
                                if DesktopApp.claude.isInstalled, let u = URL(string: DesktopApp.claude.link!(p.prompt)) { NSWorkspace.shared.open(u) }
                                else { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(p.prompt, forType: .string); NSWorkspace.shared.open(URL(string: "https://claude.ai/new")!) }
                            }
                            .buttonStyle(GuideButton(main: true))
                            CopyButton(text: p.prompt)
                        }
                        if !DesktopApp.claude.isInstalled { Text("The Claude app isn't on this Mac, so this opens the website and copies the request for you to paste.").font(.callout).foregroundStyle(.secondary) }
                    }
                    step(2, "Add it on your iPhone") {
                        Text("When it's done, open the same chat in the Claude app on your iPhone and follow its steps. Widgets need iOS 26.4 or later and a paid Claude plan (Pro, Max or Ultra).")
                    }
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, 32)
        }
    }

    // MARK: Pieces

    /// Changes the pet on the spot, up above the window. A card of its own, so it isn't missed.
    private var sizes: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Size").font(.headline)
                    Text("\(model.petName) grows and shrinks right above this window").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text(SizeSlider.sizes[SizeSlider.index(of: model.size)].name).font(.callout.weight(.medium)).foregroundStyle(palette.accent)
            }
            SizeSlider(scale: model.size) { model.size = $0; actions.resize($0) }
        }
        .padding(14).background { Panel() }
    }

    private func page(padded: Bool = true, @ViewBuilder _ content: () -> some View) -> some View {
        let inside = content()
        return GeometryReader { room in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { inside }.padding(.horizontal, padded ? 32 : 0).padding(.vertical, 12)
                    .background { GeometryReader { g in Color.clear.preference(key: Overflow.self, value: g.size.height - room.size.height) } }
                    .frame(maxWidth: .infinity, minHeight: room.size.height) // short pages sit in the middle
            }
            .scrollBounceBehavior(.basedOnSize)
        }
            .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22) } }
    }

    private var about: some View {
        step(1, "Tell it about your pet") {
            HStack(spacing: 10) {
                TextField("Name", text: $model.name, prompt: Text("Your pet's name").foregroundStyle(.tertiary)).labelsHidden()
                GenderToggle(gender: Binding(get: { model.madeGender ?? .unset }, set: { model.madeGender = $0 }), size: 28)
            }
            TextField("Details", text: $model.details, prompt: Text("Anything the photo doesn't show, such as a white tail tip").foregroundStyle(.tertiary), axis: .vertical)
                .labelsHidden().lineLimit(2...3)
            HStack(spacing: 6) {
                ForEach(PetMaker.styles, id: \.self) { s in
                    let on = model.style == s
                    Button { model.style = s } label: {
                        Text(s).font(.callout.weight(on ? .semibold : .regular)).foregroundStyle(on ? .white : .primary)
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .background { if on { Capsule().fill(palette.gradient) } else { Capsule().fill(.primary.opacity(0.07)) } }
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel("Style")
        }
        .textFieldStyle(GuideField())
    }

    /// Centered, under a picture.
    private func headline(_ s: String, _ more: String, big: Bool = false) -> some View {
        VStack(spacing: 7) {
            Text(s).font(.system(size: big ? 34 : 27, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Text(more).foregroundStyle(.primary.opacity(0.7)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
    }

    private func title(_ s: String, _ more: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(s).font(.system(size: 27, weight: .bold, design: .rounded)).accessibilityAddTraits(.isHeader)
            Text(more).foregroundStyle(.primary.opacity(0.7)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }

    private func step(_ n: Int, _ s: String, done: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group { if done { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) } else { Text("\(n)").font(.system(size: 14, weight: .bold, design: .rounded)) } }
                .foregroundStyle(.white).frame(width: 26, height: 26)
                .background { if done { Circle().fill(Color(red: 0.14, green: 0.52, blue: 0.28)) } else { Circle().fill(palette.gradient) } }
                .accessibilityElement().accessibilityLabel(done ? "Step \(n), done" : "Step \(n)")
            VStack(alignment: .leading, spacing: 9) {
                Text(s).font(.headline).padding(.top, 4)
                content().fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background { Panel() }
    }

    private func choice(_ icon: String, _ s: String, _ more: String, main: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 14) {
                if main { IconTile(icon: icon, palette: palette, size: 40) } else {
                    Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(palette.accent).frame(width: 40, height: 40)
                        .background(palette.accent.opacity(0.13), in: .rect(cornerRadius: 12, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) { Text(s).font(.headline); Text(more).font(.callout).foregroundStyle(.secondary) }
                Spacer()
                Image(systemName: "chevron.right").fontWeight(.semibold).foregroundStyle(main ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.tertiary))
            }
            .padding(12)
        }
        .buttonStyle(CardButton())
    }

    private func drop(_ s: String, _ more: String, tall: Bool = false) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "arrow.down.doc.fill").font(.system(size: tall ? 34 : 22)).foregroundStyle(palette.accent).padding(.bottom, 2).accessibilityHidden(true)
            Text(s).font(.headline)
            Text(more).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Choose File…") { model.choose() }.buttonStyle(GuideButton(main: tall)).padding(.top, 6)
            if let p = model.problem { Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true).padding(.top, 4) }
        }
        .padding(.horizontal, 16).padding(.vertical, tall ? 44 : 16)
        .frame(maxWidth: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            shape.fill(palette.accent.opacity(0.06)).overlay { shape.strokeBorder(palette.accent.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
        }
        .contentShape(.rect)
        .dropDestination(for: URL.self) { files, _ in
            guard let f = files.first else { return false }
            model.add(f)
            return true
        }
    }
}

/// The pet sitting and blinking, with a wave now and then.
struct PetPreview: View {
    let sprites: Sprites
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: still)) { t in
            Image(decorative: frame(t.date.timeIntervalSinceReferenceDate), scale: 1).resizable().interpolation(.high)
                .aspectRatio(192 / 208, contentMode: .fit).frame(height: height)
        }
        .accessibilityElement().accessibilityLabel(sprites.name)
    }

    private func frame(_ t: Double) -> CGImage {
        guard !still else { return sprites.frame(.idle, 0) }
        let at = t.truncatingRemainder(dividingBy: 6)
        for (a, from) in [(Anim.idle, 1.5), (.wave, 3.5)] {
            let i = Int((at - from) / sprites.pace(a))
            if at >= from, i < sprites.count(a) { return sprites.frame(a, i) }
        }
        return sprites.frame(.idle, 0)
    }
}

/// How much taller a page is than the room it has. It scrolls only when the screen can't hold it.
private struct Overflow: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// One pet in the first page's row: round, moving, with its name under it and a ring when it's the one.
private struct PetBubble: View {
    static let size: CGFloat = 76
    let entry: PetShelf.Entry?
    let name: String
    let on: Bool
    let act: (Sprites) -> Void
    @State private var sprites: Sprites?
    @Environment(\.palette) private var palette

    var body: some View {
        Button { if let sprites { act(sprites) } } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .bottom) {
                    Circle().fill(palette.accent.opacity(on ? 0.2 : 0.09))
                    if let sprites { PetPreview(sprites: sprites, height: Self.size * 1.3).offset(y: 6) }
                }
                .frame(width: Self.size, height: Self.size).clipShape(.circle)
                .overlay { Circle().strokeBorder(on ? palette.accent : .primary.opacity(0.12), lineWidth: on ? 3 : 1) }
                Text(name).font(.callout.weight(on ? .semibold : .regular)).foregroundStyle(on ? Color.primary : Color.secondary)
                    .lineLimit(1).frame(width: Self.size + 10)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(sprites == nil)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .task {
            if let entry { sprites = try? PetShelf.open(entry) } else { sprites = try? Sprites.astra() }
        }
    }
}

private struct PetCard: View {
    let entry: PetShelf.Entry
    let act: () -> Void
    @State private var sprites: Sprites?
    @State private var failed = false

    var body: some View {
        Button(action: act) {
            VStack(spacing: 4) {
                if let sprites { PetPreview(sprites: sprites, height: 84) }
                else { Image(systemName: failed ? "questionmark.square.dashed" : "cat").font(.largeTitle).foregroundStyle(.tertiary).frame(height: 84) }
                Text(entry.name).lineLimit(1)
                if failed { Text("Can't be opened").font(.caption).foregroundStyle(.secondary) }
            }
            .fontWeight(.medium).padding(10).frame(maxWidth: .infinity)
        }
        .buttonStyle(CardButton()).disabled(sprites == nil)
        .task { sprites = try? PetShelf.open(entry); failed = sprites == nil }
    }
}

private struct NameField: View {
    @Binding var name: String
    let original: String
    let done: () -> Void
    @FocusState private var typing: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        TextField("Name", text: $name, prompt: Text(original).foregroundStyle(.tertiary)).labelsHidden()
            .textFieldStyle(.plain).font(.system(size: 21, weight: .semibold, design: .rounded)).multilineTextAlignment(.center)
            .focused($typing).onSubmit(done)
            .padding(.horizontal, 16).padding(.vertical, 9).frame(width: 300)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(typing ? palette.accent : .primary.opacity(0.14), lineWidth: typing ? 2 : 1) }
            .task { typing = true }
    }
}

private struct PromptBox: View {
    let text: String
    let height: CGFloat
    var body: some View {
        ScrollView { Text(text).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10) }
            .frame(height: height)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
    }
}

private struct CopyButton: View {
    let text: String
    var main = false
    @State private var copied: String?
    var body: some View {
        Button(copied == text ? "Copied" : "Copy Prompt") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = text
        }
        .buttonStyle(GuideButton(main: main))
    }
}

@MainActor
final class WelcomeWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private(set) var model: WelcomeModel?
    private(set) var talkTo: (Brain) -> Void = { _ in }
    var onMove: () -> Void = {}
    var onClose: () -> Void = {}

    func show(_ model: WelcomeModel? = nil, current: Sprites, in area: NSRect? = nil, talkTo: @escaping (Brain) -> Void = { _ in }, setUpServer: @escaping () -> Void = {},
              resize: @escaping (Double) -> Void = { _ in }, rename: @escaping (String) -> Void = { _ in }, setGender: @escaping (Gender) -> Void = { _ in }, preview: @escaping (PetShelf.Entry?) -> Void = { _ in }, roam: @escaping (Bool, Bool) -> Void = { _, _ in },
              usePet: @escaping (PetShelf.Entry?) -> Void) {
        if window?.isVisible != true || model != nil {
            let w = window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Your Code Cat"
            w.isReleasedWhenClosed = false
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            let m = model ?? WelcomeModel()
            self.model = m
            self.talkTo = talkTo
            let host = NSHostingController(rootView: WelcomeView(
                model: m, actions: WelcomeActions(usePet: usePet, talkTo: talkTo, setUpServer: setUpServer, resize: resize, rename: rename, setGender: setGender, roam: roam, preview: preview,
                                  close: { [weak self] in self?.close() }, refit: { [weak self] in self?.refit() }), current: current))
            host.sizingOptions = [] // or it adds the title bar's height
            w.contentViewController = host
            if let a = area ?? NSScreen.main?.visibleFrame { m.tallest = Self.tallest(a, m.size); m.floor = min(m.floor, m.tallest) }
            w.setContentSize(WelcomeView.size(for: m.size, floor: m.floor))
            limit(w, m)
            w.center()
            if let a = area {
                w.setFrameOrigin(NSPoint(x: a.midX - w.frame.width / 2, y: max(a.minY, a.midY - w.frame.height / 2)))
            }
            w.delegate = self
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Makes room for her new size. The top edge moves; the rest stays put unless it would leave the screen.
    func fit(_ scale: Double, in a: NSRect) {
        guard isOpen, let w = window else { return }
        model?.size = scale
        if let m = model { m.tallest = Self.tallest(a, scale); m.floor = min(m.floor, m.tallest); limit(w, m) }
        var f = w.frame
        f.size = WelcomeView.size(for: scale, floor: model?.floor ?? WelcomeView.floor)
        f.origin.y = max(a.minY, min(f.minY, a.maxY - f.height))
        w.setFrame(f, display: true)
    }
    /// The page asked for another height. It grows upward, as far as the screen goes, and she moves up with it.
    func refit() {
        guard isOpen, let w = window, let m = model else { return }
        let a = w.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? w.frame
        m.tallest = Self.tallest(a, m.size)
        m.floor = min(m.floor, m.tallest)
        var f = w.frame
        f.size = WelcomeView.size(for: m.size, floor: m.floor)
        guard abs(f.height - w.frame.height) > 1 else { return }
        f.origin.y = max(a.minY, min(f.minY, a.maxY - f.height))
        w.setFrame(f, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        onMove()
    }
    /// Aside for the Settings window, and back.
    func slide(to x: CGFloat, animate: Bool) {
        guard isOpen, let w = window, abs(w.frame.minX - x) > 1 else { return }
        w.setFrame(NSRect(origin: NSPoint(x: x.rounded(), y: w.frame.minY), size: w.frame.size), display: true, animate: animate)
        onMove()
    }
    func windowDidMove(_ n: Notification) { onMove() }

    /// The window stays well short of the screen's height, on every page and with her at any size. Past that the page scrolls.
    static func tallest(_ a: NSRect, _ scale: Double) -> CGFloat { max(380, (a.height * 0.82 - 104 * scale - 40).rounded()) }
    /// Only the height can be dragged: down to where the buttons still fit, up to the screen.
    private func limit(_ w: NSWindow, _ m: WelcomeModel) {
        let room = WelcomeView.size(for: m.size, floor: 0).height
        w.contentMinSize = NSSize(width: 580, height: room + 380)
        w.contentMaxSize = NSSize(width: 580, height: CGFloat.greatestFiniteMagnitude)
    }
    /// Dragged to another height: the page fits itself in, scrolling if it has to, and she stays on top.
    func windowDidResize(_ n: Notification) {
        guard let w = window, let m = model, w.inLiveResize else { return }
        m.sized = true
        m.floor = max(380, (w.contentView?.bounds.height ?? w.frame.height) - WelcomeView.size(for: m.size, floor: 0).height)
        onMove()
    }
    func windowWillClose(_ n: Notification) { onClose() }
    var frame: NSRect? { isOpen ? window?.frame : nil }
    var isOpen: Bool { window?.isVisible == true }
    var content: NSView? { window?.contentView }
    func close() { window?.close(); window?.contentViewController = nil; model = nil }
}
