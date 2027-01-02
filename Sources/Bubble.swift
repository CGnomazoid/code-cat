import AppKit
import SwiftUI

@MainActor @Observable
final class BubbleText {
    var answer = ""
    var problem: String?
    var busy = false
    /// Things to click under what she says.
    struct Offer { let title: String; var stays = false; let act: () -> Void }
    var offers: [Offer] = []
    /// Something she'll remember from what was just said, with a way to take it back. See Memories.swift.
    struct Noted { let text: String; let undo: () -> Void }
    var noted: Noted?
    /// She's waiting for a yes or no before doing something. Shown in place of her answer, with real buttons.
    struct Question { let title: String; var command: String?; var about = ""; let yes: String; let answer: (Bool) -> Void }
    var question: Question?
    /// Talking to the pet herself: what was said before, what was just asked, and the saved chats to pick from.
    var isPetChat = false
    var past: [PetChat.Turn] = []
    var asked: PetChat.Turn?
    var chatID: UUID?
    var saved: [PetChat] = []
    @ObservationIgnored var newChat: () -> Void = {}
    @ObservationIgnored var openChat: (UUID) -> Void = { _ in }
    @ObservationIgnored var deleteChat: (UUID) -> Void = { _ in }
    @ObservationIgnored var deleteChats: () -> Void = {}
    var toCopy: String { answer.isEmpty ? past.last?.answer ?? "" : answer }
    /// The side of the bubble she's on, and how far along it her head is.
    var side = Edge.bottom
    var at = 171.0
    /// The tallest the words may get before they scroll, so the bubble stays clear of her text box near the screen's edge.
    var room: CGFloat = 300
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var resized: (CGSize) -> Void = { _ in }
}

struct BubbleView: View {
    static let width = 310.0
    static let margin = 18.0 // room for the tail and the shadow
    let model: BubbleText
    @State private var height: CGFloat = 20
    @State private var copied = false
    @State private var scroll = ScrollPosition(edge: .bottom)
    @Environment(\.colorScheme) private var scheme

    private var words: AttributedString {
        if let p = model.problem { return AttributedString(p) }
        return BubbleMarkdown.render(model.answer)
    }

