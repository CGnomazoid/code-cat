import AppKit
import FoundationModels
import IOKit.ps
import SwiftUI

/// Little thoughts she has now and then. Some are written by the model built into the Mac, some by hand (`ThoughtLines`). Nothing leaves the Mac.
/// The model is told the name of the app in front and what it's for, never what's in it.
enum Thoughts {
    /// An experiment: only in builds with the Dev tab for now.
    static var isOffered: Bool { Dev.build != nil }

    static func isReady() -> Bool { SystemLanguageModel.default.isAvailable }
    static let blank = "Nope. Nothing in here right now."

    static func isPluggedIn() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return true }
        return type as String == kIOPSACPowerValue
    }

    /// One kind of joke. The model is small: it does well with one sentence of instructions and a few answered examples, and badly with a page of rules.
    struct Joke {
        let role: String, examples: [(String, String)]
    }
    static let aboutMe = Joke(role: "A vain little PET is sure that whatever the person does on the computer is secretly for the PET. Say what the PET thinks, in one plain sentence.", examples: [
        ("Maps, for finding places.", "They're looking up the fastest way to my food bowl."),
        ("Photo Booth, for taking pictures.", "They're practicing for when they take a picture of me."),
        ("Numbers, for spreadsheets.", "They're adding up how many treats they owe me."),
        ("Slack, for messages from work.", "They're telling everyone at work what I did this morning."),
        ("Weather, for the forecast.", "They're checking whether it's a good day for my nap. It is."),
        ("Pages, for writing.", "They're writing my life story. I hope they skip the vacuum part."),
        ("Contacts, for phone numbers.", "They have a long list of people who should meet me.")])
    static let credit = Joke(role: "A deadpan little PET believes it is the boss of the person at the computer, and takes credit for their work. Say what the PET thinks, in one plain sentence.", examples: [
        ("Maps, for finding places.", "They found the place in Maps. I sat nearby, so it was teamwork."),
        ("Photo Booth, for taking pictures.", "They take the pictures. I do the hard part, which is my face."),
        ("Numbers, for spreadsheets.", "I let them do the numbers. I handle the naps."),
        ("Slack, for messages from work.", "They answer the messages. I decide when they stop."),
        ("Pages, for writing.", "They wrote a whole page. I'll check it by sitting on it."),
        ("Weather, for the forecast.", "I told them it would rain. I told them by hiding.")])
    static let excuse = Joke(role: "You are a proud, deadpan little PET with an excuse for everything. Say what you think about what just happened, in one or two short, plain sentences.", examples: [
        ("You knocked a cup off the table.", "The cup was too close to the edge. I finished the job."),
        ("You slept all day.", "I slept all day. Somebody has to."),
        ("You stared at a wall.", "I stared at the wall for an hour. It looked away first."),
        ("You ran around for no reason.", "I ran across the room. It seemed important at the time."),
        ("Dinner is late.", "Dinner is four minutes late. I'm being very brave about it."),
        ("You fell off the couch.", "I meant to fall off the couch. The floor needed checking.")])
    /// What happened, and a word the thought has to have, or nobody could tell what it's about.
    static let happenings = [("You sat on the keyboard.", "keyboard"), ("You heard a noise in the kitchen.", "kitchen"), ("You saw a bird outside.", "bird"), ("You saw yourself in a mirror.", "mirror"), ("You sat in a box that is too small.", "box"), ("You woke up from a nap.", "nap"),
                             ("Your food bowl is half empty.", "bowl"), ("You hid under the bed.", "bed"), ("You saw the vacuum cleaner.", "vacuum"), ("You asked to go through a door, then back again.", "door"), ("You stole a sock.", "sock"), ("You sneezed.", "sneeze"),
                             ("You sat on a clean shirt.", "shirt"), ("You got a treat and asked for another.", "treat"), ("You sat in a chair that was still taken.", "chair")]
    static let catHappenings = [("You chased your own tail.", "tail"), ("You climbed the curtains.", "curtain"), ("You missed a jump.", "jump"), ("You brought them a toy mouse.", "mouse")]

    /// Words the model leans on until every thought is the same, and words that don't belong in a sweet little joke.
    private static let worn = ["glow", "glows", "glowing", "glowed", "shadows", "lights", "blinking", "blinks", "staring", "sunbeam", "sunlight", "dust", "shadow", "warm", "shine", "shiny", "hum", "humming", "hums", "flicker", "flickers", "whisper", "whispering", "silence", "void", "digital", "symphony", "masterpiece", "ritual", "secret", "secrets", "secretly",
                               "stare", "stares", "spotlight", "star", "rectangle", "blink", "blinked", "human", "humans", "person", "owner", "user", "vain", "deadpan",
                               "chew", "cord", "cords", "cable", "cables", "wire", "wires", "crash", "delete", "deleted", "destroy", "kill", "die", "dead", "blood", "hate", "stupid", "dumb", "ugly", "fat", "mistakes", "sorry", "you", "your", "should", "litter", "medical", "emergency", "spy", "spying", "whispered", "ignoring", "ignore", "ignored"]
    /// Fine now and then, but the model would say them every time.
    private static let habits = ["approve", "nudge", "guided", "perfect", "amazing", "praise", "throne", "obviously", "attention", "strateg", "favorite", "special", "inspect", "investigat", "research", "delicate", "typed"]
    private static let catOnly = ["purr", "meow", "whisker", "paw", "fur", "claw", "pounce", "feline", "kitten", "cat"]
    private static let small: Set<String> = ["they're", "they", "their", "them", "that", "this", "it's", "i'm", "i'll", "i've", "with", "from", "just", "have", "about", "what", "when", "into", "were", "was", "the", "and", "for", "all", "how", "not", "but", "his", "her", "out", "can"]

    private static func words(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }
    /// Whether two thoughts are the same joke in other words.
    static func isNear(_ a: String, _ b: String) -> Bool {
        let x = Set(words(a).filter { $0.count > 2 && !small.contains($0) }.map { $0.prefix(5) }), y = Set(words(b).filter { $0.count > 2 && !small.contains($0) }.map { $0.prefix(5) })
        let both = x.intersection(y).count
        return a.lowercased() == b.lowercased() || both >= 2 && Double(both) >= 0.6 * Double(min(x.count, y.count))
    }

    /// The model likes a dash and an afterthought. A full stop is drier.
    static func tidy(_ s: String) -> String {
        let parts = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”-• \n")).replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: " — ", with: "—").replacingOccurrences(of: " – ", with: "—").split(separator: "—")
        return parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: ". ")
    }

    /// For what the model writes: whole sentences, about the pet, with an idea in them, and not one she's just had.
    static func isGood(_ s: String, not recent: [String], isCat: Bool = true) -> Bool {
        let low = s.lowercased()
        let w = words(s), sentences = s.split { ".!?".contains($0) }.map { words(String($0)) }.filter { !$0.isEmpty }
        return (5...14).contains(w.count) && s.count < 90 && !s.contains("\n") && s.last.map { ".!?".contains($0) } == true
            && sentences.count <= 3 && sentences.contains { $0.count >= 4 }
            && !Set(w).isDisjoint(with: ["i", "me", "my", "mine", "i'm", "i'll", "i've", "i'd"])
            && Set(w).isDisjoint(with: worn) && !["the cat", "the pet", "house cat", "as an ai", "i can't help"].contains { low.contains($0) }
            && !habits.contains { h in low.contains(h) && recent.suffix(8).contains { $0.lowercased().contains(h) } }
            && (isCat || !w.contains { one in catOnly.contains { one.hasPrefix($0) } })
            && !(aboutMe.examples + credit.examples + excuse.examples).contains { isNear($0.1, s) }
            && !recent.contains { isNear($0, s) }
    }

    private static func ask(_ joke: Joke, _ about: String, isCat: Bool, temperature: Double) async -> String? {
        func text(_ s: String) -> [Transcript.Segment] { [.text(.init(content: s))] }
        var past: [Transcript.Entry] = [.instructions(.init(segments: text(joke.role.replacingOccurrences(of: "PET", with: isCat ? "cat" : "pet")), toolDefinitions: []))]
        for (q, a) in joke.examples.shuffled().prefix(4) {
            past.append(.prompt(.init(segments: text(q))))
            past.append(.response(.init(assetIDs: [], segments: text(a))))
        }
        let r = try? await LanguageModelSession(transcript: Transcript(entries: past)).respond(to: about, options: GenerationOptions(temperature: temperature, maximumResponseTokens: 40))
        return r.map { tidy($0.content) }
    }

    /// The first good one of a few tries, or nothing. Each try takes about half a second.
    /// (Having the model choose the best of several was tried: it did worse than picking blindly.)
    static func write(_ app: AppInFront?, isCat: Bool, recent: [String]) async -> String? {
        let happened = (happenings + (isCat ? catHappenings : [])).randomElement()!
        let mine = Bool.random()
        for i in 0..<4 {
            guard !Task.isCancelled else { return nil }
            var s: String? = if let app, let kind = app.kind {
                await ask((i % 2 == 0) == mine ? aboutMe : credit, "\(app.name), \(kind.use).", isCat: isCat, temperature: 0.8)
            } else {
                await ask(excuse, happened.0, isCat: isCat, temperature: 0.8)
            }
            if app == nil, s?.lowercased().contains(happened.1) != true { s = nil }
            if let s, isGood(s, not: recent, isCat: isCat) { return s }
        }
        return nil
    }

    /// A line written by hand that fits, and that she hasn't had lately.
    static func line(from lines: [String], app: AppInFront?, hours: Int = 0, recent: [String]) -> String? {
        lines.compactMap { ThoughtLines.fill($0, app: app?.name, hours: hours) }.filter { !recent.contains($0) }.randomElement()
    }

    /// One thought. About 2 in 3 are about what's happening, given as one fact; the rest are only about being a pet.
    static func think(isCat: Bool, app: AppInFront?, facts: [Attention.Fact], recent: [String]) async -> String? {
        guard isReady() else { return nil }
        let own = ThoughtLines.pet + (isCat ? ThoughtLines.cat : [])
        if Int.random(in: 0..<3) > 0 {
            if let f = facts.randomElement(), Double.random(in: 0..<1) < 0.5 {
                var hours = 0
                if case .long(let h) = f { hours = h }
                if let s = line(from: ThoughtLines.about(f), app: app, hours: hours, recent: recent) { return s }
            }
            if let app {
                if app.kind != nil, Double.random(in: 0..<1) < 0.65, let s = await inTime({ await write(app, isCat: isCat, recent: recent) }) { return s }
                if let s = line(from: app.kind.map { ThoughtLines.about($0) + ThoughtLines.anyApp.shuffled().prefix(1) } ?? ThoughtLines.anyApp + ThoughtLines.strangeApp, app: app, recent: recent) { return s }
            }
        }
        if Bool.random(), let s = await inTime({ await write(nil, isCat: isCat, recent: recent) }) { return s }
        return line(from: own, app: nil, recent: recent) ?? own.randomElement()
    }

    /// Gives up on the model after 2.7 seconds, so asking for a thought never leaves you waiting.
    @MainActor private static func inTime(_ work: @escaping () async -> String?) async -> String? {
        await withCheckedContinuation { done in
            var over = false
            func finish(_ s: String?) { if !over { over = true; done.resume(returning: s) } }
            let job = Task { finish(await work()) }
            Task { try? await Task.sleep(for: .seconds(2.7)); job.cancel(); finish(nil) }
        }
    }
}

