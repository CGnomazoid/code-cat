import AppKit
import FoundationModels
import IOKit.ps
import SwiftUI

/// Little thoughts she has now and then, written by the model built into the Mac. Nothing leaves the Mac.
/// It's told her name, the time of day and the names of open apps, never what's in them.
enum Thoughts {
    /// An experiment: only in builds with the Dev tab for now.
    static var isOffered: Bool { Dev.build != nil }

    static func isReady() -> Bool { SystemLanguageModel.default.isAvailable }
    static let blank = "Nope. Nothing in here right now."

    static func isPluggedIn() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return true }
        return type as String == kIOPSACPowerValue
    }

    private static let tone = ["That arrow moves like prey.", "I sat on nothing. It worked.", "An hour of typing. Not one treat.", "If I stare long enough, dinner happens.",
                               "I had a plan. Then a nap.", "My tail did that. I'm just as surprised.", "I guard this corner. Nobody asked.", "That window closed. I didn't even touch it.",
                               "I'd help, but I'm very comfortable.", "Is it still today?", "They smiled at the screen. Probably at me.", "My paws are excellent. Just checking.", "Somewhere, a box is empty without me."]
    /// %@ is the app in front.
    private static let subjects = ["a wrong guess about what %@ is for", "why the person keeps looking at %@ instead", "one thing to change about %@", "how %@ compares to a nap",
                                   "a nap, just had or coming up", "the mouse pointer going past", "being fond of the person without admitting it", "dinner and how far away it is",
                                   "looking very good today", "what to do at this time of day", "a small grand plan", "sitting in this corner all day", "a noise that may not have happened",
                                   "a tail, paw or whisker acting on its own", "how hard the person is working", "having this many apps open: %@@"]
    /// The model leans on these until every thought is the same.
    private static let worn = ["glow", "sunbeam", "sunlight", "dust", "shadow", "warm", "shine", "hum"]

    static func isGood(_ s: String, not recent: [String]) -> Bool {
        let low = s.lowercased(), n = s.split(separator: " ").count
        return (3...14).contains(n) && s.count < 90 && !s.contains("\n") && !worn.contains { low.contains($0) }
            && !tone.contains { $0.lowercased() == low } && !recent.contains { $0.lowercased() == low }
            && !["as an ai", "i can't", "i cannot", "sorry"].contains { low.contains($0) }
    }

    /// One thought, or nothing if the model has none worth showing.
    static func think(name: String, isCat: Bool, front: String?, open: [String], hour: Int, recent: [String]) async -> String? {
        guard isReady() else { return nil }
        let time = switch hour { case 5..<9: "early morning"; case 9..<12: "morning"; case 12..<17: "afternoon"; case 17..<22: "evening"; default: "late at night" }
        for _ in 0..<3 {
            guard !Task.isCancelled else { return nil }
            let rules = """
            You write tiny thought bubbles for \(name), \(isCat ? "a small striped cat" : "a small pet") who lives on top of someone's computer screen. \(name) is curious, a little vain, easily distracted and secretly very fond of the person, and understands computers only the way an animal would.
            Write one complete thought in \(name)'s own voice, 4 to 10 words, in natural everyday English that makes sense by itself. Dry, warm humor, like a deadpan friend. One clear idea about the subject you are given, said plainly. Never mean, never advice, no offers to help. No quotation marks, emoji or names of the pet. Do not describe light, sun, glow, dust, shadows or warmth.
            Examples of the tone, not to be reused:
            \(tone.shuffled().prefix(4).map { "- " + $0 }.joined(separator: "\n"))
            """
            let subject = subjects.filter { front != nil || !$0.contains("%@") }.randomElement()!
                .replacingOccurrences(of: "%@@", with: open.shuffled().prefix(4).joined(separator: ", ")).replacingOccurrences(of: "%@", with: front ?? "")
            let ask = "It's \(time)\(front.map { ", and the person has \($0) open" } ?? ""). The thought is about \(subject)."
            guard let r = try? await LanguageModelSession(instructions: rules).respond(to: ask, options: GenerationOptions(temperature: 0.9, maximumResponseTokens: 40)) else { continue }
            let s = r.content.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”-• \n"))
            if isGood(s, not: recent) { return s }
        }
        return nil
    }
}

