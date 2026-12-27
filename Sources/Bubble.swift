import AppKit
import SwiftUI

@MainActor @Observable
final class BubbleText {
    var answer = ""
    var problem: String?
    var busy = false
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var resized: (CGSize) -> Void = { _ in }
}

struct BubbleView: View {
    let model: BubbleText
    @State private var height: CGFloat = 20
    @State private var copied = false

    private var words: AttributedString {
        if let p = model.problem { return AttributedString(p) }
        return (try? AttributedString(markdown: model.answer, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(model.answer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.busy && model.answer.isEmpty {
                ProgressView().controlSize(.small).frame(height: 20).accessibilityLabel("Thinking")
            } else {
                ScrollView {
                    Text(words)
                        .font(.system(size: 13.5))
                        .foregroundStyle(model.problem == nil ? .white : Color(red: 1, green: 0.72, blue: 0.64))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(max(height, 18), 300))
            }
            HStack(spacing: 14) {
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
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.65))
        }
        .padding(.init(top: 12, leading: 14, bottom: 10, trailing: 14))
        .frame(width: 310)
        .background(Color(white: 0.19).opacity(0.97), in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.16)) }
        .environment(\.colorScheme, .dark)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.resized($0) }
    }
}

/// Her speech bubble: a small window that stays with her but never takes the keyboard.
@MainActor
final class Bubble {
    let model = BubbleText()
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 310, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private(set) var isOpen = false

    init() {
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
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

    /// Above her head, or beside her when there's no room.
    func place(feet: CGPoint, cat: CGSize, in area: NSRect) {
        guard isOpen else { return }
        let s = panel.frame.size
        var p = CGPoint(x: feet.x - s.width / 2, y: feet.y + cat.height + 2)
        if p.y + s.height > area.maxY {
            let right = feet.x + cat.width * 0.55
            p.x = right + s.width < area.maxX ? right : feet.x - cat.width * 0.55 - s.width
            p.y = area.maxY - s.height - 8
            p.y = min(p.y, feet.y + cat.height * 0.4)
        }
        p.x = min(max(p.x, area.minX + 8), area.maxX - s.width - 8)
        p.y = max(p.y, area.minY + 8)
        if hypot(p.x - panel.frame.minX, p.y - panel.frame.minY) > 0.5 { panel.setFrameOrigin(p) }
    }
}