    var body: some View {
        let look = BubblePaint.shared.style.look(dark: scheme == .dark)
        VStack(alignment: .leading, spacing: 8) {
            let thinking = model.busy && model.answer.isEmpty, talk = !model.past.isEmpty || model.asked != nil
            if let q = model.question {
                QuestionView(question: q, look: look)
            } else if thinking && !talk {
                PixelDots().frame(height: 20, alignment: .bottom).accessibilityLabel("Thinking")
            } else {
                ScrollView {
                    conversation(look, thinking: thinking)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(model.past.isEmpty ? .top : .bottom) // a first answer reads from its start; later ones follow along
                .scrollPosition($scroll)
                .onChange(of: model.past.count) { scroll.scrollTo(edge: .bottom) }
                .id(model.chatID)
                .frame(height: min(max((height / 2).rounded(.up) * 2, 18), (min(300, model.room) / 2).rounded(.down) * 2)) // even, to fit the art's squares
            }
            if let n = model.noted, model.question == nil {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "bookmark.fill").accessibilityHidden(true)
                    Text("I'll remember: \(n.text)").fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Button("Undo") { model.noted = nil; n.undo() }.buttonStyle(.plain).underline().accessibilityLabel("Undo remembering this")
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.color(look.softInk))
            }
            HStack(spacing: 14) {
                ForEach(Array(model.offers.enumerated()), id: \.offset) { _, o in
                    Button(o.title) { if !o.stays { model.close() }; o.act() }.labelStyle(.titleOnly).underline()
                }
                if model.isPetChat, model.question == nil { chatButtons }
                Spacer()
                if !model.busy, model.question == nil, model.problem == nil, !model.toCopy.isEmpty {
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.toCopy, forType: .string)
                        copied = true
                        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                    }
                }
                if model.question == nil { Button(model.busy ? "Stop" : "Close", systemImage: "xmark") { model.close() } }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(Palette.color(look.softInk))
            .frame(height: model.question == nil ? 14 : 0)
        }
        .padding(.init(top: 14, leading: 16, bottom: 12, trailing: 16))
        .frame(width: Self.width)
        .padding(Self.margin)
        .background {
            GeometryReader { g in
                BubbleArtView(kind: .speech(CGRect(origin: .zero, size: g.size).insetBy(dx: Self.margin, dy: Self.margin), side: model.side, at: model.at))
            }
        }
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.resized($0) }
    }

    private func conversation(_ look: BubbleArt.Look, thinking: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.past.isEmpty { PastTurns(turns: model.past, ink: look.ink, softInk: look.softInk).equatable() }
            if let a = model.asked { Asked(turn: a, ink: look.softInk) }
            if thinking {
                PixelDots().frame(height: 20, alignment: .bottom).accessibilityLabel("Thinking")
            } else if model.problem != nil || !model.answer.isEmpty {
                Text(words)
                    .font(.system(size: 13.5, design: .rounded))
                    .foregroundStyle(Palette.color(model.problem == nil ? look.ink : look.warning))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var chatButtons: some View {
        Button("New Chat", systemImage: "plus.bubble") { model.newChat() }.help("New chat (or type /new)")
        if !model.saved.isEmpty {
            Menu("Past Chats", systemImage: "clock.arrow.circlepath") {
                ForEach(model.saved) { c in
                    Toggle(isOn: Binding(get: { c.id == model.chatID }, set: { _ in model.openChat(c.id) })) {
                        Text(c.title)
                        Text("\(c.pet), \(c.date.formatted(.relative(presentation: .named)))")
                    }
                }
                Divider()
                if let id = model.chatID, model.saved.contains(where: { $0.id == id }) { Button("Delete This Chat") { model.deleteChat(id) } }
                Button("Delete All Chats…") { model.deleteChats() }
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Past chats")
        }
    }
}

/// What she wants to do, and a yes or no. A command sits in a box of its own, like a Terminal window, so it can't be taken for her words.
private struct QuestionView: View {
    let question: BubbleText.Question, look: BubbleArt.Look
    var body: some View {
        let ink = Palette.color(look.ink)
        VStack(alignment: .leading, spacing: 10) {
            Text(question.title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
            if let c = question.command {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Terminal command", systemImage: "terminal")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(verbatim: c)
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.09, green: 0.09, blue: 0.11), in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.22)) }
            }
            if !question.about.isEmpty {
                Text(question.about)
                    .font(.system(size: 12.5, design: .rounded))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                button("Not Now", filled: false) { question.answer(false) }
                button(question.yes, filled: true) { question.answer(true) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func button(_ title: String, filled: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.color(filled ? look.fill[look.fill.count / 2] : look.ink))
                .frame(maxWidth: .infinity, minHeight: 30)
                .background { if filled { Capsule().fill(Palette.color(look.ink)) } else { Capsule().fill(Palette.color(look.ink).opacity(0.16)) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Something you said, on the right and quieter than her words.
private struct Asked: View {
    let turn: PetChat.Turn, ink: UInt32
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if turn.picture { Image(systemName: "photo").accessibilityLabel("With a picture") }
            Text(turn.asked).textSelection(.enabled)
        }
        .font(.system(size: 12.5, weight: .medium, design: .rounded))
        .foregroundStyle(Palette.color(ink))
        .padding(.leading, 36)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// The conversation so far. Equatable, so it isn't drawn again for every word of a new answer.
private struct PastTurns: View, Equatable {
    let turns: [PetChat.Turn], ink: UInt32, softInk: UInt32
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(turns.enumerated()), id: \.offset) { _, t in
                Asked(turn: t, ink: softInk)
                Text(BubbleMarkdown.render(t.answer))
                    .font(.system(size: 13.5, design: .rounded))
                    .foregroundStyle(Palette.color(ink))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Her speech bubble: a small window that stays with her but never takes the keyboard.
@MainActor
final class Bubble {
    let model = BubbleText()
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: BubbleView.width + 2 * BubbleView.margin, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private(set) var isOpen = false

    init() {
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // the art has its own
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.title = "Code Cat answer"
        let host = NSHostingView(rootView: BubbleView(model: model))
        host.sizingOptions = []
        panel.contentView = host
        model.resized = { [weak self] s in
            guard let self, s.height > 0 else { return }
            // Grow upward from her head.
            self.panel.setFrame(NSRect(x: self.panel.frame.minX, y: self.panel.frame.minY, width: s.width, height: s.height), display: true)
        }
    }

    func open() { isOpen = true; panel.orderFrontRegardless() }
    func close() { isOpen = false; panel.orderOut(nil) }

    /// Above her head, or beside her when there's no room. The tail points at her.
    /// `avoid` is her text box, in screen points, which the bubble never covers.
    func place(feet: CGPoint, cat: CGSize, in area: NSRect, avoid: CGRect? = nil) {
        guard isOpen else { return }
        // `box` is the bubble without its tail and shadow.
        var box = panel.frame.insetBy(dx: BubbleView.margin, dy: BubbleView.margin)
        let s = box.size
        var side = Edge.bottom
        var room: CGFloat = 300
        box.origin = CGPoint(x: feet.x - s.width / 2, y: feet.y + cat.height * 0.94 + 2)
        if box.maxY > area.maxY {
            let away = cat.width * 0.45 + 10, right = feet.x + away
            side = right + s.width < area.maxX ? .leading : .trailing
            box.origin.x = side == .leading ? right : feet.x - away - s.width
            box.origin.y = min(area.maxY - s.height - 8, feet.y + cat.height * 0.4)
            // Beside her near the top of the screen: stay above the text box, and scroll sooner if there isn't room.
            if let bar = avoid, box.maxX > bar.minX, box.minX < bar.maxX {
                let floor = bar.maxY + 6, chrome: CGFloat = 48 // padding, buttons and the gap between them
                room = max(60, area.maxY - 8 - floor - chrome)
                box.origin.y = max(box.minY, floor)
            }
        }
        if abs(model.room - room) > 1 { model.room = room }
        box.origin.x = min(max(box.minX, area.minX + 8), area.maxX - s.width - 8).rounded() // whole points keep the art's squares sharp
        box.origin.y = max(box.minY, area.minY + 8).rounded()

        // From the window's top left, clear of the rounded corners.
        let end = 26.0
        let at = side == .bottom ? min(max(feet.x - box.minX, end), s.width - end) : min(max(box.maxY - feet.y - cat.height * 0.66, end), s.height - end)
        let snapped = ((at + BubbleView.margin) / BubbleArt.cell).rounded() * BubbleArt.cell
        if model.side != side { model.side = side }
        if model.at != snapped { model.at = snapped }
        let p = CGPoint(x: box.minX - BubbleView.margin, y: box.minY - BubbleView.margin)
        if p != panel.frame.origin { panel.setFrameOrigin(p) }
    }
}

/// What answers look like in the bubble: headings as bold lines, lists with real bullets, code in monospace,
/// and bold, italics and links inside lines. Models write Markdown, and the raw marks looked like noise.
enum BubbleMarkdown {
    static func render(_ s: String) -> AttributedString {
        var parts: [AttributedString] = []
        var code = false
        for line in s.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") { code.toggle(); continue }
            if code {
                var a = AttributedString(line)
                a.inlinePresentationIntent = .code
                parts.append(a)
            } else if t.count >= 3, t.allSatisfy({ "-*_".contains($0) }) {
                continue // a dividing line
            } else if let h = t.firstMatch(of: #/^#{1,6}\s+(.+)$/#) {
                var a = inline(String(h.1))
                a.inlinePresentationIntent = .stronglyEmphasized
                parts.append(a)
            } else if let b = line.firstMatch(of: #/^(\s*)[-*+]\s+(.+)$/#) {
                parts.append(AttributedString(String(repeating: "  ", count: b.1.count / 2) + "• ") + inline(String(b.2)))
            } else {
                parts.append(inline(line))
            }
        }
        // No more than one empty line in a row.
        var out = AttributedString(), blank = false
        for (i, p) in parts.enumerated() {
            let empty = p.characters.allSatisfy(\.isWhitespace)
            if empty, blank { continue }
            blank = empty
            if i > 0 { out += AttributedString("\n") }
            out += p
        }
        return out
    }

    private static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