/// A small thought bubble by her head. Clicks go through it, and it leaves by itself.
@MainActor
final class ThoughtBubble {
    enum Side { case above, left, right }
    @MainActor @Observable final class Model { var text = ""; var side = Side.above; var shift = 0.0; var shown = false }
    let model = Model()
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 110), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private(set) var until = 0.0
    var isOpen: Bool { until > 0 }

    init() {
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.title = "Code Cat thought"
        let host = NSHostingView(rootView: ThoughtView(model: model))
        host.sizingOptions = []
        panel.contentView = host
    }

    func open(_ text: String, until: Double) {
        model.text = text
        self.until = until
        panel.orderFrontRegardless()
        model.shown = true
    }

    func close() {
        guard isOpen else { return }
        until = 0
        model.shown = false
        Task { try? await Task.sleep(for: .milliseconds(350)); if !isOpen { panel.orderOut(nil) } }
    }

    /// `head` is where her head is on the screen. The smallest dot nearly touches it.
    func place(head: CGRect, in area: NSRect) {
        guard isOpen else { return }
        let s = panel.frame.size, gap = 2 - ThoughtView.margin
        var p = CGPoint(x: head.midX - s.width / 2, y: head.maxY + gap)
        if p.y + s.height <= area.maxY {
            model.side = .above
            p.x = min(max(p.x, area.minX), area.maxX - s.width)
            model.shift = min(max(head.midX - p.x - s.width / 2, -70), 70) // the dots stay over her head at the screen's edge
        } else {
            model.side = head.maxX + gap + s.width <= area.maxX ? .right : .left
            p = CGPoint(x: model.side == .right ? head.maxX + gap : head.minX - gap - s.width, y: min(head.midY + 9 - s.height / 2, area.maxY - s.height))
        }
        if hypot(p.x - panel.frame.minX, p.y - panel.frame.minY) > 0.5 { panel.setFrameOrigin(p) }
    }
}

struct ThoughtView: View {
    static let margin = 6.0 // room for the shadow
    let model: ThoughtBubble.Model
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let words = Text(model.text)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: 200)
            .background(puff, in: .rect(cornerRadius: 21, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(.primary.opacity(0.18)) }
            .fixedSize(horizontal: false, vertical: true)
        Group {
            switch model.side {
            case .above: VStack(spacing: 3) { words; dot(10).offset(x: model.shift); dot(6).offset(x: model.shift) }.frame(maxHeight: .infinity, alignment: .bottom)
            case .right: HStack(spacing: 3) { dot(6).offset(y: 9); dot(10).offset(y: 4); words }.frame(maxWidth: .infinity, alignment: .leading)
            case .left: HStack(spacing: 3) { words; dot(10).offset(y: 4); dot(6).offset(y: 9) }.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(Self.margin)
        .frame(width: 260, height: 110)
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: 4, y: 2)
        .scaleEffect(model.shown || still ? 1 : 0.8, anchor: model.side == .above ? .bottom : model.side == .right ? .leading : .trailing)
        .opacity(model.shown ? 1 : 0)
        .animation(still ? .easeOut(duration: 0.2) : .spring(duration: 0.3, bounce: 0.3), value: model.shown)
    }

    private var puff: Color { Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.24, alpha: 1) : .white }) }
    private func dot(_ size: CGFloat) -> some View { Circle().fill(puff).strokeBorder(.primary.opacity(0.18)).frame(width: size, height: size) }
}

extension Pet {
    /// Not while you're talking to her or on a call, not when you're away, and never on battery.
    var mayThink: Bool {
        canShowThought && (phoneFor == nil || phoneFor?.isMusic == true) && secondsAway() < 120 && !ProcessInfo.processInfo.isLowPowerModeEnabled && pluggedIn()
    }
    private var canShowThought: Bool {
        Thoughts.isOffered && store.bool(forKey: "thoughts") && !hidden && home == nil && bar.mode != .compose && !bubble.isOpen && !carried && run == nil && !dozing
    }

    var headOnScreen: CGRect {
        let h = sprites.head, s = catSize
        return CGRect(x: feet.x - s.width / 2 + h.minX * s.width, y: feet.y + h.minY * s.height, width: h.width * s.width, height: h.height * s.height)
    }

    /// Whether her menu offers "Any Thoughts?".
    var canAskForThought: Bool {
        Thoughts.isOffered && Thoughts.isReady() && store.bool(forKey: "thoughts") && !hidden && home == nil && bar.mode != .compose && !bubble.isOpen
    }

    func updateThought(_ t: Double) {
        if thought.isOpen {
            if t > thought.until || !canShowThought { thought.close() } else { thought.place(head: headOnScreen, in: screenArea) }
        }
        if nextThought == 0 { nextThought = t + .random(in: 120...300) } // not the moment she opens
        guard t >= nextThought else { return }
        nextThought = t + .random(in: 480...1200) // every 8 to 20 minutes
        if mayThink { think() }
    }

    /// `anyway` is when you ask for one: it works on battery and during calls too, and always gets an answer.
    func think(anyway: Bool = false) {
        guard !thinking else { return }
        thinking = true
        if anyway, dozing { wake() }
        let mine = Bundle.main.bundleIdentifier
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != mine }.compactMap(\.localizedName)
        let front = NSWorkspace.shared.frontmostApplication.flatMap { $0.bundleIdentifier == mine ? nil : $0.localizedName }
        Task {
            let made = await onThink(sprites.name, store.string(forKey: "pet") == nil, front, open, recentThoughts)
            let s = made ?? (anyway ? Thoughts.blank : nil)
            thinking = false
            guard let s, anyway ? canShowThought : mayThink else { return }
            recentThoughts = Array((recentThoughts + [s]).suffix(30))
            thought.open(s, until: now + 4 + Double(s.count) * 0.07)
            thought.place(head: headOnScreen, in: screenArea)
        }
    }
}
