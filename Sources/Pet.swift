import AppKit
import ApplicationServices
import CoreAudio
import FoundationModels
import UniformTypeIdentifiers

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }

    // There is no visible menu bar for this app, so editing shortcuts are handled here.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection([.command, .shift, .option, .control])
        let actions: [String: String] = ["x": "cut:", "c": "copy:", "v": "paste:", "a": "selectAll:", "z": "undo:"]
        if flags == .command, let k = e.charactersIgnoringModifiers, let a = actions[k],
           NSApp.sendAction(Selector(a), to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: e)
    }
}

final class CatView: NSView {
    var onDown: () -> Void = {}
    var onDrag: () -> Void = {}
    var onUp: (Bool) -> Void = { _ in }
    var makeMenu: () -> NSMenu = { NSMenu() }
    var onPetFiles: ([URL]) -> Void = { _ in }
    private var start: (mouse: CGPoint, origin: CGPoint)?
    private var moved = false

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { petFiles(s).isEmpty ? [] : .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let files = petFiles(s)
        DispatchQueue.main.async { [self] in onPetFiles(files) } // the Finder waits until this returns
        return !files.isEmpty
    }
    private func petFiles(_ s: NSDraggingInfo) -> [URL] {
        ((s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).filter { $0.pathExtension.lowercased() == PetFile.ending }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        guard let window else { return }
        start = (NSEvent.mouseLocation, window.frame.origin)
        moved = false
        onDown()
    }
    override func mouseDragged(with e: NSEvent) {
        guard let start, let window else { return }
        let m = NSEvent.mouseLocation, dx = m.x - start.mouse.x, dy = m.y - start.mouse.y
        if !moved, hypot(dx, dy) < 4 { return }
        moved = true
        window.setFrameOrigin(CGPoint(x: start.origin.x + dx, y: start.origin.y + dy))
        onDrag()
    }
    /// Her window went up under the pointer, so the rest of the drag counts from there.
    func raise(_ dy: CGFloat) { start?.origin.y += dy }
    override func mouseUp(with e: NSEvent) { start = nil; onUp(moved) }
    override func rightMouseDown(with e: NSEvent) { NSMenu.popUpContextMenu(makeMenu(), with: e, for: self) }
}

@MainActor
final class Pet: NSObject, NSWindowDelegate {
    var sprites: Sprites { didSet { bobs = [:]; groove.shown = nil } }
    let panel: PetPanel
    let cat = CatView()
    let sprite = CALayer()
    let grip = CALayer()     // the hand, while it carries her
    var carry: Carry?
    let bar = Bar()
    let dictation = Dictation()
    let speaker = VoiceSpeaker()
    var voiceMode = false
    var speakVoiceReplies = true
    private var voiceModeSession: UUID?
    private var voiceTurnTimer: Timer?
    private var dictationAttempt: UUID?
    /// Settings for one run of the checks, so two at once don't get in each other's way. In the temporary folder, which the Mac empties.
    static let checkStore: UserDefaults = {
        let place = FileManager.default.temporaryDirectory.appending(path: "codecat-settings-\(getpid())").path
        try? FileManager.default.removeItem(atPath: place + ".plist")
        return UserDefaults(suiteName: place)!
    }()
    let store = CommandLine.arguments.contains { $0.hasPrefix("--check") } ? Pet.checkStore : .standard
    let purr = Purr()
    let bubble = Bubble()
    let settings = SettingsWindow()
    let welcome = WelcomeWindow()
    lazy var updates = Updates(store: store)
    lazy var menuBar = MenuBar { [weak self] in self?.fill($0, fromMenuBar: true) }
    var chat: Chat?
    var brain = Brain.claude
    /// "Talk to Astra": her own answers, from Apple's built-in model, while her text box or answer is open.
    var talkingToPet = false
    lazy var petChats = PetChats(file: store === UserDefaults.standard ? PetChats.home
        : FileManager.default.temporaryDirectory.appending(path: "codecat-chats-\(getpid()).json")) // the checks never touch yours
    lazy var memories = Memories(file: store === UserDefaults.standard ? Memories.home
        : FileManager.default.temporaryDirectory.appending(path: "codecat-memories-\(getpid()).json"))
    var lookingShown = false  // her bubble says "Searching…" until the answer starts
    var pendingAction: ((Bool) -> Void)?  // an action waiting on a yes or Not Now
    var onTask = false   // clicking or typing for you: she stays where the work is
    var tiny = false, shrunk: CGFloat = 1   // pointer-sized for a task, and how far along she is; see Tiny.swift
    var workBubble: (feet: CGPoint, cat: CGSize)?   // where her bubble stays meanwhile
    lazy var watchers = Watchers(pet: self)
    lazy var teacher = Teacher(pet: self)

    // The window is wide and mostly empty so the text box can slide sideways near a screen edge.
    let windowWidth: CGFloat = 700
    /// The room she keeps under her feet, above the Dock or the bottom of the screen.
    let barSpace: CGFloat = 46
    /// How far her window goes below her feet: room for her box. That's more than `barSpace`, so near the bottom of the screen she's drawn
    /// `lift` higher while the box is open. It's always underneath her, and where she lives doesn't change.
    let below: CGFloat = Bar.open.height + 10
    private(set) var lift: CGFloat = 0
    /// Where her paws are drawn, which is `feet` except while she's lifted.
    var paws: CGPoint { CGPoint(x: feet.x, y: panel.frame.minY + cat.frame.minY) }
    var scale: CGFloat
    var catSize: CGSize { CGSize(width: 96 * scale * shrunk, height: 104 * scale * shrunk) }
    /// How far below a window's top edge her picture ends when she sits on it, so her paws are on the edge and her tail hangs over.
    var sink: CGFloat { (catSize.height * 0.09).rounded() }

