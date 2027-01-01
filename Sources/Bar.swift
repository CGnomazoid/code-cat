import AppKit

final class IconButton: NSButton {
    /// What a right-click or Control-click offers.
    var makeMenu: (() -> NSMenu)?
    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() ?? super.menu(for: event) }

    /// `tall` fits the drawing to an exact height; symbols of one point size vary a lot.
    init(_ symbol: String, _ label: String, size: CGFloat, tall: CGFloat? = nil, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        let conf = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(conf)
        if let tall { image = image?.fitted(to: tall) }
        isBordered = false
        imagePosition = .imageOnly
        contentTintColor = NSColor(white: 0.93, alpha: 1)
        toolTip = label
        setAccessibilityLabel(label)
        self.target = target
        self.action = action
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A little round button of its own, brighter under the pointer.
    func makeRound() {
        layer?.cornerRadius = 15
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(white: 1, alpha: 0.2).cgColor
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        lit = false
    }
    /// Filled with a color while it's on, as the mic is while she listens.
    var on: NSColor? { didSet { fill() } }
    private var lit = false { didSet { fill() } }
    private func fill() { layer?.backgroundColor = (on ?? NSColor(white: 1, alpha: lit ? 0.28 : 0.13)).cgColor }
    override func mouseEntered(with event: NSEvent) { lit = true }
    override func mouseExited(with event: NSEvent) { lit = false }
    override func viewDidHide() { super.viewDidHide(); if layer?.borderWidth == 1 { lit = false } }
}

extension NSImage {
    /// Trimmed to what's drawn, then scaled to a height.
    func fitted(to height: CGFloat) -> NSImage {
        let k = 8.0, pad = 6.0 // some draw past their own bounds
        let w = Int(ceil((size.width + pad * 2) * k)), h = Int(ceil((size.height + pad * 2) * k))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return self }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        draw(in: NSRect(x: pad * k, y: pad * k, width: size.width * k, height: size.height * k))
        NSGraphicsContext.restoreGraphicsState()
        guard let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return self }
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        for y in 0..<h { for x in 0..<w where d[(y * w + x) * 4 + 3] > 60 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= x0 else { return self }
        // Rows run from the top, drawing from the bottom.
        let ink = NSRect(x: Double(x0) / k - pad, y: Double(h - 1 - y1) / k - pad, width: Double(x1 - x0 + 1) / k, height: Double(y1 - y0 + 1) / k)
        let z = height / ink.height, edge = 1.0 // room for soft edges
        let whole = size
        let out = NSImage(size: NSSize(width: ink.width * z + edge * 2, height: height + edge * 2), flipped: false) { _ in
            self.draw(in: NSRect(x: edge - ink.minX * z, y: edge - ink.minY * z, width: whole.width * z, height: whole.height * z))
            return true
        }
        out.isTemplate = true
        return out
    }
}

/// Under the cat: nothing at rest. On hover, her message box with a row of buttons below it.
/// Return sends what's in the box to her; the assistant button on the left sends the same words to Claude, ChatGPT or whoever is picked.
final class Bar: NSView, NSTextFieldDelegate {
    /// `compose` looks the same as `buttons`, with the keyboard in the box.
    enum Mode { case handle, buttons, compose }

    private(set) var mode = Mode.handle
    var onCompose: () -> Void = {}
    var onVoiceMode: () -> Void = {}
    /// The assistant button: what's in the box, or nil when it's empty.
    var onAssistant: (String?) -> Void = { _ in }
    var assistantMenu: () -> NSMenu = { NSMenu() }
    var onPet: () -> Void = {}
    var onDictate: () -> Void = {}
    var onScreenshot: () -> Void = {}
    var onSettings: () -> Void = {}
    var onSend: (String) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onType: () -> Void = {}
    var onSwitch: (_ step: Int) -> Void = { _ in }

