import AppKit
import IOKit.ps
import SwiftUI

/// Little thoughts she has now and then. They're written by hand, in `ThoughtLines`, plus any her person's AI wrote for her (`OwnThoughts`); this picks one that fits and that you haven't seen lately.
/// The model built into the Mac used to write some. Few were funny, and filling in blanks or judging lines went no better.
enum Thoughts {
    static let blank = "Nope. Nothing in here right now."
    /// How many thoughts have to go by before one can come back: about two days with the Mac always on.
    static let rest = 60

    static func isPluggedIn() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return true }
        return type as String == kIOPSACPowerValue
    }

    /// What her jokes keep coming back to. Two about the same thing in a row is one too many.
    private static let subjects = ["food": ["dinner", "breakfast", "lunch", "treat", "snack", "food", "bowl", "ham", "cheese", "soup", "chicken", "fridge", "kitchen", "sandwich", "crumb", "crumbs", "diet", "opener"],
                                   "sleep": ["nap", "naps", "sleep", "sleeps", "asleep", "slept", "bed", "lie", "lying", "awake", "yawned"],
                                   "box": ["box", "boxes", "cube", "cubes"], "door": ["door", "doors", "hallway", "hallways", "hall"], "couch": ["couch", "couches", "chair", "rug", "blanket", "floor"],
                                   "falling": ["shelf", "glass", "knock", "knocked", "edge", "tables", "desks"], "vet": ["vet", "bath", "baths"], "night": ["night", "morning"], "sock": ["sock"], "bird": ["bird", "birds"]]
    static func about(_ line: String) -> Set<String> {
        let words = Set(line.lowercased().split { !$0.isLetter }.map(String.init))
        return Set(subjects.filter { !words.isDisjoint(with: $0.value) }.keys)
    }

    /// A line that fits, as written in `ThoughtLines`. Ones she's never had come first, then the ones from longest ago.
    /// `rest` is how many thoughts go by before a line can come back. A pet's own few lines rest for less, so they don't run out.
    static func line(from lines: [String], isCat: Bool, app: AppInFront?, recent: [String], rest: Int = Thoughts.rest) -> String? {
        let last = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: max)
        let fit = lines.filter { l in (isCat || !l.hasPrefix("^")) && last[l].map { $0 < recent.count - rest } ?? true && ThoughtLines.fill(l, app: app?.name) != nil }
        let lately = recent.suffix(3).reduce(into: Set<String>()) { $0.formUnion(about($1)) }
        let fresh = fit.filter { about($0).isDisjoint(with: lately) }
        let new = fresh.filter { last[$0] == nil }
        return new.randomElement() ?? fresh.sorted { last[$0]! < last[$1]! }.prefix(max(1, fresh.count / 3)).randomElement()
    }

    /// The pet's own thoughts, written by the person's AI, if it has any. Set just before each thought.
    static var own: OwnThoughts?

    /// One thought, before the app's name goes in. About 2 in 3 are about what's happening, the rest only about being a pet.
    /// Where the pet has its own lines for the moment, about 2 in 3 come from those.
    static func think(isCat: Bool, app: AppInFront?, facts: [Attention.Fact], recent: [String]) -> String? {
        func pick(_ lines: [String], _ heading: String) -> String? {
            let mine = own?.lines(heading) ?? []
            if !mine.isEmpty, Int.random(in: 0..<3) > 0, let s = line(from: mine, isCat: isCat, app: app, recent: recent, rest: min(rest, mine.count / 2)) { return s }
            return line(from: lines, isCat: isCat, app: app, recent: recent)
        }
        if Int.random(in: 0..<3) > 0 {
            if let f = facts.randomElement(), Bool.random(), let s = pick(ThoughtLines.about(f), OwnThoughts.heading(f)) { return s }
            if app != nil {
                let lines = app?.kind.map(ThoughtLines.about) ?? ThoughtLines.strangeApp
                if Double.random(in: 0..<1) < 0.8, let s = pick(lines, app?.kind?.rawValue ?? "any app") { return s }
                if let s = pick(ThoughtLines.anyApp, "any app") { return s }
            }
        }
        return pick(ThoughtLines.pet + ThoughtLines.cat.map { "^" + $0 }, "pet")
    }
}