    var anim: Anim?          // playing now; nil means sitting or watching something
    var loops = false
    var repeats = 1
    var frame = 0
    var nextFrame = 0.0
    var nextFidget = 0.0
    var gaze: Int?
    var nextGaze = 0.0
    var eyesShut = false
    var turnStep = 0                 // how far into a head turn she is
    var turningBack: [CGImage]?
    var blinkEnds: Int?              // a quick blink hides the jump between looking and facing you
    var glance: (direction: Int, until: Double, more: Int)? // looking around by herself
    var strokes = Petting()
    var pose: Petting.Pose?  // set while she's being petted
    var nextPose = 0.0
    var eyesClosed = false
    var nextEyes = 0.0
    var run: Run?
    var lastTick = 0.0, lastSize = 0.0
    var dozing = false               // stays that way until she's clicked, carried, called or needed
    var scene: Scene?                // licking, yawning, sleeping
    struct Scene { let name: String; let strip: Sprites.Strip; let loopFrom: Int?; var at = 0 }
    let phone = CALayer()            // in front of her while you're on a call
    var nextCallCheck = 0.0
    var onCall: () -> Calls.Kind? = Calls.now
    var phoneFor: Calls.Kind?
    let music = Music()
    let browsing = Browsing()        // her own phone, browsing along with you
    lazy var onMusic: () -> Calls.Kind? = { [music] in music.now() }
    var musicOn = false, groove = Groove(), bobs: [Int: CGImage] = [:]
    var ear: MusicEar?, earFor: [AudioObjectID]?
    var home: CGPoint?       // where she lives, while she's up on the welcome guide
    var beforePreview: Sprites?
    var arrivals: [URL] = [], meeting = false   // pet files waiting to be looked at
    var phoneArt: [CGImage] = []
    var phoneLook = ""
    var pretendCall: Calls.Kind?   // from the Dev tab, and the Demo buttons in Settings
    var demoPurr = 0.0             // until when the purr demo strokes her
    var begging = false            // down from her perch on Settings > Support the Developer
    let thought = ThoughtBubble()
    var playing: Playing?, treats: [Double] = []
    var goingHome: (to: CGPoint, when: Double)?
    var nextThought = 0.0, phoneOfferAt = 0.0, thinking = false
    var pictureLeft: CGImage?      // the screenshot that goes with a message left on the clipboard
    /// Kept between launches so she doesn't repeat herself. The lines as written, so never an app's name.
    lazy var recentThoughts = store.stringArray(forKey: "recentThoughts") ?? [] { didSet { store.set(recentThoughts, forKey: "recentThoughts") } }
    var attention = Attention(), nextIdleLook = 0.0
    var onThink: (_ isCat: Bool, _ app: AppInFront?, _ facts: [Attention.Fact], _ recent: [String]) async -> String? = {
        Thoughts.think(isCat: $0, app: $1, facts: $2, recent: $3)
    }
    var beat = 0, nextBeat = 0.0     // the petting hand's own movement
    var secondsAway: () -> Double = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }
    var waiting: [String: WaitingSession] = [:]  // coding agent sessions that need an answer
    var working: [String: Double] = [:]  // sessions busy right now
    var nextClaudeCheck = 0.0
    var hidden = false
    var followHides = false, fullScreenHides = false  // why she's hidden: her assistant's app is closed, or something's full screen
    var nextFullScreenCheck = 0.0
    var dropTarget: DropTarget?       // the window she'd sit on if you let go now
    var settingsPerch: (window: Int, back: CGPoint)?  // sitting on Settings, and where she was before
    var tucking = false               // on her way into the menu bar
    var nextDropCheck = 0.0
    let dropGlow = DropGlow()
    var restingTick = 0
    var calm: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled }
    var isCalm = false               // Reduce Motion or Low Power Mode: she mostly just sits
    var lastReaction: (what: Anim, at: Double)?
    var bannerUp = false
    var nextBannerCheck = 0.0
    var watch: (point: CGPoint, until: Double)?
    var roaming = Roaming()          // moving out of the way
    lazy var windowsNow: () -> [Space.Window] = { [weak self] in
        guard let self else { return [] }
        return Space.windows(ignoring: self.ownPanels)
    }
    var windowFrame: (Int) -> CGRect? = { Space.frame(of: $0) }
    var frontApp: () -> String = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }
    lazy var fullScreenApp: (NSScreen) -> String? = { [weak self] in FullScreen.app(on: $0, ignoring: self?.ownPanels ?? []) }
    lazy var look: (@escaping (Space.Picture?) -> Void) -> Void = { [weak self] then in
        guard let self, Advanced.ready(.screen, self.store), let screen = NSScreen.screens.first(where: { $0.visibleFrame == self.screenArea }) else { return then(nil) }
        let mine = self.ownPanels
        Task { then(await Space.picture(of: screen, without: mine)) }
    }
    var testClock: Double?   // self-check only
    var lastMouse = NSEvent.mouseLocation
    var mouseMoved = -100.0
    var hoverLost: Double?
    var dragging = false     // mouse is down on her
    var carried = false      // and she's being moved
    var timer: Timer?

    var now: Double { testClock ?? ProcessInfo.processInfo.systemUptime }

    init(sprites: Sprites) {
        self.sprites = sprites
        let saved = store.double(forKey: "scale")
        scale = saved > 0 ? saved : 1.5
        panel = PetPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()

        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.delegate = self
        panel.title = "Code Cat"

        let root = NSView()
        root.wantsLayer = true
        panel.contentView = root
        cat.wantsLayer = true
        sprite.minificationFilter = .trilinear
        sprite.shadowColor = .black // follows the outline of whichever pet is drawn
        sprite.shadowOpacity = 0.35
        cat.layer?.addSublayer(sprite)
        PetShelf.carryOverName(store)
        if let n = (store.dictionary(forKey: "petNames") as? [String: String])?[store.string(forKey: "pet") ?? ""] { sprites.name = n }
        sprites.paint(Hand(store))
        BubblePaint.shared.load(store)
        cat.setAccessibilityLabel(sprites.name)
        store.register(defaults: ["purr": true, "notice": true, "calls": true, "music": true, "menuBar": false, "thoughts": true, "perch": true, "hideFullScreen": true, FullScreen.key: FullScreen.defaultSkip, "autoSend": true, "offerExplain": true])
        DesktopApp.settings = store
        if store == .standard { Advanced.carryOver(store) } else { store.set(false, forKey: "perch"); fullScreenApp = { _ in nil } } // the checks turn these on where they test them
        root.addSubview(cat)
        root.addSubview(bar)

        cat.onDown = { [weak self] in
            self?.dragging = true
            self?.stopRunning()
            Reach.stop() // clicking her stops whatever she's doing on your Mac
            if self?.teacher.recording == true { self?.teacher.finish(save: true) } // or ends a lesson she's watching
        }
        cat.onDrag = { [weak self] in
            guard let self, !self.carried else { return }
            self.carried = true
            if self.lift > 0 { // from here on she really is that much higher
                let p = CGPoint(x: self.feet.x, y: self.feet.y + self.lift)
                self.cat.raise(self.lift)
                self.move(feet: p)
                self.layoutBar(animated: false)
            }
            self.leaveGuide()
            self.pickUp()
        }
        cat.onUp = { [weak self] moved in
            guard let self else { return }
            self.dragging = false
            self.carried = false
            if moved {
                self.keepOnScreen()
                if self.perchWhereDropped() { return }
                self.savePosition()
                self.roaming.placed = self.now
                self.putDown()
                self.offerExplain() // dropped on a window: What's This?
            } else {
                if self.openWaitingSession() { return }
                self.strokes.begin(at: self.now)
            }
        }
        cat.registerForDraggedTypes([.fileURL])
        cat.onPetFiles = { [weak self] in self?.meet($0) }
        cat.makeMenu = { [weak self] in self?.menu() ?? NSMenu() }
        bar.petName = sprites.name
        bar.onAssistant = { [weak self] in self?.sendToAssistant($0) }
        bar.assistantMenu = { [weak self] in self?.assistantMenu() ?? NSMenu() }
        bar.onCompose = { [weak self] in self?.compose() }
        bar.onPet = { [weak self] in
            guard let self else { return }
            if self.talkingToPet, self.bubble.isOpen { self.compose() } else { self.talkToPet() } // her answer is open: a follow-up
        }
        bar.onSettings = { [weak self] in self?.setBar(.handle); self?.openSettings() }
        bar.onScreenshot = { [weak self] in self?.takeScreenshot() }
        bar.onSend = { [weak self] in
            guard let self else { return }
            self.endVoiceMode()
            self.send($0)
        }
        bar.onCancel = { [weak self] in self?.setBar(.handle) }
        bar.onDictate = { [weak self] in self?.dictate() }
        bar.onVoiceMode = { [weak self] in
            guard let self else { return }
            if !self.voiceMode { guard self.turnToPet() else { return } } // out loud, it's her you talk to
            self.toggleVoiceMode()
        }
        bar.onType = { [weak self] in
            self?.endVoiceMode() // typing takes over from dictation and voice mode
            if self?.loops == false { self?.anim = nil }
        }
        dictation.onStop = { [weak self] problem in
            guard let self else { return }
            self.bar.listening = false
            if let problem {
                if self.voiceMode { self.endVoiceMode() }
                record.error("dictation: \(problem.localizedDescription, privacy: .public)")
                self.bar.setHint(problem.localizedDescription)
                self.play(.sad)
            }
        }

        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        var feet = CGPoint(x: area.maxX - 120, y: area.minY + 60)
        if let s = store.string(forKey: "feet") { feet = NSPointFromString(s) }
        place(feet: feet)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepOnScreen(); WindowList.logScreenChange() }
        }
        music.onChange = { [weak self] in self?.nextCallCheck = 0 }
        bar.onSwitch = { [weak self] in self?.switchBrain($0) }
        watchApps()
        brainChanged()
        bubble.model.close = { [weak self] in
            guard let self else { return }
            if self.bubble.model.busy, !self.bubble.model.answer.isEmpty { self.stopAnswer() } else { self.closeBubble() }
        }
        bubble.model.newChat = { [weak self] in self?.newPetChat() }
        bubble.model.openChat = { [weak self] in self?.openPetChat($0) }
        bubble.model.deleteChat = { [weak self] in self?.petChats.delete($0); self?.newPetChat() }
        bubble.model.deleteChats = { [weak self] in self?.deletePetChats() }
        panel.orderFrontRegardless()
        play(.wave)
        Reach.setUp(self)
        watchers.restore(from: store)

        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.008
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Placement

    /// Bottom centre of the cat, on screen.
    var feet: CGPoint { CGPoint(x: panel.frame.midX, y: panel.frame.minY + below) }

    func place(feet p: CGPoint) {
        panel.setFrame(NSRect(x: p.x - windowWidth / 2, y: p.y - below, width: windowWidth, height: below * 2 + catSize.height), display: true) // as much again on top, for `lift`
        cat.frame = NSRect(x: (windowWidth - catSize.width) / 2, y: below + lift, width: catSize.width, height: catSize.height)
        keepOnScreen()
    }

    var screenArea: NSRect { screenArea(at: CGPoint(x: feet.x, y: feet.y + catSize.height / 2)) }

    func screenArea(at p: CGPoint) -> NSRect {
        func gap(_ r: NSRect) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }
        return NSScreen.screens.min { gap($0.frame) < gap($1.frame) }?.visibleFrame ?? .zero
    }

    func keepOnScreen() {
        move(feet: fit(feet, in: screenArea))
        layoutBar(animated: false)
    }

    /// The nearest spot to `p` where all of her fits.
    func fit(_ p: CGPoint, in a: NSRect) -> CGPoint {
        let half = catSize.width / 2
        return CGPoint(x: min(max(p.x, a.minX + half), a.maxX - half), y: min(max(p.y, a.minY + (tiny ? 0 : barSpace)), a.maxY - catSize.height))
    }

    func move(feet p: CGPoint) { panel.setFrameOrigin(CGPoint(x: p.x - windowWidth / 2, y: p.y - below)) }

    func savePosition() { store.set(NSStringFromPoint(home ?? feet), forKey: "feet") }

    func layoutBar(animated: Bool) {
        let s = bar.size(bar.mode), a = screenArea
        // Closed again, she comes back down, but not out from under a hand that's petting or holding her.
        let up = bar.mode != .handle ? max(0, a.minY + 8 + s.height - feet.y) : strokes.active || dragging ? lift : 0
        let mid = min(max(feet.x, a.minX + s.width / 2 + 8), a.maxX - s.width / 2 - 8)
        let r = NSRect(x: mid - s.width / 2 - panel.frame.minX, y: below + up - 4 - s.height, width: s.width, height: s.height)
        let her = NSRect(x: cat.frame.minX, y: below + up, width: cat.frame.width, height: cat.frame.height)
        lift = up
        if animated {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.16; bar.animator().frame = r; if cat.frame != her { cat.animator().frame = her } }
        } else { bar.frame = r; cat.frame = her }
    }

    func setBar(_ m: Bar.Mode) {
        guard m != bar.mode else { return }
        let wasComposing = bar.mode == .compose
        if m != .handle { bar.petName = sprites.name }
        bar.apply(m)
        layoutBar(animated: true)
        hoverLost = nil
        if wasComposing {
            // Her answer may still be open for a follow-up. With nothing asked yet, her bubble goes along with the box.
            if talkingToPet, bubble.isOpen, chat == nil { closeBubble() }
            if talkingToPet, !bubble.isOpen { endPetTalk() }
            endVoiceMode() // never listen while the box is closed
            panel.makeFirstResponder(nil)
            // Give the keyboard back to whichever app had it.
            if panel.isKeyWindow { panel.orderOut(nil); panel.orderFrontRegardless() }
        }
    }

    // MARK: Talking

    func compose() {
        if dozing { wake() }
        setBar(.compose)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(bar.field)
        bar.field.currentEditor()?.selectedRange = NSRange(location: (bar.field.stringValue as NSString).length, length: 0)
        (bar.field.currentEditor() as? NSTextView)?.insertionPointColor = .white
    }

    /// Return, or the arrow in the box: always to her, whatever assistant is picked.
    func send(_ text: String) {
        stopDictation()
        if let c = SlashCommand(text) { talkingToPet = true; return run(c) }
        guard turnToPet() else { return } // she says why; the words stay in the box
        ask(text)
    }

    /// From here on it's her you're talking to. False when she can't talk on this Mac.
    func turnToPet() -> Bool {
        guard canTalk() else { return false }
        if !talkingToPet { closeBubble(); talkingToPet = true }
        return true
    }

    /// The button on the left: what's in the box goes to the picked assistant. With nothing in it, its app opens to a new chat.
    func sendToAssistant(_ text: String?) {
        endVoiceMode()
        if talkingToPet { closeBubble(); talkingToPet = false }
        guard let text else {
            guard let app = brain.app else { return compose() } // it answers in her bubble, so there's nothing to open
            setBar(.handle)
            if brain == .siri { return talk() }
            if !app.isInstalled, let web = app.website {
                if !NSWorkspace.shared.open(web) { play(.sad); say("I couldn't open \(web.host() ?? app.name).") }
                return
            }
            return app.openChat { [weak self] ok in
                self?.play(ok ? .wave : .sad)
                if !ok { self?.say("I couldn't open \(app.name).") }
            }
        }
        guard let app = brain.app else { return SlashCommand(text).map(run) ?? ask(text) }
        // Without the newer Siri app: the words go on the clipboard and Siri opens, as it does on every Mac.
        if brain == .siri, !app.isInstalled {
            setBar(.handle)
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(text, forType: .string)
            guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.siri.launcher") else {
                play(.sad)
                return say("I couldn't find Siri on this Mac. Your message is still in my text box.")
            }
            NSWorkspace.shared.openApplication(at: u, configuration: .init()) { [weak self] opened, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if opened == nil {
                        self.play(.sad)
                        return self.say("Siri didn't open. It may be turned off in System Settings > Apple Intelligence & Siri. Your message is still in my text box.")
                    }
                    self.bar.setText(""); self.bar.picture = nil
                    self.play(.wave)
                    self.say("Siri is open and your message is copied. If Siri is listening, say it, or press ⌘V where you can type to Siri.")
                }
            }
            return
        }
        // No app: the words go on the clipboard and the website opens to a new chat, for them to paste.
        if !app.isInstalled, let web = app.website {
            setBar(.handle)
            let picture = bar.picture
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(text, forType: .string)
            guard NSWorkspace.shared.open(web) else {
                play(.sad)
                return say("I couldn't open \(web.host() ?? app.name). Your message is still in my text box.")
            }
            bar.setText(""); bar.picture = nil
            play(.wave)
            return pasteHint(in: app, picture: picture)
        }
        setBar(.handle)
        play(.waiting, loop: true)
        let pictures = bar.picture.map { [$0] } ?? []
        pictureLeft = pictures.first
        app.send(text, pictures: pictures, autoSend: store.bool(forKey: "autoSend")) { [weak self] outcome in
            self?.sent(outcome, to: app, picture: !pictures.isEmpty)
        }
    }

    /// What she does once a message is on its way, or isn't. She's only happy when it was really sent.
    func sent(_ outcome: DesktopApp.Outcome, to app: DesktopApp, picture: Bool) {
        // Stopped before the message got there: the only copy is hers, so she keeps it.
        var unseen = false
        if case .openedOnly(let why) = outcome { unseen = [.noMessage, .noWindow, .notNew, .pastedUnseen].contains(why) }
        let theyHaveIt = outcome == .done || (outcome != .failed && !unseen)
        if theyHaveIt { bar.setText(""); bar.picture = nil }
        switch outcome {
        case .done: play(.jump)
        case .failed:
            play(.sad)
            say("I couldn't open \(app.name). Your message is still in my text box.")
        case .openedOnly(.leftForYou): play(.wave)
        case .openedOnly(let why):
            play(theyHaveIt ? .wave : .sad)
            if why == .pastedUnseen { say("I pasted your message into \(app.name), but couldn't check that it's there. If it is, press Return to send it. I kept a copy in my text box.") }
            else if why == .notNew { say("I opened \(app.name), but its new chat didn't load, so I didn't paste anything. Your message is still in my text box.") }
            else if unseen, app.link != nil { say("I opened \(app.name), but couldn't tell if your message got there. I kept a copy in my text box.") }
            else if !theyHaveIt { say("I couldn't type that into \(app.name). Your message is still in my text box, so you can copy it or try again.") }
            else if why == .notAllowed { app.link == nil ? pasteHint(in: app, picture: pictureLeft) : linkHint(in: app, picture: picture) }
            else if picture { say("Your message is in \(app.name), but I couldn't send it. If your screenshot isn't there, press ⌘V to add it, then send.") }
            else { say("Your message is in \(app.name), but I couldn't press Send. Press Return there to send it.") }
        }
        pictureLeft = nil
    }

    /// The way that needs no permission: the link filled in the message, and any screenshot is on the clipboard.
    /// The first time, with and without a screenshot, she mentions Paste and send, with a way to the switch.
    func linkHint(in app: DesktopApp, picture: Bool) {
        var s = picture ? "Your message is in \(app.name). Press ⌘V there to add your screenshot, then Return to send." : "Your message is in \(app.name). Press Return there to send it."
        var offers: [BubbleText.Offer] = []
        let tip = picture ? "tipPressPicture" : "tipPress"
        if !store.bool(forKey: tip) {
            store.set(true, forKey: tip)
            s += picture ? " Heads up: I can add screenshots and send for you if you turn on Paste and send for you in Settings > Advanced."
                         : " Heads up: I can paste and send messages for you if you turn on Paste and send for you in Settings > Advanced."
            offers = [.init(title: "Open Advanced") { [weak self] in self?.showSettings(tab: SettingsView.Page.advanced.rawValue) }]
        }
        say(s, offers: offers)
    }

    /// The way that needs no permission: the message is on the clipboard and a new chat is open.
    /// Her bubble never takes the keyboard, so the screenshot button leaves the chat ready for a second ⌘V.
    func pasteHint(in app: DesktopApp, picture: CGImage?) {
        guard let picture else { return say("Press ⌘V, then Return, to send it in \(app.name).") }
        say("Press ⌘V in \(app.name) to paste your message. Then click below for the screenshot.", offers: [.init(title: "Copy the Screenshot") { [weak self] in
            guard let png = Screenshot.png(picture) else { return }
            let board = NSPasteboard.general
            board.clearContents()
            board.setData(png, forType: .png)
            self?.say("Press ⌘V again to add it, then Return.")
        }])
    }

    /// With Peek at the screen on, they drag out any area. Otherwise macOS's own picker lets them click a window or a screen,
    /// which needs no permission, because they chose what's shared.
    func takeScreenshot() {
        let drag = Advanced.ready(.screen, store)
        setBar(.handle)
        Task {
            let mine = [panel, bubble.panel, thought.panel] + [playing?.toy.panel].compactMap { $0 }
            // macOS 27 leaves her out of the picture while she stays on screen. Tried on 27.3; before that she fades out for a moment.
            var stays = false
            if #available(macOS 27, *) { stays = true }
            func fade(_ to: Double) { NSAnimationContext.runAnimationGroup { c in c.duration = 0.18; mine.forEach { $0.animator().alphaValue = to } } }
            let clicks = mine.map(\.ignoresMouseEvents)
            mine.forEach { $0.sharingType = .none; $0.ignoresMouseEvents = true }
            if !stays { fade(0); try? await Task.sleep(for: .milliseconds(200)) }
            let shot = drag ? await Screenshot.take() : await PickedShot.take()
            for (w, c) in zip(mine, clicks) { w.sharingType = .readOnly; w.ignoresMouseEvents = c }
            if !stays { fade(1) }
            guard let shot else {
                if !drag, PickedShot.failed { say("I couldn't take that screenshot. To drag one out instead, turn on Peek at the screen in Settings > Advanced.") }
                return
            }
            bar.picture = shot
            compose()
        }
    }

    /// Something she has to tell you herself, in her bubble.
    func say(_ s: String, offers: [BubbleText.Offer] = []) {
        closeBubble()
        bubble.model.offers = offers
        bubble.model.problem = nil; bubble.model.busy = false; bubble.model.answer = s
        bubble.open()
    }

    /// Asks a model that answers in her bubble. The text box stays open for a follow-up.
    /// `context` goes to the model with the question but isn't shown or kept, like the words of a window she was asked about.
    func ask(_ text: String, context: String? = nil, onFinished: ((String?, Error?) -> Void)? = nil) {
        stopDictation()
        // A question with `context` comes from a menu, so whatever is waiting in her box stays there.
        let picture = context == nil ? bar.picture : nil
        if context == nil { bar.setText(""); bar.picture = nil }
        let who = talkingToPet ? Brain.apple : brain
        if chat?.brain != who || chat?.asPet != talkingToPet {
            chat = Chat(brain: who, store: store, asPet: talkingToPet)
            chat?.gate = ActionGate(confirm: { [weak self] plan in await self?.confirmAction(plan) ?? false },
                                    command: { [weak self] c, about in await self?.confirmAction("Can I run this command?", command: c, about: about, yes: "Run It") ?? false })
        }
        pendingAction?(false)
        chat?.kind = PetShelf.kind(store.string(forKey: "pet"), in: store)
        let turns = talkingToPet ? petChats.current(for: sprites.name)?.turns ?? [] : []
        chat?.earlier = turns
        if talkingToPet {
            showPetChat(turns)
            bubble.model.asked = .init(asked: text, answer: "", picture: picture != nil)
        }
        bubble.model.answer = ""; bubble.model.problem = nil; bubble.model.offers = []; bubble.model.noted = nil; bubble.model.busy = true
        bubble.open()
        // Only what they typed counts as told to her, never the words of a window.
        let hers = who == .apple && context == nil
        if hers, picture == nil, answerFromMemory(text) { onFinished?(bubble.model.answer, nil); return }
        chat?.memories = hers && Memories.isOn(store) ? memories.notes(for: text) : []
        play(.paw, loop: true)
        lookingShown = false
        chat?.ask(context.map { text + "\n\n" + $0 } ?? text, picture: picture, as: sprites.name, road: context == nil ? nil : .talk, onLooking: { [weak self] line in
            guard let self, self.pendingAction == nil, self.bubble.model.busy, self.bubble.model.answer.isEmpty || self.lookingShown else { return }
            self.lookingShown = true
            self.bubble.model.answer = line
        }, onText: { [weak self] all in
            guard let self else { return }
            if self.bubble.model.answer.isEmpty || self.lookingShown, self.anim == .paw { self.sit() }
            self.lookingShown = false
            self.bubble.model.answer = all
        }, onEnd: { [weak self] problem in
            guard let self else { return }
            Reach.finish()
            self.bubble.model.busy = false
            if problem == nil { self.keepAnswer() }
            if problem == nil, hers { self.learn(from: text) }
            if problem == nil, let log = self.chat?.log { self.bubble.model.offers = Self.lookupOffers(log) }
            if let problem {
                self.bubble.model.problem = Self.plain(problem)
                if context == nil, self.bar.field.stringValue.isEmpty { self.bar.setText(text); self.bar.picture = picture } // give the question back
                self.play(.sad)
            }
            onFinished?(problem == nil ? self.bubble.model.answer : nil, problem)
        })
    }

    /// "Remember that…", "forget…" and "what do you remember?" are answered without a model. False when there's still something to answer.
    private func answerFromMemory(_ text: String) -> Bool {
        guard let r = memories.answer(text, isOn: Memories.isOn(store)) else { return false }
        if r.says.isEmpty { // "remember I'm vegan, and what's for dinner?"
            if let n = r.added { noted(n, instead: r.gone) }
            return false
        }
        bubble.model.answer = r.says
        bubble.model.busy = false
        keepAnswer()
        if r.added != nil || r.gone != nil {
            bubble.model.offers.append(.init(title: "Undo", stays: true) { [weak self] in
                self?.takeBack(r.added, r.gone)
                self?.bubble.model.offers.removeAll { $0.title == "Undo" }
                self?.bubble.model.answer = r.added == nil ? "Okay, I still remember it." : "Okay, I won't keep that."
            })
        }
        if r.showsList { bubble.model.offers.append(.init(title: "Open My List", stays: true) { [weak self] in self?.showMemories() }) }
        play(r.added == nil ? .wave : .jump)
        return true
    }

    /// After an answer: keeps lasting things they mentioned along the way, and shows what she kept.
    private func learn(from text: String) {
        guard Memories.isOn(store), !Memories.told(text).isEmpty else { return }
        Task {
            let found = await memories.learn(from: text)
            guard let last = found.last else { return }
            if found.count == 1 { return noted(last.new, instead: last.instead) }
            bubble.model.noted = .init(text: found.map(\.new.text).joined(separator: "; ")) { [weak self] in found.forEach { self?.takeBack($0.new, $0.instead) } }
        }
    }

    private func noted(_ n: MemoryNote, instead: MemoryNote?) { bubble.model.noted = .init(text: n.text) { [weak self] in self?.takeBack(n, instead) } }
    private func takeBack(_ new: MemoryNote?, _ old: MemoryNote?) {
        if let new { memories.delete(new.id) }
        if let old { memories.restore(old) }
    }
    @objc func showMemories() { showSettings(tab: SettingsView.Page.memory.rawValue) }

    static func plain(_ e: Error) -> String {
        if let u = e as? URLError {
            switch u.code {
            case .cannotConnectToHost, .cannotFindHost: return "Couldn't reach the server. Check that it's running."
            case .timedOut: return "That took too long. Try again, or try a smaller model."
            default: break
            }
        }
        return e.localizedDescription
    }

    /// Closing the bubble ends the conversation.
    /// Stop, partway through an answer: what's there stays, and so does the chat.
    func stopAnswer() {
        endVoiceMode()
        Reach.stop(); Reach.finish()
        pendingAction?(false)
        if !lookingShown { keepAnswer() }
        chat?.stop(at: lookingShown ? "" : bubble.model.answer) // a "Searching…" line isn't part of her answer
        bubble.model.busy = false
        if anim == .paw, loops { sit() }
    }

    func closeBubble() {
        Reach.stop(); Reach.finish()
        pendingAction?(false)
        chat?.cancel()
        chat = nil
        bubble.model.noted = nil
        bubble.close()
        bubble.model.isPetChat = false; bubble.model.past = []; bubble.model.asked = nil; bubble.model.chatID = nil
        if anim == .paw, loops { sit() }
        if talkingToPet, bar.mode != .compose { endPetTalk() }
    }

    /// Before any action: what she'll do, with a yes and Not Now. Closing the bubble or asking something else is a no.
    func confirmAction(_ plan: String, command: String? = nil, about: String = "", yes title: String = "Do It") async -> Bool {
        pendingAction?(false)
        if Advanced.skipsAsking(store) {
            // No question, but what she's doing still shows.
            lookingShown = true
            bubble.model.answer = command.map { "Running this:\n```\n\($0)\n```" } ?? "\(plan)…"
            return true
        }
        return await withCheckedContinuation { k in
            let once = Once()
            let answer: (Bool) -> Void = { [weak self] yes in
                once.run {
                    self?.pendingAction = nil
                    self?.bubble.model.question = nil
                    if yes { self?.bubble.model.answer = "On it…"; self?.lookingShown = true; self?.play(.jump) }
                    k.resume(returning: yes)
                }
            }
            pendingAction = answer
            play(.wave)
            lookingShown = true
            let asks = plan.hasSuffix("?") ? plan : "\(plan)?"
            bubble.model.answer = asks
            bubble.model.offers = []
            bubble.model.question = .init(title: asks, command: command, about: about, yes: title, answer: answer)
        }
    }

    /// Buttons under an answer that used lookups: Apple Support for Mac how-tos, and the page it came from.
    static func lookupOffers(_ log: LookupLog) -> [BubbleText.Offer] {
        var offers: [BubbleText.Offer] = []
        if let q = log.help, let u = Lookups.appleSupportSearch(q) {
            offers.append(.init(title: "Apple Support", stays: true) { NSWorkspace.shared.open(u) })
        }
        for src in log.sources.prefix(2 - offers.count) {
            let title = src.title.count > 22 ? String(src.title.prefix(21)) + "…" : src.title
            offers.append(.init(title: title, stays: true) { NSWorkspace.shared.open(src.url) })
        }
        return offers
    }

    /// Her speech bubble button, or right-click > Talk to Astra: her text box, answered by her, whatever assistant is picked in Settings.
    @objc func talkToPet() { if canTalk() { startPetTalk() } }

    /// Whether Apple's model is there for her to talk with. If not, she says what to do about it.
    func canTalk() -> Bool {
        switch SystemLanguageModel.default.availability {
        case .available: return true
        case .unavailable(.appleIntelligenceNotEnabled):
            play(.sad)
            say("To talk with me, turn on Apple Intelligence in System Settings first. It's free and stays on your Mac.", offers: [
                .init(title: "Open System Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!) }])
        case .unavailable(.modelNotReady):
            play(.sad)
            say("Your Mac is still downloading Apple's model. I can talk once it's done, so try again in a bit.")
        case .unavailable:
            play(.sad)
            say("Talking with me needs Apple Intelligence, which this Mac doesn't have. You can still send what's in my box to \(bar.assistantName) with the button on the left.", offers: [
                .init(title: "Choose an Assistant") { [weak self] in self?.showSettings(tab: 1) }])
        }
        return false
    }

    /// Her text box, with the conversation you were having above it, or a hello when the next question starts a new one.
    func startPetTalk(hello: String = "Hi! What's on your mind?") {
        closeBubble()
        talkingToPet = true
        let c = petChats.current(for: sprites.name)
        if c != nil || !petChats.all.isEmpty { // the very first time there's nothing to show yet
            showPetChat(c?.turns ?? [])
            bubble.model.answer = c == nil ? hello : ""
            bubble.model.problem = nil; bubble.model.busy = false; bubble.model.offers = []
            bubble.open()
        }
        compose()
    }

    private func showPetChat(_ turns: [PetChat.Turn]) {
        bubble.model.isPetChat = true
        bubble.model.past = turns
        bubble.model.asked = nil
        bubble.model.chatID = petChats.current(for: sprites.name)?.id
        bubble.model.saved = petChats.all
    }

    /// Saves the answer in her bubble with its question, when it's one of hers.
    private func keepAnswer() {
        guard talkingToPet, var turn = bubble.model.asked, !bubble.model.answer.isEmpty else { return }
        turn.answer = bubble.model.answer
        petChats.add(turn, to: sprites.name)
        bubble.model.saved = petChats.all
    }

    func newPetChat() { petChats.startNew(); startPetTalk(hello: "Fresh start! What's on your mind?") }

    func openPetChat(_ id: UUID) { petChats.open(id, with: sprites.name); startPetTalk() }

    func deletePetChats() {
        let a = NSAlert()
        a.messageText = "Delete all chats with your pet?"
        a.informativeText = "They're only on this Mac, so this can't be undone."
        a.addButton(withTitle: "Delete").hasDestructiveAction = true
        a.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn else { return }
        petChats.deleteAll()
        closeBubble()
    }

    /// /new, /clear and /exit, typed in her text box.
    func run(_ c: SlashCommand) {
        bar.setText("")
        switch c {
        case .new: if talkingToPet { newPetChat() } else { closeBubble() } // the box stays open
        case .exit: setBar(.handle); closeBubble()
        }
    }

    func endPetTalk() {
        talkingToPet = false
    }

    func showAssistant() {
        bar.showAssistant(brain, name: brain == .server ? (store.string(forKey: "serverModel") ?? "your server") : brain == .apple ? "Apple AI" : brain.name)
    }

    /// Right-click on the assistant button: who it sends to, and talking to it out loud.
    func assistantMenu() -> NSMenu {
        let m = NSMenu()
        for b in Brain.allCases where b == brain || b.isSetUp(store) {
            let i = m.addItem(withTitle: b.name, action: #selector(chooseBrain), keyEquivalent: "")
            i.representedObject = b.rawValue; i.state = b == brain ? .on : .off; i.target = self
        }
        m.addItem(.separator())
        if brain.app == nil || brain.hasVoice {
            m.addItem(withTitle: "Talk to \(bar.assistantName) Out Loud", action: #selector(talkToAssistant), keyEquivalent: "").target = self
        }
        m.addItem(withTitle: "Assistant Settings…", action: #selector(openAssistants), keyEquivalent: "").target = self
        return m
    }
    @objc func openAssistants() { showSettings(tab: 1) }
    @objc func talkToAssistant() {
        endVoiceMode()
        if talkingToPet { closeBubble(); talkingToPet = false }
        if brain.app == nil { toggleVoiceMode() } else { talk() }
    }

    /// Tab in the text box: the assistant button goes to the next one you've set up. What's typed stays. With only one, Tab does nothing.
    func switchBrain(_ step: Int) {
        let all = Brain.allCases.filter { $0 == brain || $0.isSetUp(store) }
        guard all.count > 1, let i = all.firstIndex(of: brain) else { return }
        store.set(all[(i + step + all.count) % all.count].rawValue, forKey: "brain")
        brainChanged()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "The button sends to \(bar.assistantName)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    func brainChanged() {
        brain = Brain.current(store)
        let picked = store.stringArray(forKey: "picked") ?? []
        if !picked.contains(brain.rawValue) { store.set(picked + [brain.rawValue], forKey: "picked") }
        nextClaudeCheck = 0
        AccessGuide.dismiss() // it may be about the last app
        showAssistant()
        let fill = Palette(brain, dark: true).fill // the same color as this assistant's buttons everywhere else
        bar.accent = NSColor(srgbRed: Double(fill >> 16 & 255) / 255, green: Double(fill >> 8 & 255) / 255, blue: Double(fill & 255) / 255, alpha: 1)
        if !talkingToPet { closeBubble() } // a chat with her has nothing to do with it
    }

    func stopDictation() {
        dictationAttempt = nil
        dictation.stop()
        bar.listening = false
    }

    func dictate() {
        if voiceMode {
            endVoiceMode()
            return
        }
        if dictation.listening { return dictation.finish() }
        guard Advanced.isOn(.dictation, store) else { return systemDictation() }
        let attempt = UUID()
        dictationAttempt = attempt
        Task {
            // Ask first: the permission window takes the keyboard, which would close the box.
            guard await Dictation.microphoneAllowed() else {
                guard dictationAttempt == attempt else { return }
                dictationAttempt = nil
                play(.sad)
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                return
            }
            guard dictationAttempt == attempt else { return }
            dictationAttempt = nil
            compose()
            startListening()
        }
    }

    func toggleVoiceMode() {
        if voiceMode {
            endVoiceMode()
            return
        }
        stopDictation()
        let attempt = UUID()
        dictationAttempt = attempt
        Task {
            guard await Dictation.microphoneAllowed() else {
                guard dictationAttempt == attempt else { return }
                dictationAttempt = nil
                play(.sad)
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                return
            }
            guard dictationAttempt == attempt else { return }
            dictationAttempt = nil
            compose()
            voiceMode = true
            voiceModeSession = UUID()
            bar.voiceMode = true
            if speakVoiceReplies {
                let voice = CharacterVoices.voice(for: store.string(forKey: "pet"), in: store)
                Task { await speaker.voices.prepare(voice) }
            }
            startVoiceListening()
        }
    }

    func endVoiceMode() {
        voiceTurnTimer?.invalidate()
        voiceTurnTimer = nil
        voiceModeSession = nil
        speaker.stop()
        if voiceMode { voiceMode = false }
        if bar.voiceMode { bar.voiceMode = false }
        bar.statusHint = nil
        stopDictation()
    }

    func startVoiceListening(file: URL? = nil) {
        guard voiceMode, bar.mode == .compose, let session = voiceModeSession else { return }
        voiceTurnTimer?.invalidate()
        voiceTurnTimer = nil
        bar.statusHint = nil
        bar.setText("")
        let choice = DictationEngine.selected(store)
        dictation.onLevel = { [weak self] level in self?.bar.meter(level) }
        dictation.onText = { [weak self] heard in
            guard let self, self.voiceMode, self.voiceModeSession == session else { return }
            self.bar.setText(heard)
            let trimmed = heard.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                self.scheduleVoiceTurnCommit(after: 1.6, session: session)
            }
        }
        dictation.onEndOfTurn = { [weak self] in
            guard let self, self.voiceMode, self.voiceModeSession == session else { return }
            let trimmed = self.bar.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                self.scheduleVoiceTurnCommit(after: choice == .tiny ? 0.5 : 0.9, session: session)
            }
        }
        bar.micIsOn = false
        bar.listening = true
        dictation.onReady = { [weak self] in
            guard let self, self.voiceMode, self.voiceModeSession == session else { return }
            self.bar.micIsOn = true
        }
        dictation.onTranscribing = { [weak self] in
            guard let self, self.voiceMode, self.voiceModeSession == session else { return }
            self.bar.transcribing()
        }
        dictation.start(file: file, choice: choice,
                        vocabulary: store.string(forKey: "tinyVocabulary") ?? "")
    }

    private func scheduleVoiceTurnCommit(after delay: TimeInterval, session: UUID) {
        voiceTurnTimer?.invalidate()
        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.voiceMode, self.voiceModeSession == session else { return }
                self.commitVoiceTurn()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        voiceTurnTimer = t
    }

    private func commitVoiceTurn() {
        voiceTurnTimer?.invalidate()
        voiceTurnTimer = nil
        guard voiceMode, let session = voiceModeSession else { return }
        let text = bar.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stopDictation()
        bar.statusHint = "Thinking…"
        ask(text) { [weak self] answer, problem in
            guard let self, self.voiceMode, self.bar.mode == .compose, self.voiceModeSession == session else { return }
            if problem != nil {
                self.endVoiceMode()
                return
            }
            if self.speakVoiceReplies, let answer, !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.bar.statusHint = "Speaking…"
                let voice = CharacterVoices.voice(for: self.store.string(forKey: "pet"), in: self.store)
                self.speaker.speak(answer, voice: voice) { [weak self] in
                    guard let self, self.voiceMode, self.bar.mode == .compose, self.voiceModeSession == session else { return }
                    self.startVoiceListening()
                }
            } else {
                self.startVoiceListening()
            }
        }
    }

    /// macOS's own Dictation, into her text box. It needs no permission from Code Cat.
    /// It types into the app in front, so she comes to the front first.
    func systemDictation() {
        compose()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(bar.field)
        if !NSApp.sendAction(Selector(("startDictation:")), to: nil, from: self) {
            say("Press the Dictation key, or Fn twice, to talk into my box. Dictation is in System Settings > Keyboard.")
        }
    }

    func startListening(file: URL? = nil) {
        dictation.onLevel = { [weak self] level in self?.bar.meter(level) }
        let before = bar.field.stringValue.trimmingCharacters(in: .whitespaces)
        dictation.onText = { [weak self] heard in self?.bar.setText(before.isEmpty ? heard : before + " " + heard) }
        dictation.onEndOfTurn = {}
        bar.statusHint = nil
        bar.micIsOn = false
        bar.listening = true
        dictation.onReady = { [weak self] in self?.bar.micIsOn = true }
        dictation.onTranscribing = { [weak self] in self?.bar.transcribing() }
        dictation.start(file: file, choice: DictationEngine.selected(store),
                        vocabulary: store.string(forKey: "tinyVocabulary") ?? "")
    }

    func talk() {
        setBar(.handle)
        play(.waiting, loop: true)
        if brain == .siri {
            // Opening Siri itself starts it listening.
            guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.siri.launcher") else { return finish(.failed) }
            NSWorkspace.shared.openApplication(at: u, configuration: .init()) { [weak self] app, _ in
                DispatchQueue.main.async { self?.finish(app == nil ? .failed : .done) }
            }
            return
        }
        guard let app = brain.app else { return finish(.failed) }
        guard app.canPress else { // pressing its voice button for them needs Paste and send for you
            return app.openChat { [weak self] ok in
                guard let self else { return }
                self.play(ok ? .wave : .sad)
                self.say(ok ? "\(app.name) is open. Click its voice button to start talking." : "I couldn't open \(app.name).")
            }
        }
        app.voice { [weak self] in self?.finish($0, voiceIn: app.name) }
    }

    func finish(_ o: DesktopApp.Outcome, voiceIn name: String = "Siri") {
        play(o == .done ? .jump : .sad)
        switch o {
        case .done: break
        case .failed: say("I couldn't open \(name).")
        case .openedOnly: say("I couldn't find the voice button in \(name). It's open, so you can start voice there yourself.")
        }
    }

    /// Turns on one Advanced feature, and only then asks the Mac for its permission.
    func turnOn(_ f: Advanced.Feature) {
        store.set(true, forKey: f.rawValue)
        Advanced.noteAsked(f, store)
        nextCallCheck = 0
        switch f {
        case .press: if !(brain.app ?? .claude).trusted { askForAccess() }
        case .screen: if !Advanced.allowed(.screen) { askForScreen() }
        case .dictation: if !Advanced.allowed(.dictation) { Task { _ = await Dictation.microphoneAllowed() } } // the Mac's own question
        case .music: break // the Mac asks the first time she listens
        case .browse: askBrowser() // the Mac asks about the browser in front, or one that's open
        case .terminal: break // the Mac asks the first time a command looks in Desktop, Documents or Downloads
        case .actions: break // the Mac asks about System Events the first time she switches Dark Mode
        case .read, .hands: if !AX.everywhere { askForHands() } // she works in whatever app they're in
        }
    }

    /// For Read what's on screen and Click and type for you: the Mac's own question, then the Accessibility list with a card beside it.
    func askForHands() {
        AX.askForEverywhere()
        askForAccess(to: nil, to: "work in your apps")
    }

    /// Opens the right page of System Settings, with a card beside it showing what to switch on.
    func askForAccess() {
        askForAccess(to: brain.app ?? .claude, to: "press Send for you")
    }
    func askForAccess(to app: DesktopApp?, to job: String) {
        AccessGuide.show(for: app, to: job, cat: sprites.hasGaze ? sprites.gaze(14) : sprites.frame(.idle, 0)) { [weak self] in self?.play(.jump) }
    }

    // MARK: Animation

    func play(_ a: Anim, loop: Bool = false, times: Int = 1) {
        dozing = false; scene = nil; repeats = times; blinkEnds = nil
        anim = a; loops = loop; frame = 0; gaze = nil; glance = nil; pose = nil; strokes = Petting(); eyesShut = false; turnStep = 0; turningBack = nil
        nextFrame = now + sprites.pace(a)
        show(sprites.frame(a, 0))
    }

    /// Plays a strip once, or keeps repeating it from `loopFrom`. False if this pet has no art for it.
    @discardableResult
    func act(_ name: String, _ strip: Sprites.Strip?, loopFrom: Int? = nil) -> Bool {
        guard let strip, !strip.isEmpty else { return false }
        sit()
        scene = Scene(name: name, strip: strip, loopFrom: loopFrom)
        nextFrame = now + strip[0].time
        show(strip[0].image)
        return true
    }

    /// A yawn, then she curls up. Pets without that art just close their eyes.
    func fallAsleep() {
        if let down = sprites.lieDown, let sleep = sprites.asleep {
            if isCalm { act("asleep", [sleep[0]], loopFrom: 0) }
            else { let before = (sprites.yawn ?? []) + down; act("asleep", before + sleep, loopFrom: before.count) }
        } else { show(sprites.eyesClosed) }
        dozing = true
    }

    func wake() {
        let curled = scene.map { $0.at >= ($0.loopFrom ?? 0) } ?? false
        if curled, !isCalm, act("getting up", sprites.getUp) { return }
        play(.idle) // a slow blink, and she's up
    }

    func show(_ image: CGImage, petting: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.contents = image
        sprite.transform = CATransform3DIdentity; sprite.anchorPoint = CGPoint(x: 0.5, y: 0.5) // carrying swings her from the scruff
        sprite.shadowRadius = 3 * scale * shrunk
        sprite.shadowOffset = CGSize(width: 0, height: -2 * scale * shrunk)
        // The petting art is drawn slightly larger and to the left; this lines her body up with the other frames.
        let s = catSize
        sprite.frame = petting ? CGRect(x: s.width * 17 / 192, y: s.height * 0.011, width: s.width * 0.97, height: s.height * 0.97)
                               : CGRect(origin: .zero, size: s)
        CATransaction.commit()
    }

    /// Turns back to you through the in-between frames, or behind a quick blink where there are none.
    func faceForward() {
        if turnStep > 0 { return sit() }
        if let g = gaze, case let between = sprites.turn(to: g), !between.isEmpty {
            gaze = nil
            turningBack = between.reversed()
            return
        }
        guard sprites.count(.idle) > 4 else { return sit() }
        play(.idle)
        frame = 2; blinkEnds = 5
        nextFrame = now + 0.07
        show(sprites.eyesClosed)
    }

    func sit() {
        dozing = false; scene = nil; eyesShut = false; blinkEnds = nil; turnStep = 0; turningBack = nil
        anim = nil; gaze = nil; glance = nil; pose = nil
        nextFidget = now + .random(in: 2.5...6)
        show(sprites.frame(.idle, 0))
    }

    /// Starts a look around: one to three spots, never straight down.
    func lookAround() {
        glance = ([1, 2, 3, 4, 5, 11, 12, 13, 14, 15].randomElement()!, now + .random(in: 0.9...2.2), .random(in: 0...2))
    }

    /// Where she's glancing now, moving on to the next spot when it's time.
    func glanceDirection(_ t: Double) -> Int? {
        guard let g = glance else { return nil }
        if t < g.until { return g.direction }
        guard g.more > 0 else { glance = nil; return nil }
        // Short turns only, and back the other way rather than down past her feet.
        let turn = Int.random(in: 2...4) * (Bool.random() ? 1 : -1)
        var d = (g.direction + turn + 16) % 16
        if (6...10).contains(d) { d = (g.direction - turn + 16) % 16 }
        glance = (d, t + .random(in: 0.8...2.0), g.more - 1)
        return d
    }

    func tick(mouse: CGPoint = NSEvent.mouseLocation) {
        let t = now
        if !carried, carry != nil { letGo() }
        if tucking { return } // mid-hop into the menu bar
        checkClaude(t)
        checkFullScreen(t)
        updateDropTarget(t, mouse: mouse)
        updateSize(min(max(t - lastSize, 0), 0.1)); lastSize = t
        if let b = workBubble { bubble.place(feet: b.feet, cat: b.cat, in: screenArea(at: b.feet)) }
        else { bubble.place(feet: paws, cat: catSize, in: screenArea, avoid: bar.frame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)) }
        updateThought(t)
        updateToy(t)
        updateGoingHome(t)
        updateUpdates(t)
        if hidden { ear = nil; earFor = nil; return }
        if isCalm, !carried, anim == nil, run == nil, pose == nil, scene == nil || dozing, testClock == nil {
            restingTick += 1 // a third as much work while she's just sitting
            if restingTick % 3 != 0 { return }
        }
        if mouse != lastMouse { lastMouse = mouse; mouseMoved = t }
        updateHover(mouse, t)
        let stroke = demoStroke(t)
        if stroke != nil, !strokes.active { strokes.begin(at: t) }
        let petted = updatePetting(stroke ?? mouse, t)
        purr.set(petted && (store.bool(forKey: "purr") || stroke != nil) && testClock == nil)
        updateReactions(t)
        updateCall(t)
        updateBrowsing(t)
        if petted { lastTick = t; return }
        updateRunning(t)
        updateRoaming(t, mouse: mouse)
        if carried { return updateCarry(t) }

        // During a voice conversation, keep her attention on you through both turns.
        let inConversation = talkingToPet && voiceMode && !carried && run == nil
        if inConversation {
            glance = nil
            if scene != nil || dozing || (anim != nil && anim != .idle) { sit() }
        }

        if let a = anim {
            guard t >= nextFrame else { return }
            frame += 1
            if let end = blinkEnds, frame >= end { return sit() }
            nextFrame = t + (blinkEnds == nil ? sprites.pace(a) : 0.07)
            if frame < sprites.count(a) * repeats || loops { show(sprites.frame(a, frame)) } else { sit() }
            return
        }

        if var s = scene {
            guard t >= nextFrame else { return }
            s.at += 1
            if s.at == s.strip.count {
                guard let l = s.loopFrom else { return sit() }
                s.at = l
            }
            scene = s
            nextFrame = t + s.strip[s.at].time
            return show(s.strip[s.at].image)
        }
        if dozing { return }
        if let w = watch, t > w.until { watch = nil }
        let target = sprites.hasGaze && !inConversation ? bar.caretOnScreen ?? watch?.point ?? (t - mouseMoved < 2.5 && !isDancing ? mouse : nil) : nil
        if target != nil || isDancing { glance = nil } // something real to watch
        if let want = target.map({ direction(to: $0) }) ?? glanceDirection(t) {
            guard t >= nextGaze, want != gaze else { return }
            turningBack = nil
            if gaze == nil {
                let between = sprites.turn(to: want)
                if turnStep < between.count {
                    turnStep += 1
                    nextGaze = t + 0.045
                    return show(between[turnStep - 1])
                }
                if between.isEmpty, !eyesShut { // no in-between art: hide the jump with a blink
                    eyesShut = true
                    nextGaze = t + 0.06
                    return show(sprites.eyesClosed)
                }
            }
            eyesShut = false; turnStep = 0
            // Turn through the directions in between rather than snapping.
            var g = want
            if let from = gaze {
                let d = (want - from + 24) % 16 - 8
                g = (from + (abs(d) <= 1 ? d : d.signum()) + 16) % 16
            }
            gaze = g
            nextGaze = t + (glance == nil ? 0.035 : 0.07) // her own glances are lazier
            show(sprites.gaze(g))
        } else if let back = turningBack {
            guard t >= nextGaze else { return }
            guard let next = back.first else { return sit() }
            turningBack = Array(back.dropFirst())
            nextGaze = t + 0.045
            show(next)
        } else if gaze != nil || eyesShut || turnStep > 0 {
            faceForward()
        } else if isDancing && !inConversation {
            dance(t)
        } else if groove.shown != nil {
            groove.shown = nil
            sit()
        } else if t >= nextFidget {
            if inConversation { return play(.idle) } // a slow blink and a small ear movement
            if !waiting.isEmpty { return play(.waiting, times: 2) }
            if secondsAway() > 300 { return fallAsleep() }
            if isCalm { return play(.idle) }
            if !working.isEmpty, Bool.random() { return play(.paw, times: 2) } // busy paws while Claude works
            switch Int.random(in: 0..<12) {
            case 0: play(.paw)
            case 1: play(.curious)
            case 2...5 where sprites.hasGaze: lookAround()
            case 6: if !act("licking", sprites.lick(times: .random(in: 2...4))) { play(.idle) }
            case 7: if !act("yawning", sprites.yawn) { play(.idle) }
            default: play(.idle) // blink
            }
        }
    }

    /// Returns true while she's being petted.
    func updatePetting(_ mouse: CGPoint, _ t: Double) -> Bool {
        let f = cat.frame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
        let busy = carried || (anim != nil && loops)
        let onHer = f.insetBy(dx: f.width * 0.12, dy: 0).contains(mouse)
        let spot = CGPoint(x: (mouse.x - f.minX) / f.width, y: (mouse.y - f.minY) / f.height)
        strokes.update(!busy && onHer ? spot : nil, at: t)
        guard strokes.active else {
            if pose != nil { play(.idle) } // a slow blink, then back to normal
            return false
        }
        let starting = pose == nil
        if starting {
            anim = nil; scene = nil; dozing = false; gaze = nil; glance = nil
            beat = 0; nextBeat = t + 0.28
            eyesClosed = false; nextEyes = t + 0.4; nextPose = 0
            if bar.mode == .buttons { setBar(.handle) }
        }
        var changed = starting
        let want = Petting.pose(at: spot, extras: sprites.hasMorePetting)
        if want != pose, t >= nextPose { pose = want; nextPose = t + 0.4; changed = true }
        if t >= nextEyes {
            // Mostly blissed out, with a peek now and then.
            eyesClosed.toggle()
            nextEyes = t + (eyesClosed ? .random(in: 1.6...3.2) : .random(in: 0.4...0.8))
            changed = true
        }
        if t >= nextBeat { beat += 1; nextBeat = t + 0.28; changed = changed || pose?.angle.isExtra == true }
        if changed, let pose { show(sprites.pet(pose, eyesClosed: eyesClosed, beat: beat), petting: sprites.hasPettingArt && !pose.angle.isExtra) }
        return true
    }

    /// 0...15 clockwise from straight up, or nil if it's right on her face.
    func direction(to p: CGPoint) -> Int? {
        let head = CGPoint(x: feet.x, y: paws.y + catSize.height * 0.66)
        let dx = p.x - head.x, dy = p.y - head.y
        guard hypot(dx, dy) > catSize.width * 0.3 else { return nil }
        let turns = atan2(dx, dy) / (2 * .pi)
        return (Int((turns * 16).rounded()) + 16) % 16
    }

    func updateHover(_ mouse: CGPoint, _ t: Double) {
        guard !dragging else { return }
        let origin = panel.frame.origin
        let onCat = cat.frame.insetBy(dx: catSize.width * 0.17, dy: catSize.height * 0.04).offsetBy(dx: origin.x, dy: origin.y).contains(mouse)
        let onBar = bar.frame.insetBy(dx: -6, dy: -6).offsetBy(dx: origin.x, dy: origin.y).contains(mouse)
        // Everything else in the window lets clicks through to whatever is underneath.
        let through = !(onCat || onBar)
        if panel.ignoresMouseEvents != through { panel.ignoresMouseEvents = through }

        if bar.mode == .handle, onCat || onBar, pose == nil, run == nil, NSEvent.pressedMouseButtons == 0 {
            setBar(.buttons)
        } else if bar.mode == .buttons {
            if onCat || onBar { hoverLost = nil }
            else if let h = hoverLost { if t - h > 0.4 { setBar(.handle) } }
            else { hoverLost = t }
        } else if lift > 0, bar.mode == .handle, !strokes.active { layoutBar(animated: true) } // petted, and now back down
    }

    func windowDidResignKey(_ n: Notification) {
        if bar.mode == .compose { setBar(.handle) } // the draft stays for next time
    }

    // MARK: Menu

    func menu() -> NSMenu {
        let m = NSMenu()
        fill(m)
        return m
    }

    func fill(_ m: NSMenu, fromMenuBar: Bool = false) {
        func add(_ title: String, _ action: Selector, _ on: Bool = false, to menu: NSMenu, tag: Int = 0) {
            let i = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self; i.state = on ? .on : .off; i.tag = tag
        }
        if fromMenuBar, tucked {
            add("Show \(sprites.name)", #selector(showFromMenuBar), to: m)
            m.addItem(.separator())
            add("Settings…", #selector(openSettings), to: m)
            m.addItem(.separator())
            add("Support the Developer…", #selector(supportDeveloper), to: m)
            add("Quit Code Cat", #selector(quit), to: m)
            return dress(m)
        }
        if fromMenuBar {
            add("Come Sit Up Here", #selector(sitUpTop), to: m)
            m.addItem(.separator())
        }
        if canAskForThought { add("Any Thoughts?", #selector(askForThought), to: m) }
        add("Talk to \(sprites.name)…", #selector(talkToPet), to: m)
        if !memories.all.isEmpty { add("What I Remember…", #selector(showMemories), to: m) }
        if Reach.busy { add("Stop", #selector(stopTask), to: m) }
        if canExplain { add("What's This?", #selector(explainFrontWindow), to: m) }
        if Advanced.ready(.hands, store) || teacher.recording {
            let lessons = NSMenu(), saved = Lessons.saved()
            for l in saved {
                add(l.name, #selector(runLesson(_:)), to: lessons)
                lessons.items.last?.representedObject = l.id.uuidString
            }
            if !saved.isEmpty { lessons.addItem(.separator()) }
            add(teacher.recording ? "Done Teaching" : "Teach Me Something…", #selector(toggleTeaching), to: lessons)
            if !saved.isEmpty {
                let forget = NSMenu()
                for l in saved {
                    add(l.name, #selector(forgetLesson(_:)), to: forget)
                    forget.items.last?.representedObject = l.id.uuidString
                }
                lessons.addItem(withTitle: "Forget", action: nil, keyEquivalent: "").submenu = forget
            }
            m.addItem(withTitle: "Lessons", action: nil, keyEquivalent: "").submenu = lessons
        }
        if !watchers.all.isEmpty {
            let watching = NSMenu()
            for w in watchers.all {
                add(w.kept == nil ? "Stop Watching \(w.says)" : "Cancel \(w.says)", #selector(stopWatch(_:)), to: watching)
                watching.items.last?.representedObject = w.id.uuidString
            }
            if watchers.all.count > 1 { watching.addItem(.separator()); add("Stop All", #selector(stopAllWatches), to: watching) }
            m.addItem(withTitle: "Watching", action: nil, keyEquivalent: "").submenu = watching
        }
        m.addItem(.separator())
        if canListen {
            add("React to This Music…", #selector(listenToMusic), to: m)
            m.addItem(.separator())
        }
        if canPlay || playing != nil {
            let play = NSMenu()
            add("Throw Yarn", #selector(throwYarn), to: play)
            add("Give Treat", #selector(giveTreat), to: play)
            if playing?.toy.kind == .yarn { add("Put Yarn Away", #selector(putToyAway), to: play) }
            m.addItem(withTitle: "Play With Me", action: nil, keyEquivalent: "").submenu = play
        }
        m.addItem(withTitle: "Where Should I Sit?", action: nil, keyEquivalent: "").submenu = sitMenu()
        m.addItem(.separator())
        let brains = NSMenu()
        for b in Brain.allCases {
            add(b.name, #selector(chooseBrain(_:)), b == brain, to: brains)
            brains.items.last?.representedObject = b.rawValue
        }
        m.addItem(withTitle: "Assistant", action: nil, keyEquivalent: "").submenu = brains
        let pets = NSMenu()
        let chosen = store.string(forKey: "pet")
        add(PetShelf.name(nil, in: store), #selector(choosePet(_:)), chosen == nil, to: pets)
        for (heading, list) in [("", PetShelf.builtIn()), ("Your Pets", PetShelf.added()), ("From ChatGPT", PetShelf.fromChatGPT())] where !list.isEmpty {
            if !heading.isEmpty { pets.addItem(.sectionHeader(title: heading)) }
            for e in list {
                add(PetShelf.name(e, in: store), #selector(choosePet(_:)), chosen == e.sheet.path, to: pets)
                pets.items.last?.representedObject = e
            }
        }
        pets.addItem(.separator())
        add("Make or Find Your Pet…", #selector(openWelcome), to: pets)
        add("Add Pet…", #selector(addPet), to: pets)
        if chosen != nil { add("Share \(sprites.name)…", #selector(sharePet), to: pets) }
        add("Change Voice…", #selector(changeVoice), to: pets)
        add("Write New Thoughts…", #selector(writeThoughts), to: pets)
        if brain == .claude { add("Put on Your iPhone…", #selector(openPhone), to: pets) }
        add("Show Pets in Finder", #selector(showPets), to: pets)
        m.addItem(withTitle: "Choose Pet", action: nil, keyEquivalent: "").submenu = pets
        m.addItem(.separator())
        if !waiting.isEmpty { add("Show Waiting Session", #selector(showWaiting), to: m) }
        // Only when there's something to get. Checking by hand is in Settings > Updates.
        if let r = updates.newer { add("Update to \(r.version)…", #selector(checkForUpdates), to: m) }
        if brain == .ollama { add("Unload Local Model", #selector(unloadLocalModel), to: m) }
        add("Do More…", #selector(openAdvanced), to: m)
        add("Settings…", #selector(openSettings), to: m)
        m.addItem(.separator())
        add("Support the Developer…", #selector(supportDeveloper), to: m)
        add("Hide in Menu Bar", #selector(tuckAway), to: m)
        add("Quit Code Cat", #selector(quit), to: m)
        dress(m)
    }

    /// A small icon beside each thing in her menu. Assistants get their own.
    private func dress(_ m: NSMenu) {
        let looks: [Selector: String] = [
            #selector(sitUpTop): "arrow.up.to.line", #selector(showFromMenuBar): "cat", #selector(askForThought): "ellipsis.bubble", #selector(changeVoice): "waveform", #selector(talkToPet): "text.bubble", #selector(listenToMusic): "music.note",
            #selector(throwYarn): "tennisball", #selector(giveTreat): "fish", #selector(putToyAway): "tray.and.arrow.down",
            #selector(openWelcome): "sparkles", #selector(addPet): "plus", #selector(sharePet): "square.and.arrow.up", #selector(writeThoughts): "pencil.line",
            #selector(openPhone): "iphone", #selector(showPets): "folder", #selector(showWaiting): "terminal", #selector(checkForUpdates): "arrow.down.circle",
            #selector(unloadLocalModel): "eject", #selector(openAdvanced): "wand.and.sparkles", #selector(openSettings): "gearshape",
            #selector(supportDeveloper): "heart", #selector(tuckAway): "menubar.arrow.up.rectangle", #selector(quit): "power",
            #selector(stopTask): "stop.circle", #selector(showMemories): "bookmark", #selector(explainFrontWindow): "questionmark.circle", #selector(toggleTeaching): "graduationcap",
            #selector(runLesson(_:)): "play", #selector(forgetLesson(_:)): "xmark", #selector(stopWatch(_:)): "eye.slash", #selector(stopAllWatches): "eye.slash"]
        let folders = ["Play With Me": "pawprint", "Where Should I Sit?": "macwindow", "Assistant": "bubble.left", "Choose Pet": "cat", "Lessons": "list.bullet.rectangle", "Watching": "eye", "Forget": "trash"]
        for i in m.items where i.image == nil {
            if let b = (i.representedObject as? String).flatMap(Brain.init(rawValue:)), i.action == #selector(chooseBrain(_:)) {
                i.image = (BrainArt.image(b)?.copy() as? NSImage) ?? NSImage(systemSymbolName: b.icon, accessibilityDescription: nil)
                i.image?.size = NSSize(width: 16, height: 16)
            } else if let s = i.action.flatMap({ looks[$0] }) ?? folders[i.title] { i.image = NSImage(systemSymbolName: s, accessibilityDescription: nil) }
            if let more = i.submenu, i.title != "Where Should I Sit?" { dress(more) }
        }
    }

    /// Support for whoever makes Code Cat. Only from the menu and Settings, never a pop-up.
    /// Frees the memory Ollama's model is using. It loads again the next time she's asked.
    @objc func unloadLocalModel() {
        Task {
            let inMemory = await Ollama.loaded()
            guard let model = await Ollama.current(store), inMemory.contains(model) else { return say("Nothing to unload. The model isn't in memory right now.") }
            do { try await Ollama.unload(model); play(.wave); say("Done. \(model) is out of memory until you ask me something.") }
            catch { say(error.localizedDescription) }
        }
    }

    /// The extras that each need a permission: Settings > Advanced.
    @objc func openAdvanced() {
        settings.close() // opens fresh, on the right tab
        showSettings(tab: SettingsView.Page.advanced.rawValue)
    }
    @objc func stopTask() { Reach.stop() }
    @objc func supportDeveloper() { NSWorkspace.shared.open(Support.page) }

    func resize(to size: Double) {
        let p = feet
        scale = size
        store.set(size, forKey: "scale")
        place(feet: p)
        welcome.fit(size, in: screenArea)
        sitOnGuide()
        savePosition()
        play(.wave)
    }
    @objc func askForThought() { think(anyway: true) }
    @objc func chooseBrain(_ i: NSMenuItem) {
        store.set(i.representedObject as? String, forKey: "brain")
        brainChanged()
    }
    /// The menu bar cat stays while she's tucked away in it, even with Show in the menu bar off, so there's a way back.
    func updateMenuBar() { menuBar.show(store.bool(forKey: "menuBar") || tucked) }
    @objc func openWelcome() { welcome.isOpen ? showWelcome(nil) : restartWelcome() }
    func restartWelcome() {
        store.set(true, forKey: "welcomed")
        preview(nil)
        showWelcome(WelcomeModel(brain: brain, isReady: { [store] in $0.isReady(store) }))
    }
    @objc func openPhone() {
        let m = WelcomeModel(brain: brain)
        guard m.offerPhone(sprites) else { return }
        store.set(true, forKey: "phoneOffered")
        showWelcome(m)
    }
    func showWelcome(_ m: WelcomeModel?) {
        let opening = !welcome.isOpen || m != nil
        m?.size = scale
        m?.roams = store.bool(forKey: "roam")
        if let m, m.name.isEmpty { m.name = sprites.name; m.original = sprites.name; m.gender = Gender.of(store.string(forKey: "pet"), in: store) }
        welcome.onMove = { [weak self] in self?.sitOnGuide() }
        welcome.onClose = { [weak self] in self?.guideClosed() }
        welcome.show(m, current: sprites, in: screenArea,
                     talkTo: { [weak self] in self?.store.set($0.rawValue, forKey: "brain"); self?.brainChanged() },
                     setUpServer: { [weak self] in self?.showSettings(tab: 1) },
                     resize: { [weak self] in self?.resize(to: $0) }, rename: { [weak self] in self?.rename($0) },
                     setGender: { [weak self] in self?.setGender($0) },
                     preview: { [weak self] in self?.preview($0) }, roam: { [weak self] in self?.setRoaming($0, seeing: $1) }) { [weak self] in self?.usePet($0) }
        if opening {
            untuck()
            setHidden(false)
            if home == nil { home = feet }
            sitOnGuide()
            makeRoom()
            play(.wave)
        }
    }

    /// The guide and Settings side by side, when both are open.
    func makeRoom() {
        guard let g = welcome.frame, let s = settings.frame else { return }
        let a = screenArea, gap = 16.0, x = max(a.minX, a.midX - (g.width + gap + s.width) / 2)
        settings.move(to: NSPoint(x: min(x + g.width + gap, a.maxX - s.width).rounded(), y: max(a.minY, min(g.maxY, a.maxY) - s.height)))
        welcome.slide(to: x, animate: !isCalm)
    }

    /// She stands in the top of the guide's window, as if she were part of it.
    func sitOnGuide() {
        guard home != nil, let w = welcome.frame else { return }
        stopRunning()
        move(feet: CGPoint(x: w.midX, y: w.minY + (welcome.model?.floor ?? WelcomeView.floor)))
        keepOnScreen()
    }
    /// Carried or called away: from then on she's on her own again.
    func leaveGuide() { home = nil }

    /// What was chosen in the guide. Allowing the screen can make macOS quit and reopen her, so she remembers to carry on with the guide.
    func setRoaming(_ on: Bool, seeing: Bool) {
        store.set(on, forKey: "roam")
        store.set(on && seeing, forKey: "guideWaiting")
        if on, seeing, testClock == nil { turnOn(.screen) }
    }

    /// Back after that restart: the second page, or the steps again if it isn't allowed yet.
    func resumeWelcome(canSee: @escaping () -> Bool = { Screenshot.isAllowed }) -> Bool {
        guard store.bool(forKey: "guideWaiting") else { return false }
        let m = WelcomeModel(brain: brain)
        m.canSee = canSee
        m.page = canSee() ? .start : .see
        showWelcome(m)
        return true
    }

    func guideClosed() {
        preview(nil)
        // A moment later, so it's still remembered if the guide closed because she's being restarted.
        DispatchQueue.main.async { [weak self] in if self?.welcome.isOpen == false { self?.store.removeObject(forKey: "guideWaiting") } }
        guard home != nil else { return }
        home = nil
        goToCorner() // all done
    }

    func goToCorner() {
        let a = screenArea, to = fit(CGPoint(x: a.maxX - catSize.width / 2 - 16, y: a.maxY - catSize.height - 12), in: a)
        let far = hypot(to.x - feet.x, to.y - feet.y)
        if isCalm || hidden || far < 40 { place(feet: to); return savePosition() }
        stopRunning(); sit()
        run = Run(to: { to }, speed: max(700, far / 1.2), until: now + 2) { [weak self] _ in
            self?.place(feet: to); self?.savePosition()
        }
    }

    /// An empty name brings back the one it came with.
    func rename(_ raw: String) {
        let path = store.string(forKey: "pet")
        PetShelf.setName(PetShelf.tidy(raw), path, in: store)
        sprites.name = PetShelf.name(path.flatMap { p in PetShelf.all().first { $0.sheet.path == p } }, in: store)
        cat.setAccessibilityLabel(sprites.name)
    }

    /// She or he, for whichever pet is out now.
    func setGender(_ g: Gender) { Gender.set(g, store.string(forKey: "pet"), in: store) }

    /// Shows a new pet in her place until it's chosen, or not.
    func preview(_ e: PetShelf.Entry?) {
        if let e, let s = try? PetShelf.open(e) {
            if beforePreview == nil { beforePreview = sprites }
            sprites = s
        } else if let old = beforePreview {
            sprites = old; beforePreview = nil
        } else { return }
        stopRunning()
        play(.wave)
    }
    /// The first time, unless they've already brought their own pet.
    func welcomeOnce() {
        if resumeWelcome() { return }
        guard !store.bool(forKey: "welcomed"), store.string(forKey: "pet") == nil else { return }
        openWelcome()
    }
    @objc func openSettings() { showSettings() }

    func showSettings(tab: Int = 0) {
        settings.show(store: store, actions: SettingsActions(
            brainChanged: { [weak self] in self?.brainChanged() },
            resize: { [weak self] in self?.resize(to: $0) },
            toggled: { [weak self] in self?.updateMenuBar(); self?.nextFullScreenCheck = 0; self?.nextClaudeCheck = 0; self?.nextCallCheck = 0; self?.roaming.nextLook = 0 },
            usePet: { [weak self] in self?.usePet($0) },
            voices: speaker.voices, memories: memories,
            petName: { [weak self] in self?.sprites.name ?? "" },
            rename: { [weak self] in self?.rename($0) },
            gender: { [weak self] in self.map { Gender.of($0.store.string(forKey: "pet"), in: $0.store) } ?? .unset },
            setGender: { [weak self] in self?.setGender($0) },
            demo: { [weak self] in self?.demo($0) },
            pageShown: { [weak self] in self?.settingsPage($0) },
            handChanged: { [weak self] in self?.handChanged() },
            addPet: { [weak self] in self?.addPet() }, sharePet: { [weak self] in self?.sharePet() },
            makePet: { [weak self] in self?.openWelcome() },
            restartGuide: { [weak self] in self?.restartWelcome() },
            allowAccess: { [weak self] in self?.askForAccess() }, allowScreen: { [weak self] in self?.askForScreen() },
            allowHands: { [weak self] in self?.askForHands() }, teach: { [weak self] in self?.startTeaching() },
            turnOn: { [weak self] in self?.turnOn($0) },
            updates: updates, update: { [weak self] in self?.updateNow() },
            dev: devActions), tab: tab)
        settings.onClose = { [weak self] in
            self?.leftSettings()
            guard let self, let g = welcome.frame else { return }
            welcome.slide(to: screenArea.midX - g.width / 2, animate: !isCalm)
        }
        makeRoom()
        DispatchQueue.main.async { [weak self] in self?.perchOnSettings() } // once the window is where it opens
    }

    @objc func changeVoice() { showSettings(tab: 2) }
    @objc func choosePet(_ i: NSMenuItem) { usePet(i.representedObject as? PetShelf.Entry) }
    @objc func addPet() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.codePet, .png, .webP, .zip]
        p.canChooseDirectories = true
        p.message = "Choose a pet file, or a pet's picture sheet, zip or folder"
        NSApp.activate()
        guard p.runModal() == .OK, let file = p.url else { return }
        do { usePet(try PetShelf.add(file)) } catch { complain("Can't use that pet", error) }
    }
    /// Saves the pet as a file to give to someone. Not Astra: everyone already has her.
    @objc func sharePet() {
        guard let path = store.string(forKey: "pet"), let e = PetShelf.all().first(where: { $0.sheet.path == path }) else { return }
        let p = NSSavePanel()
        p.allowedContentTypes = [.codePet]
        p.nameFieldStringValue = PetShelf.fileName(sprites.name) + ".\(PetFile.ending)"
        p.message = "Send this file to anyone with Code Cat. They double-click it to add \(sprites.name) too."
        NSApp.activate()
        guard p.runModal() == .OK, let to = p.url else { return }
        do { try PetShelf.share(e, named: sprites.name, gender: Gender.of(path, in: store), to: to); NSWorkspace.shared.activateFileViewerSelecting([to]) } catch { complain("Couldn't save \(sprites.name)", error) }
    }
    @objc func showPets() {
        try? FileManager.default.createDirectory(at: PetShelf.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(PetShelf.folder)
    }
    /// From the menu bar: over to the top right corner, just under it.
    @objc func sitUpTop() {
        guard !dragging else { return }
        untuck(); setHidden(false); leaveGuide()
        if bar.mode == .compose { setBar(.handle) }
        roaming.placed = now // you chose this spot, so she stays a while
        goToCorner()
    }
    @objc func showWaiting() { _ = openWaitingSession() }

    func usePet(_ entry: PetShelf.Entry?) {
        do {
            let new = try entry.map(PetShelf.open) ?? Sprites.astra()
            // A pet that comes with a she or he, unless they've already chosen for it.
            if let e = entry, !Gender.isSet(e.sheet.path, in: store), let g = PetShelf.cardGender(e) { Gender.set(g, e.sheet.path, in: store) }
            new.name = PetShelf.name(entry, in: store)
            new.paint(Hand(store))
            sprites = new
            beforePreview = nil
            store.set(entry?.sheet.path, forKey: "pet")
            cat.setAccessibilityLabel(sprites.name)
            stopRunning()
            play(.wave)
        } catch { complain("Can't use that pet", error) }
    }

    func complain(_ title: String, _ error: Error) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = error.localizedDescription
        NSApp.activate()
        a.runModal()
    }

    @objc func quit() { NSApp.terminate(nil) }
}