    let field = NSTextField()
    private let glass = NSGlassEffectView() // what everything sits on
    private let well = NSView() // the message box itself
    private let pill = NSView() // behind the assistant button and its words
    private lazy var assistant = IconButton("text.bubble", "Assistant", size: 16, target: self, action: #selector(tapAssistant))
    private lazy var sendTo = NSButton(title: "", target: self, action: #selector(tapAssistant))
    private let wave = VoiceWave()
    // Fitted to their drawn shape, so they sit in the middle of their circles; symbols carry extra room below.
    private lazy var send = IconButton("arrow.up", "Send", size: 12, tall: 12, target: self, action: #selector(tapSend))
    private lazy var mic = IconButton("mic", "Dictate", size: 15, tall: 16, target: self, action: #selector(tapDictate))
    private lazy var voiceModeBtn = IconButton("waveform", "Voice mode", size: 15, tall: 16, target: self, action: #selector(tapVoiceMode))
    private lazy var shoot = IconButton("camera.viewfinder", "Add a screenshot", size: 15, tall: 16, target: self, action: #selector(tapScreenshot))
    private lazy var pet = IconButton("text.bubble", "Your chats", size: 15, tall: 16, target: self, action: #selector(tapPet))
    private lazy var gear = IconButton("gearshape", "Settings", size: 15, tall: 16, target: self, action: #selector(tapSettings))
    private let thumb = NSImageView()
    private lazy var drop = IconButton("xmark.circle.fill", "Remove picture", size: 11, target: self, action: #selector(tapDrop))

    /// The assistant's color: its button, and the mic or voice button while listening.
    var accent = NSColor(srgbRed: 0xD2 / 255, green: 0x43 / 255, blue: 0x0F / 255, alpha: 1) { didSet { refreshSend(); refreshListening() } }

    /// Off for a moment at the start, or longer while macOS downloads its speech model.
    var micIsOn = true { didSet { if listening && statusHint == nil { refreshHint() } } }

    /// Overrides the placeholder while voice mode is thinking or speaking.
    var statusHint: String? { didSet { refreshHint() } }

    var listening = false {
        didSet {
            if !listening { wave.clear() }
            refreshListening()
            refreshHint()
            if listening != oldValue { apply(mode) }
        }
    }

    var voiceMode = false {
        didSet {
            voiceModeBtn.image = NSImage(systemSymbolName: voiceMode ? "xmark" : "waveform", accessibilityDescription: nil)?.fitted(to: voiceMode ? 14 : 16)
            refreshListening()
            if !voiceMode { statusHint = nil } else { refreshHint() }
            apply(mode)
        }
    }

    private func refreshListening() {
        mic.on = listening && !voiceMode ? accent : nil
        mic.toolTip = listening ? (voiceMode ? "Switch to dictation" : "Stop dictating") : "Dictate"
        mic.setAccessibilityLabel(mic.toolTip)
        voiceModeBtn.on = voiceMode ? accent : nil
        voiceModeBtn.toolTip = voiceMode ? "End voice mode" : "Talk to \(petName) out loud"
        voiceModeBtn.setAccessibilityLabel(voiceModeBtn.toolTip)
    }

    func transcribing() {
        micIsOn = false
        mic.toolTip = "Cancel transcription"
        statusHint = "Transcribing…"
    }

    private func refreshHint() {
        setHint(statusHint ?? (listening ? (micIsOn ? "Listening…" : "Getting ready…") : voiceMode ? "Getting ready…" : "Ask \(petName)"))
    }

    func setHint(_ s: String) {
        field.placeholderAttributedString = NSAttributedString(string: s, attributes: [
            .foregroundColor: NSColor(white: 1, alpha: 0.72), .font: NSFont.systemFont(ofSize: 14)])
    }

    /// Who Return sends to.
    var petName = "your pet" {
        didSet {
            pet.toolTip = "Your chats with \(petName)"
            pet.setAccessibilityLabel(pet.toolTip)
            send.toolTip = "Send to \(petName) (Return)"
            send.setAccessibilityLabel("Send to \(petName)")
            refreshListening()
            refreshHint()
        }
    }

    /// Who the button on the left sends to.
    private(set) var assistantName = "Claude"
    private var opens = true // it has an app or website to open when the box is empty

    func showAssistant(_ brain: Brain, name: String) {
        assistantName = name
        opens = brain.app != nil
        let mark: NSImage?
        switch brain {
        case .claude:
            let url = Bundle.main.url(forResource: "claude-mark", withExtension: "png", subdirectory: "assistant-icons")
            mark = url.flatMap { NSImage(contentsOf: $0) }
        case .chatGPT:
            mark = BrainArt.image(brain)
        default:
            mark = nil
        }
        assistant.image = mark?.fitted(to: 19)
            ?? NSImage(systemSymbolName: brain.icon, accessibilityDescription: brain.name)?.fitted(to: 15)
        refreshSend()
    }

    func meter(_ level: CGFloat) { wave.push(level) }

    /// A screenshot waiting to go with the message.
    var picture: CGImage? {
        didSet {
            thumb.image = picture.map { NSImage(cgImage: $0, size: .zero) }
            refreshSend()
        }
    }

    /// A Claude Code session is waiting. Nothing is drawn for it any more; she shows it with her waiting pose.
    var alert = false

    /// Replaces the text and leaves the cursor at the end, scrolled into view.
    func setText(_ s: String) {
        field.stringValue = s
        if let e = field.currentEditor() {
            let end = NSRange(location: (s as NSString).length, length: 0)
            e.selectedRange = end
            e.scrollRangeToVisible(end)
        }
        refreshSend()
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        // Clear glass, smoked enough that white words read on a white page. Always the dark kind, since everything on it is light.
        glass.style = .clear
        glass.cornerRadius = 22
        glass.tintColor = NSColor(white: 0.08, alpha: 0.5)
        glass.appearance = NSAppearance(named: .darkAqua)
        glass.autoresizingMask = [.width, .height]
        well.wantsLayer = true
        well.layer?.cornerRadius = 17
        well.layer?.borderWidth = 1
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 15

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.textColor = .white
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        field.setAccessibilityLabel("Message")
        sendTo.isBordered = false
        sendTo.alignment = .left
        sendTo.lineBreakMode = .byTruncatingTail
        for b in [assistant, sendTo] as [NSView] { b.setAccessibilityIdentifier("assistant") }
        assistant.makeMenu = { [weak self] in self?.assistantMenu() ?? NSMenu() }
        send.layer?.cornerRadius = 13
        for b in [mic, voiceModeBtn, shoot, pet, gear] { b.contentTintColor = NSColor(white: 0.95, alpha: 1); b.makeRound() }
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 5
        thumb.layer?.masksToBounds = true
        thumb.layer?.backgroundColor = NSColor(white: 1, alpha: 0.12).cgColor
        thumb.setAccessibilityLabel("Screenshot")

        [glass, well, pill, assistant, sendTo, wave, mic, voiceModeBtn, shoot, pet, gear, thumb, drop, field, send].forEach(addSubview)
        refreshListening()
        refreshHint()
        apply(.handle)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Open, it's always one size, so nothing jumps when you click into the box or start to type.
    static let open = CGSize(width: 340, height: 82)
    func size(_ m: Mode) -> CGSize { m == .handle ? CGSize(width: 24, height: 6) : Self.open }

    func apply(_ m: Mode) {
        mode = m
        let closed = m == .handle
        layer?.cornerRadius = closed ? 3 : 22
        // At rest there's nothing under her. Hovering over her still brings up the box.
        glass.isHidden = closed
        layer?.borderWidth = closed ? 0 : 1 // a thin bright rim, so its edge shows on dark windows too
        layer?.borderColor = NSColor(white: 1, alpha: 0.22).cgColor
        glass.frame = bounds
        well.layer?.backgroundColor = NSColor(white: 0, alpha: 0.22).cgColor
        well.layer?.borderColor = NSColor(white: 1, alpha: m == .compose ? 0.42 : 0.14).cgColor
        // While she listens, her waveform takes the place of the other buttons. Dictated words can still go to the assistant.
        let dictating = listening && !voiceMode
        for v in [well, field, send, mic] { v.isHidden = closed }
        voiceModeBtn.isHidden = closed || dictating
        for v in [shoot, pet, gear] { v.isHidden = closed || voiceMode || dictating }
        for v in [assistant, pill] { v.isHidden = closed || voiceMode }
        wave.isHidden = closed || !(voiceMode || dictating)

        let end = Self.open.width
        well.frame = NSRect(x: 7, y: 41, width: end - 14, height: 34)
        send.frame = NSRect(x: end - 37, y: 45, width: 26, height: 26)
        if voiceMode {
            mic.frame = NSRect(x: 7, y: 6, width: 30, height: 30)
            wave.frame = NSRect(x: 47, y: 6, width: end - 94, height: 30)
            voiceModeBtn.frame = NSRect(x: end - 37, y: 6, width: 30, height: 30)
        } else {
            for (i, b) in [mic, voiceModeBtn, shoot, pet, gear].enumerated() {
                b.frame = NSRect(x: end - 2 - 35 * CGFloat(5 - i), y: 6, width: 30, height: 30)
            }
            if dictating { mic.frame.origin.x = end - 37 } // the one way to stop, on its own at the end; `refreshSend` fits the waveform in between
        }
        refreshSend()
    }

    private var text: String { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// What would be sent now: the words, or a few to go with a screenshot on its own.
    private var message: String? {
        text.isEmpty ? (picture == nil ? nil : "Take a look at this screenshot.") : String(text.prefix(DesktopApp.maxPrompt))
    }

    private func layoutText() {
        let shown = mode != .handle && picture != nil
        thumb.isHidden = !shown
        drop.isHidden = !shown
        thumb.frame = NSRect(x: 14, y: 45, width: 34, height: 26)
        drop.frame = NSRect(x: 40, y: 61, width: 14, height: 14)
        // Just tall enough for one line, placed so the middle of the letters is the middle of the box, where Send sits.
        let font = field.font ?? .systemFont(ofSize: 14)
        // Text draws from the top of the field, so the 2 points of slack go below, where they don't move it.
        let line = ceil(font.ascender - font.descender), slack: CGFloat = 2
        let y = (well.frame.midY - font.capHeight / 2 + font.ascender - line - slack) * 2
        let left: CGFloat = shown ? 58 : 18
        let f = NSRect(x: left, y: y.rounded() / 2, width: send.frame.minX - 8 - left, height: line + slack)
        if field.frame != f { field.frame = f }
    }

    func refreshSend() {
        layoutText()
        let empty = message == nil
        send.isEnabled = !empty
        send.contentTintColor = empty ? NSColor(white: 1, alpha: 0.6) : NSColor(white: 0.12, alpha: 1)
        send.layer?.backgroundColor = NSColor(white: empty ? 1 : 0.95, alpha: empty ? 0.18 : 1).cgColor // never the assistant's color: this one is hers

        // With something to send, the assistant button says so.
        let label = empty ? (opens ? "Open \(assistantName)" : "Ask \(assistantName)") : "Send to \(assistantName)"
        for b in [assistant, sendTo] as [NSButton] { b.toolTip = label; b.setAccessibilityLabel(label) }
        sendTo.attributedTitle = NSAttributedString(string: label, attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 12, weight: .semibold)])
        sendTo.isHidden = mode == .handle || voiceMode || empty
        let words = min(ceil(sendTo.attributedTitle.size().width) + 4, 109)
        pill.layer?.backgroundColor = accent.cgColor
        pill.frame = NSRect(x: 7, y: 6, width: sendTo.isHidden ? 30 : 30 + words + 10, height: 30)
        assistant.frame = NSRect(x: 7, y: 6, width: 30, height: 30)
        sendTo.frame = NSRect(x: 38, y: 6, width: words, height: 30)
        if !voiceMode, listening { wave.frame = NSRect(x: pill.frame.maxX + 10, y: 6, width: mic.frame.minX - pill.frame.maxX - 20, height: 30) }
    }

    /// Where the text cursor is on screen, so the cat can watch it.
    var caretOnScreen: CGPoint? {
        guard mode == .compose, let editor = field.currentEditor() as? NSTextView else { return nil }
        let r = editor.firstRect(forCharacterRange: NSRange(location: editor.selectedRange().location, length: 0), actualRange: nil)
        guard let window, r.origin.x.isFinite, r.height > 0 else { return nil }
        let box = window.convertToScreen(convert(field.frame, to: nil))
        return CGPoint(x: min(max(r.minX, box.minX), box.maxX), y: box.midY)
    }

    // Until it's clicked, the box belongs to the bar: the click has to bring the keyboard here first.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return mode == .buttons && (hit === field || hit === well) ? self : hit
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        if mode != .handle, well.frame.contains(convert(e.locationInWindow, from: nil)) { onCompose() }
    }

    @objc private func tapAssistant() { onAssistant(message) }
    @objc private func tapVoiceMode() { onVoiceMode() }
    @objc private func tapPet() { onPet() }
    @objc private func tapDictate() { onDictate() }
    @objc private func tapScreenshot() { onScreenshot() }
    @objc private func tapSettings() { onSettings() }
    @objc private func tapDrop() { picture = nil }
    @objc private func tapSend() { if let message { onSend(message) } }

    func controlTextDidChange(_ obj: Notification) { refreshSend(); onType() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.insertNewline(_:)): tapSend(); return true
        case #selector(NSResponder.cancelOperation(_:)): onCancel(); return true
        case #selector(NSResponder.insertTab(_:)): onSwitch(1); return true
        case #selector(NSResponder.insertBacktab(_:)): onSwitch(-1); return true
        default: return false
        }
    }
}

private final class VoiceWave: NSView {
    private var levels = Array(repeating: CGFloat.zero, count: 55)

    func push(_ level: CGFloat) {
        levels.removeFirst()
        levels.append(level)
        needsDisplay = true
    }

    func clear() {
        levels = Array(repeating: 0, count: levels.count)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // The newest sounds, as many as fit, in the colors picked for her bubbles.
        let shown = levels.suffix(max(1, Int(bounds.width / 4.4))), spacing = bounds.width / CGFloat(shown.count), colors = BubblePaint.shared.style.wave
        for (index, level) in shown.enumerated() {
            let c = BubbleStyle.color(colors, at: Double(index) / Double(max(1, shown.count - 1)))
            NSColor(srgbRed: Double(c >> 16 & 255) / 255, green: Double(c >> 8 & 255) / 255, blue: Double(c & 255) / 255, alpha: 1).setFill()
            let height = 2.5 + 26 * level
            let rect = NSRect(x: spacing * (CGFloat(index) + 0.5) - 1.25, y: bounds.midY - height / 2, width: 2.5, height: height)
            NSBezierPath(roundedRect: rect, xRadius: 1.25, yRadius: 1.25).fill()
        }
    }
}