/// A small thought bubble by her head. It leaves by itself, and clicks go through it unless it offers something.
@MainActor
final class ThoughtBubble {
    enum Side { case above, left, right }
    @MainActor @Observable final class Model { var text = ""; var side = Side.above; var shift = 0.0; var shown = false; var click: (() -> Void)? }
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
        let host = ThoughtHost(rootView: ThoughtView(model: model))
        host.sizingOptions = []
        panel.contentView = host
    }

    func open(_ text: String, until: Double, click: (() -> Void)? = nil) {
        model.click = click
        panel.ignoresMouseEvents = click == nil
        model.text = text
        self.until = until
        panel.orderFrontRegardless()
        model.shown = true
    }

    func close() {
        guard isOpen else { return }
        until = 0
        model.shown = false
        panel.ignoresMouseEvents = true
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

/// Takes the first click, even while another app is in front.
private final class ThoughtHost: NSHostingView<ThoughtView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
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
            .contentShape(.rect)
            .onTapGesture { model.click?() }
            .accessibilityAddTraits(model.click == nil ? [] : .isButton)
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
        store.bool(forKey: "thoughts") && !hidden && home == nil && bar.mode != .compose && !bubble.isOpen && !carried && run == nil && !dozing
    }

    var headOnScreen: CGRect {
        let h = sprites.head, s = catSize
        return CGRect(x: feet.x - s.width / 2 + h.minX * s.width, y: feet.y + h.minY * s.height, width: h.width * s.width, height: h.height * s.height)
    }

    /// Whether her menu offers "Any Thoughts?".
    var canAskForThought: Bool {
        store.bool(forKey: "thoughts") && !hidden && home == nil && bar.mode != .compose && !bubble.isOpen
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
        offerPhone(t)
        if nextThought == 0 { nextThought = t + .random(in: 120...300) } // not the moment she opens
        guard t >= nextThought else { return }
        nextThought = t + .random(in: 480...1200) // every 8 to 20 minutes
        if mayThink { think() }
    }

    /// Once, a few minutes in, for people who use Claude: a widget of her for their iPhone. It stays in her Pet menu either way.
    func offerPhone(_ t: Double) {
        if phoneOfferAt == 0 { phoneOfferAt = t + 180 }
        guard t >= phoneOfferAt, brain == .claude, !store.bool(forKey: "phoneOffered") else { return }
        phoneOfferAt = t + 20
        guard canShowThought, !thinking, !thought.isOpen, phoneFor == nil || phoneFor?.isMusic == true, secondsAway() < 30, PocketPet(sprites) != nil else { return }
        store.set(true, forKey: "phoneOffered")
        thought.open("Want me on your iPhone too? Click here!", until: t + 15) { [weak self] in self?.thought.close(); self?.openPhone() }
        thought.place(head: headOnScreen, in: screenArea)
    }

    /// `anyway` is when you ask for one: it works on battery and during calls too, and always gets an answer.
    func think(anyway: Bool = false) {
        guard !thinking else { return }
        thinking = true
        if anyway, dozing { wake() }
        let clock = Calendar.current.dateComponents([.hour, .weekday], from: .now), app = attention.app
        let facts = attention.facts(at: now, hour: clock.hour!) + Attention.calendar(hour: clock.hour!, weekday: clock.weekday!)
        Thoughts.own = OwnThoughts.load(for: store.string(forKey: "pet"))
        Task {
            let made = await onThink(store.string(forKey: "pet") == nil, app, facts, recentThoughts)
            let hours = facts.compactMap { if case .long(let h) = $0 { h } else { nil } }.first ?? 0
            let s = made.flatMap { ThoughtLines.fill($0, app: app?.name, hours: hours) } ?? (anyway ? Thoughts.blank : nil)
            thinking = false
            guard let s, anyway ? canShowThought : mayThink else { return }
            if let made { recentThoughts = Array((recentThoughts + [made]).suffix(300)) }
            thought.open(s, until: now + 4 + Double(s.count) * 0.07)
            thought.place(head: headOnScreen, in: screenArea)
        }
    }
}
