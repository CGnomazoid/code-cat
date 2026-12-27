import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Helps people swap Astra for their own pet: one they already have, or a new one made in ChatGPT.
@MainActor
struct WelcomeActions {
    var usePet: (PetShelf.Entry?) -> Void
    var close: () -> Void
}

enum WelcomePage: Equatable { case start, have, make, website, ready, phone }

@MainActor
final class WelcomeModel: ObservableObject {
    @Published var page: WelcomePage
    @Published var found: [PetShelf.Entry] = []
    @Published var fresh: PetShelf.Entry?          // the one to show off on the last page
    @Published var makerOn = PetMaker.isOn
    @Published var problem: String?
    @Published var name = ""
    @Published var details = ""
    @Published var style = PetMaker.styles[0]
    @Published var pocket: PocketPet?              // for the iPhone page
    let hasApp: Bool
    private let place: URL
    private var known: Set<String>

    init(page: WelcomePage = .start, place: URL = PetShelf.chatGPT, hasApp: Bool = DesktopApp.chatGPT.isInstalled) {
        self.page = page; self.place = place; self.hasApp = hasApp
        known = Set(PetShelf.fromChatGPT(in: place).map(\.sheet.path))
        look()
    }

    /// Notices pets ChatGPT finishes while the guide is open.
    func look() {
        makerOn = PetMaker.isOn
        let now = PetShelf.fromChatGPT(in: place)
        if now.map(\.sheet) != found.map(\.sheet) || now.map(\.name) != found.map(\.name) { found = now }
        // A file that's still being saved won't open yet; the next look gets it.
        guard let new = now.first(where: { !known.contains($0.sheet.path) }), (try? PetShelf.open(new)) != nil else { return }
        known.insert(new.sheet.path)
        if page != .start { show(new) }
    }

    /// The last page, for people who also want their pet on their iPhone. Skipped if it can't be made.
    func offerPhone(_ s: Sprites?) -> Bool {
        pocket = s.flatMap(PocketPet.init)
        if pocket != nil { page = .phone }
        return pocket != nil
    }

    func show(_ e: PetShelf.Entry) { fresh = e; problem = nil; page = .ready }

    func add(_ file: URL) {
        do { show(try PetShelf.add(file)) } catch { problem = error.localizedDescription }
    }

    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.png, .webP, .zip]
        p.message = "Choose your pet's picture sheet or zip"
        if p.runModal() == .OK, let f = p.url { add(f) }
    }
}

struct WelcomeView: View {
    @ObservedObject var model: WelcomeModel
    let actions: WelcomeActions
    let astra: Sprites?
    let current: Sprites

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.page {
                case .start: start
                case .have: have
                case .make: make
                case .website: website
                case .ready: ready
                case .phone: phone
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if model.page == .phone {
                Divider()
                HStack { Spacer(); Button("Finish") { actions.close() } }.padding(.horizontal, 20).padding(.vertical, 12)
            } else if model.page != .start {
                Divider()
                HStack {
                    Button("Back") { model.problem = nil; model.page = model.page == .website ? .make : .start }
                    Spacer()
                    if model.page == .make, model.hasApp {
                        ProgressView().controlSize(.small)
                        Text("Your pet will show up here when it's ready").font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .frame(width: 540, height: 600)
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(2)); model.look() } }
    }

    // MARK: Pages

    private var start: some View {
        VStack(spacing: 14) {
            if let astra { PetPreview(sprites: astra, height: 150).padding(.top, 24) }
            Text("Meet Astra. Now let's get yours.").font(.title.bold())
            Text("Astra is a real cat, and she's just here to get you started.\nYour Code Cat can be your own cat, your dog, or anything you like.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            VStack(spacing: 10) {
                choice("wand.and.stars", "Make my pet", "Turn a photo into a pet with ChatGPT") { model.page = .make }
                choice("checkmark.seal", "I already have a ChatGPT pet", "Find it on this Mac or add its file") { model.page = .have }
                choice("cat", "Keep \(current.name) for now", "You can do this later: right-click, then Pet") { if !model.offerPhone(current) { actions.close() } }
            }
            .padding(.top, 10)
        }
        .padding(.horizontal, 48)
    }