/// A small thought bubble by her head. Clicks go through it, and it leaves by itself.
@MainActor
final class ThoughtBubble {
    enum Side { case above, left, right }
    @MainActor @Observable final class Model { var text = ""; var side = Side.above; var shift = 0.0; var shown = false }
    let model = Model()
    let panel = NSPanel(contentRect: NSRect(origin: .zero, size: ThoughtView.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
        p = CGPoint(x: p.x.rounded(), y: p.y.rounded()) // so the art's squares stay sharp
        if p != panel.frame.origin { panel.setFrameOrigin(p) }
    }
}

struct ThoughtView: View {
    static let margin = 6.0 // room for the shadow
    static let size = CGSize(width: 264, height: 142) // four lines of text, and the dots
    private static let dots = 28.0 // from the cloud to the end of the smaller dot
    let model: ThoughtBubble.Model
    @Environment(\.accessibilityReduceMotion) private var still

    private var headSide: Edge { switch model.side { case .above: .bottom; case .right: .leading; case .left: .trailing } }

    var body: some View {
        Text(model.text)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(BubbleArt.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 13)
            .frame(maxWidth: 206)
            .fixedSize(horizontal: false, vertical: true)
            .anchorPreference(key: Cloud.self, value: .bounds) { $0 }
            .padding(Edge.Set(headSide), Self.dots)
            .padding(Self.margin)
            .frame(width: Self.size.width, height: Self.size.height, alignment: model.side == .above ? .bottom : model.side == .right ? .leading : .trailing)
            .backgroundPreferenceValue(Cloud.self) { cloud in
                GeometryReader { g in
                    if let r = cloud.map({ g[$0] }) {
                        BubbleArtView(kind: .thought(r, side: headSide, at: model.side == .above ? r.midX + model.shift : r.midY + 9))
                    }
                }
            }
            .compositingGroup()
            .scaleEffect(model.shown || still ? 1 : 0.8, anchor: model.side == .above ? .bottom : model.side == .right ? .leading : .trailing)
            .opacity(model.shown ? 1 : 0)
            .animation(still ? .easeOut(duration: 0.2) : .spring(duration: 0.3, bounce: 0.3), value: model.shown)
    }

