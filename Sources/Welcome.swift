import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Helps people swap Astra for their own pet: one they already have, or a new one made in ChatGPT.
@MainActor
struct WelcomeActions {
    var usePet: (PetShelf.Entry?) -> Void
    var close: () -> Void
}

enum WelcomePage: Equatable { case start, have, make, website, ready }

enum PetMaker {
    /// ChatGPT's own pet-making skill. It's added the first time someone chooses Create pet.
    static let skill = URL.homeDirectory.appending(path: ".codex/skills/hatch-pet/SKILL.md")
    static var isOn: Bool { FileManager.default.fileExists(atPath: skill.path) }
    static let settings = URL(string: "codex://settings")!
    static let download = URL(string: "https://chatgpt.com/download")!
    static let website = URL(string: "https://chatgpt.com/")!

    static let styles = ["Cartoon", "Pixel art", "Plush toy", "Painted"]

    private static func look(_ style: String) -> String {
        switch style {
        case "Pixel art": "pixel art"
        case "Plush toy": "a soft plush toy"
        case "Painted": "a soft painted illustration"
        default: "a flat 2D cartoon with clean dark outlines"
        }
    }

    private static func about(_ name: String, _ details: String, _ style: String) -> String {
        func tidy(_ s: String, _ most: Int) -> String {
            String(s.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(most))
        }
        let n = tidy(name, 40), d = tidy(details, 600)
        return ["Name: " + (n.isEmpty ? "pick a short, cute one" : n), d.isEmpty ? nil : "About my pet: " + d, "Style: " + look(style)]
            .compactMap { $0 }.joined(separator: "\n")
    }

    /// For the ChatGPT app, whose skill knows the layout and saves the pet where Code Cat looks.
    static func prompt(name: String, details: String, style: String) -> String {
        """
        Use $hatch-pet to make a desktop pet from the photo I attached.

        \(about(name, details, style))

        - Match the photo: same markings, colors, ears, eyes and body shape. If the two sides look different, don't mirror them.
        - No clothes or accessories unless they're in the photo.
        - Make the idle animation a slow blink, sitting and facing me, with both eyes fully closed in the third frame.
        - When it's finished, save it to my pets folder on this Mac.
        """
    }

    /// For ChatGPT anywhere else, which has to be told the whole layout.
    static func websitePrompt(name: String, details: String, style: String) -> String {
        """
        Make a sprite sheet of the pet in the photo I attached, for an animated desktop pet.

        \(about(name, details, style))

        THE IMAGE: one PNG, exactly 1536 x 2288 pixels, with a transparent background. It's a grid of 8 columns and 11 rows. Every cell is 192 x 208 pixels and holds one frame.

        ROWS, top to bottom, 8 frames each, left to right:
        1. Sitting, facing me, blinking slowly. Eyes fully closed in frame 3.
        2. Running to the right, side view.
        3. Running to the left, side view.
        4. Sitting and waving one front paw.
        5. Jumping: crouch, leap, land.
        6. Sad: ears and head droop.
        7. Waiting: sitting up, looking at me hopefully.
        8. Batting at something with a paw.
        9. Curious: leaning in and sniffing.
        10. Sitting still while the head looks around, clockwise: up, up and slightly right, up-right, right and slightly up, right, right and slightly down, down-right, down and slightly right.
        11. The same, carrying on clockwise: down, down and slightly left, down-left, left and slightly down, left, left and slightly up, up-left, up and slightly left.

        RULES:
        - Match the photo: same markings, colors, ears, eyes and body shape in every frame.
        - Same size and same ground line in every frame. In rows 10 and 11 only the head moves.
        - Keep the whole pet inside its own cell, with empty space around it.
        - No text, grid lines, shadows, scenery or extra objects.
        """
    }

    static func link(_ prompt: String) -> URL { URL(string: DesktopApp.chatGPT.link!(prompt))! }
}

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
    let current: String

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.page {
                case .start: start
                case .have: have
                case .make: make
                case .website: website
                case .ready: ready
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if model.page != .start {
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
                choice("cat", "Keep \(current) for now", "You can do this later: right-click, then Pet") { actions.close() }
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
                Button("Use \(e.name)") { actions.usePet(e); actions.close() }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction).padding(.top, 8)
            }
            .padding(24)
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

    func show(_ model: WelcomeModel? = nil, current: String, usePet: @escaping (PetShelf.Entry?) -> Void) {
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
