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
    @Environment(\.colorScheme) private var scheme

    private var words: AttributedString {
        if let p = model.problem { return AttributedString(p) }
        return BubbleMarkdown.render(model.answer)
    }

    var body: some View {
        let look = BubblePaint.shared.style.look(dark: scheme == .dark)
        VStack(alignment: .leading, spacing: 8) {
            if model.busy && model.answer.isEmpty {
                PixelDots().frame(height: 20, alignment: .bottom).accessibilityLabel("Thinking")
            } else {
                ScrollView {
                    Text(words)
                        .font(.system(size: 13.5, design: .rounded))
                        .foregroundStyle(Palette.color(model.problem == nil ? look.ink : look.warning))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(max((height / 2).rounded(.up) * 2, 18), (min(300, model.room) / 2).rounded(.down) * 2)) // even, to fit the art's squares
            }
            HStack(spacing: 14) {
                ForEach(Array(model.offers.enumerated()), id: \.offset) { _, o in
                    Button(o.title) { if !o.stays { model.close() }; o.act() }.labelStyle(.titleOnly).underline()
                }
                Spacer()
                if !model.busy, model.problem == nil {
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.answer, forType: .string)
                        copied = true
                        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                    }
                }
                Button(model.busy ? "Stop" : "Close", systemImage: "xmark") { model.close() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(Palette.color(look.softInk))
            .frame(height: 14)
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