    private struct Cloud: PreferenceKey {
        static var defaultValue: Anchor<CGRect>? { nil }
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
    }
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

    /// Which app is in front, told by macOS with no permission. Code Cat itself doesn't count, so it's the one before.
    func watchApps() {
        if let a = NSWorkspace.shared.frontmostApplication { noticed(a) }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let a { self?.noticed(a) } }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { self.attention.idle(.infinity, at: self.now) } }
        }
    }
    private func noticed(_ a: NSRunningApplication) {
        guard a.activationPolicy == .regular, let id = a.bundleIdentifier, id != Bundle.main.bundleIdentifier, let name = a.localizedName else { return }
        let category = a.bundleURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String }
        attention.front(AppInFront(id: id, name: name, category: category), at: now)
    }

    func updateThought(_ t: Double) {
        if thought.isOpen {
            if t > thought.until || !canShowThought { thought.close() } else { thought.place(head: headOnScreen, in: screenArea) }
        }
        if t >= nextIdleLook { nextIdleLook = t + 2; attention.idle(secondsAway(), at: t) }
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
        let facts = attention.facts(at: now, hour: Calendar.current.component(.hour, from: .now))
        Task {
            let made = await onThink(store.string(forKey: "pet") == nil, attention.app, facts, recentThoughts)
            let s = made ?? (anyway ? Thoughts.blank : nil)
            thinking = false
            guard let s, anyway ? canShowThought : mayThink else { return }
            recentThoughts = Array((recentThoughts + [s]).suffix(30))
            thought.open(s, until: now + 4 + Double(s.count) * 0.07)
            thought.place(head: headOnScreen, in: screenArea)
        }
    }
}