    private var have: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Bring your pet over", model.found.isEmpty ? "ChatGPT hasn't saved any pets on this Mac." : "ChatGPT saved these on this Mac. Pick one.")
            if !model.found.isEmpty {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 12) {
                        ForEach(model.found, id: \.sheet) { e in PetCard(entry: e) { model.show(e) } }
                    }
                }
                .frame(height: min(230, CGFloat((model.found.count + 3) / 4) * 136))
            }
            drop("Or drop your pet's file here", "The picture sheet with all its poses (PNG or WebP), or a zip")
            Text("Made it on another computer? Its folder is in **.codex/pets** inside your home folder there. Zip it, then drop the zip here.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(24)
    }

    private var make: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                title("Make your pet", "ChatGPT draws it from a photo. It can take a while, and it counts toward your ChatGPT plan's limits.")
                about
                if model.hasApp {
                    step(2, "Turn on ChatGPT's pet maker", done: model.makerOn) {
                        if model.makerOn { Text("It's on.").foregroundStyle(.secondary) } else {
                            Text("You only do this once. In ChatGPT's settings, choose **Pets**, then **Create pet**. When a new chat opens, come back here.")
                            Button("Open ChatGPT Settings") { NSWorkspace.shared.open(PetMaker.settings) }
                        }
                    }
                    step(3, "Send your photo and this prompt") {
                        Text("ChatGPT opens with the prompt filled in. **Drag your photo into the chat**, then press Return.")
                        let p = PetMaker.prompt(name: model.name, details: model.details, style: model.style)
                        HStack {
                            Button("Open in ChatGPT") { NSWorkspace.shared.open(PetMaker.link(p)) }.buttonStyle(.borderedProminent)
                            CopyButton(text: p)
                        }
                        PromptBox(text: p, height: 110)
                    }
                } else {
                    step(2, "Get the ChatGPT app") {
                        Text("It has a pet maker built in, and Code Cat finds the finished pet by itself.")
                        Button("Download ChatGPT") { NSWorkspace.shared.open(PetMaker.download) }
                    }
                }
                Button("Use the ChatGPT website instead") { model.page = .website }.buttonStyle(.link)
            }
            .padding(24)
        }
    }

    private var website: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                title("Make it on the website", "This also works on your phone, but it's more hit or miss than the app. You may need a few tries.")
                about
                step(2, "Send your photo and this prompt") {
                    Text("Copy the prompt, open ChatGPT, attach your photo and paste.")
                    let p = PetMaker.websitePrompt(name: model.name, details: model.details, style: model.style)
                    HStack {
                        CopyButton(text: p)
                        Button("Open chatgpt.com") { NSWorkspace.shared.open(PetMaker.website) }
                    }
                    PromptBox(text: p, height: 80)
                }
                step(3, "Bring the picture back") {
                    drop("Drop the finished picture here", "Download it from ChatGPT first. A screenshot won't work.")
                }
            }
            .padding(24)
        }
    }

    @ViewBuilder private var ready: some View {
        if let e = model.fresh, let s = try? PetShelf.open(e) {
            VStack(spacing: 14) {
                PetPreview(sprites: s, height: 230).padding(.top, 50)
                Text("Here's \(e.name)!").font(.title.bold())
                Text("Purring and closing its eyes when petted works for every pet.\nThe petting hand is only drawn for Astra.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button("Use \(e.name)") { actions.usePet(e); if !model.offerPhone(s) { actions.close() } }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction).padding(.top, 8)
            }
            .padding(24)
        }
    }

    @ViewBuilder private var phone: some View {
        if let p = model.pocket {
            VStack(spacing: 14) {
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
                .padding(.top, 26)
                .accessibilityElement().accessibilityLabel("A widget with \(p.name) in it")
                Text("Take \(p.name) with you?").font(.title2.bold())
                Text("Optional: Claude can put \(p.name) on your iPhone's Home Screen. Tap to pet, and the mood changes through the day.\(p.isPixels ? " The widget is pixel art, so your pet's picture doesn't have to go on the web." : "")")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 16) {
                    step(1, "Ask Claude to make it") {
                        Text("Claude opens with the request filled in. Press Return to send it.")
                        HStack {
                            Button("Open in Claude") {
                                if DesktopApp.claude.isInstalled, let u = URL(string: DesktopApp.claude.link!(p.prompt)) { NSWorkspace.shared.open(u) }
                                else { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(p.prompt, forType: .string); NSWorkspace.shared.open(URL(string: "https://claude.ai/new")!) }
                            }
                            .buttonStyle(.borderedProminent)
                            CopyButton(text: p.prompt)
                        }
                        if !DesktopApp.claude.isInstalled { Text("The Claude app isn't on this Mac, so this opens the website and copies the request for you to paste.").font(.callout).foregroundStyle(.secondary) }
                    }
                    step(2, "Add it on your iPhone") {
                        Text("When it's done, open the same chat in the Claude app on your iPhone and follow its steps. You need iOS 26.4 or later.")
                    }
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 40)
        }
    }

    // MARK: Pieces

    private var about: some View {
        step(1, "Tell it about your pet") {
            TextField("Name", text: $model.name, prompt: Text("Name, such as Mochi")).labelsHidden()
            TextField("Details", text: $model.details, prompt: Text("Anything the photo doesn't show, such as a white tail tip"), axis: .vertical)
                .labelsHidden().lineLimit(2...3)
            Picker("Style", selection: $model.style) { ForEach(PetMaker.styles, id: \.self) { Text($0) } }.pickerStyle(.segmented)
        }
        .textFieldStyle(.roundedBorder)
    }

    private func title(_ s: String, _ more: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(s).font(.title2.bold())
            Text(more).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func step(_ n: Int, _ s: String, done: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(n).circle.fill")
                .font(.title2).foregroundStyle(done ? Color.green : Color.accentColor)
                .accessibilityLabel(done ? "Step \(n), done" : "Step \(n)")
            VStack(alignment: .leading, spacing: 8) {
                Text(s).font(.headline)
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func choice(_ icon: String, _ s: String, _ more: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title2).frame(width: 30).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) { Text(s).font(.headline); Text(more).font(.callout).foregroundStyle(.secondary) }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func drop(_ s: String, _ more: String) -> some View {
        VStack(spacing: 6) {
            Text(s).font(.headline)
            Text(more).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Choose File…") { model.choose() }.padding(.top, 4)
            if let p = model.problem { Label(p, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background { RoundedRectangle(cornerRadius: 12).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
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
            .padding(10).frame(maxWidth: .infinity)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(sprites == nil)
        .task { sprites = try? PetShelf.open(entry); failed = sprites == nil }
    }
}

private struct PromptBox: View {
    let text: String
    let height: CGFloat
    var body: some View {
        ScrollView { Text(text).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10) }
            .frame(height: height)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }
}

private struct CopyButton: View {
    let text: String
    @State private var copied: String?
    var body: some View {
        Button(copied == text ? "Copied" : "Copy Prompt") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = text
        }
    }
}

@MainActor
final class WelcomeWindow {
    private var window: NSWindow?
    private(set) var model: WelcomeModel?

    func show(_ model: WelcomeModel? = nil, current: Sprites, usePet: @escaping (PetShelf.Entry?) -> Void) {
        if window?.isVisible != true || model != nil {
            let w = window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Your Code Cat"
            w.isReleasedWhenClosed = false
            let m = model ?? WelcomeModel()
            self.model = m
            w.contentViewController = NSHostingController(rootView: WelcomeView(
                model: m, actions: WelcomeActions(usePet: usePet, close: { [weak self] in self?.close() }), astra: try? Sprites.astra(), current: current))
            w.setContentSize(CGSize(width: 540, height: 600))
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    var content: NSView? { window?.contentView }
    func close() { window?.close(); window?.contentViewController = nil; model = nil }
}
