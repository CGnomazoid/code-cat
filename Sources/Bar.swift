import AppKit

final class IconButton: NSButton {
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

/// The pill under the cat: nothing at rest, a few buttons on hover, or a text box.
final class Bar: NSView, NSTextFieldDelegate {
    enum Mode { case handle, buttons, assistant, compose }

    private(set) var mode = Mode.handle
    var onCompose: () -> Void = {}
    var onVoice: () -> Void = {}
    var onVoiceMode: () -> Void = {}
    var onAssistantAction: () -> Void = {}
    var onAssistant: () -> Void = {}
    var onPetVoice: () -> Void = {}
    var onPet: () -> Void = {}
    var onDictate: () -> Void = {}
    var onScreenshot: () -> Void = {}
    var onSettings: () -> Void = {}
    var onResize: () -> Void = {}
    var onSend: (String) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onType: () -> Void = {}
    var onSwitch: (_ step: Int) -> Void = { _ in }

    let field = NSTextField()
    private lazy var assistant = IconButton("text.bubble", "Assistant", size: 16, target: self, action: #selector(tapAssistant))
    private lazy var petVoice = IconButton("waveform", "Voice mode", size: 15, tall: 16, target: self, action: #selector(tapPetVoice))
    private let wave = VoiceWave()
    private lazy var write = IconButton("square.and.pencil", "Write", size: 15, tall: 16, target: self, action: #selector(tapCompose))
    private lazy var voice = IconButton("waveform", "Talk", size: 15, tall: 16, target: self, action: #selector(tapVoice))
    private lazy var pet = IconButton("text.bubble", "Talk to your pet", size: 15, tall: 16, target: self, action: #selector(tapPet))
    // Fitted to their drawn shape, so they sit in the middle of their circles; symbols carry extra room below.
    private lazy var send = IconButton("arrow.up", "Send", size: 12, tall: 12, target: self, action: #selector(tapSend))
    private lazy var dictate = IconButton("mic", "Dictate", size: 15, tall: 16, target: self, action: #selector(tapDictate))
    private lazy var mic = IconButton("mic", "Dictate", size: 14, tall: 15, target: self, action: #selector(tapDictate))
    private lazy var voiceModeBtn = IconButton("waveform", "Voice mode", size: 14, tall: 14, target: self, action: #selector(tapVoiceMode))
    private lazy var shoot = IconButton("camera.viewfinder", "Screenshot", size: 15, tall: 16, target: self, action: #selector(tapScreenshot))
    private lazy var gear = IconButton("gearshape", "Settings", size: 15, tall: 16, target: self, action: #selector(tapSettings))
    private let thumb = NSImageView()
    private lazy var drop = IconButton("xmark.circle.fill", "Remove picture", size: 11, target: self, action: #selector(tapDrop))
    private let dividers = [NSView(), NSView(), NSView(), NSView(), NSView()]
    private let who = NSTextField(labelWithString: "") // who gets the message, once it covers the hint
    private lazy var tab = NSButton(title: "", target: self, action: #selector(tapSwitch))
    /// The color of whoever gets the message: the Send button, and the mic or voice button while listening.
    var accent = NSColor(srgbRed: 0xD2 / 255, green: 0x43 / 255, blue: 0x0F / 255, alpha: 1) {
        didSet {
            assistant.layer?.backgroundColor = accent.cgColor
            refreshSend()
            if listening && !voiceMode { mic.contentTintColor = accent }
            if voiceMode { voiceModeBtn.contentTintColor = accent }
        }
    }

    /// Off for a moment at the start, or longer while macOS downloads its speech model.
    var micIsOn = true { didSet { if listening && statusHint == nil { setHint(listeningHint) } } }
    private var listeningHint: String { micIsOn ? "Listening…" : "Getting ready…" }

    /// Overrides the placeholder while voice mode is thinking or speaking.
    var statusHint: String? {
        didSet {
            if let statusHint { setHint(statusHint) }
            else { setHint(listening ? listeningHint : "Ask \(askWho)") }
        }
    }

    var listening = false {
        didSet {
            if !listening { wave.clear() }
            mic.contentTintColor = (listening && !voiceMode) ? accent : NSColor(white: 0.8, alpha: 1)
            mic.toolTip = listening ? (voiceMode ? "Switch to dictation" : "Stop dictating") : "Dictate"
            if let statusHint { setHint(statusHint) }
            else { setHint(listening ? listeningHint : "Ask \(askWho)") }
            layoutText()
        }
    }

    var voiceMode = false {
        didSet {
            voiceModeBtn.contentTintColor = voiceMode ? accent : NSColor(white: 0.8, alpha: 1)
            voiceModeBtn.image = NSImage(systemSymbolName: voiceMode ? "xmark" : "waveform", accessibilityDescription: nil)?.fitted(to: 14)
            voiceModeBtn.toolTip = voiceMode ? "End voice mode" : "Voice mode"
            voiceModeBtn.setAccessibilityLabel(voiceModeBtn.toolTip)
            mic.contentTintColor = (listening && !voiceMode) ? accent : NSColor(white: 0.8, alpha: 1)
            mic.toolTip = listening ? (voiceMode ? "Switch to dictation" : "Stop dictating") : "Dictate"
            if !voiceMode { statusHint = nil }
            else { setHint(statusHint ?? (listening ? listeningHint : "Getting ready…")) }
            apply(mode)
            onResize()
        }
    }

    func transcribing() {
        micIsOn = false
        mic.toolTip = "Cancel transcription"
        statusHint = "Transcribing…"
    }

    func setHint(_ s: String) {
        field.placeholderAttributedString = NSAttributedString(string: s, attributes: [
            .foregroundColor: NSColor(white: 1, alpha: 0.45), .font: NSFont.systemFont(ofSize: 14)])
    }

    var askWho = "Claude" { didSet { if !listening && statusHint == nil { setHint("Ask \(askWho)") }; layoutText() } }
    /// Shows the Tab hint when there's someone else to switch to.
    var canSwitch = false { didSet { layoutText() } }
    var petName = "your pet" {
        didSet {
            pet.toolTip = "Type to \(petName)"
            pet.setAccessibilityLabel(pet.toolTip)
            petVoice.toolTip = "Talk to \(petName)"
            petVoice.setAccessibilityLabel(petVoice.toolTip)
        }
    }

    func showAssistant(_ brain: Brain) {
        assistant.toolTip = "Actions for \(brain.name)"
        assistant.setAccessibilityLabel(assistant.toolTip)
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
        assistant.layer?.backgroundColor = accent.cgColor
        assistant.layer?.cornerRadius = 15
    }

    func meter(_ level: CGFloat) { wave.push(level) }
    var hasVoice = true { didSet { if hasVoice != oldValue { apply(mode) } } }

    /// A screenshot waiting to go with the message.
    var picture: CGImage? {
        didSet {
            thumb.image = picture.map { NSImage(cgImage: $0, size: .zero) }
            if !listening && statusHint == nil { setHint("Ask \(askWho)") }
            refreshSend()
            onResize()
        }
    }

    /// A Claude Code session is waiting. Nothing is drawn for it any more; she shows it with her waiting pose.
    var alert = false { didSet { if alert != oldValue { apply(mode) } } }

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
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(white: 1, alpha: 0.16).cgColor

        for d in dividers {
            d.wantsLayer = true
            d.layer?.backgroundColor = NSColor(white: 1, alpha: 0.18).cgColor
        }

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.textColor = .white
        listening = false
        voiceMode = false
        setHint("Ask \(askWho)")
        mic.contentTintColor = NSColor(white: 0.8, alpha: 1)
        voiceModeBtn.contentTintColor = NSColor(white: 0.8, alpha: 1)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        field.setAccessibilityLabel("Message")
        send.layer?.cornerRadius = 13
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 5
        thumb.layer?.masksToBounds = true
        thumb.layer?.backgroundColor = NSColor(white: 1, alpha: 0.12).cgColor
        thumb.setAccessibilityLabel("Screenshot")

        who.font = .systemFont(ofSize: 11)
        who.textColor = NSColor(white: 1, alpha: 0.45)
        who.alignment = .right
        who.lineBreakMode = .byTruncatingTail
        tab.isBordered = false
        tab.wantsLayer = true
        tab.layer?.cornerRadius = 4
        tab.layer?.borderWidth = 1
        tab.layer?.borderColor = NSColor(white: 1, alpha: 0.18).cgColor
        tab.attributedTitle = NSAttributedString(string: "tab", attributes: [
            .foregroundColor: NSColor(white: 1, alpha: 0.38), .font: NSFont.systemFont(ofSize: 10, weight: .medium)])
        tab.toolTip = "Press Tab to ask someone else"
        tab.setAccessibilityLabel("Ask someone else")

        ([assistant, petVoice, wave, write, dictate, shoot, voice, pet, gear, mic, voiceModeBtn, thumb, drop, field, who, tab, send] + dividers).forEach(addSubview)
        apply(.handle)
    }
    required init?(coder: NSCoder) { fatalError() }

    func size(_ m: Mode) -> CGSize {
        switch m {
        case .handle: return CGSize(width: 24, height: 6)
        case .buttons: return CGSize(width: 155, height: 38)
        case .assistant: return CGSize(width: hasVoice ? 192 : 155, height: 38)
        case .compose: return CGSize(width: picture == nil ? 360 : 404, height: voiceMode ? 76 : 40)
        }
    }

    func apply(_ m: Mode) {
        mode = m
        let s = size(m)
        layer?.cornerRadius = min(22, s.height / 2)
        // At rest there's nothing under her. Hovering over her still brings up the buttons.
        layer?.backgroundColor = m == .handle ? NSColor.clear.cgColor : NSColor(white: 0.19, alpha: 0.96).cgColor
        layer?.borderWidth = m == .handle ? 0 : 1 // or its outline still shows, an empty pill under her
        let actions = hasVoice ? [write, dictate, shoot, voice] : [write, dictate, shoot]
        let buttons = m == .assistant ? [assistant] + actions : [assistant, petVoice, pet, gear]
        for button in [assistant, petVoice, pet, gear, write, dictate, shoot, voice] {
            button.isHidden = !buttons.contains(button) || (m != .assistant && m != .buttons)
        }
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: 4 + 37 * CGFloat(index), y: 0, width: 36, height: 38)
        }
        assistant.frame = NSRect(x: 7, y: 4, width: 30, height: 30)
        for (index, divider) in dividers.enumerated() {
            divider.isHidden = assistant.isHidden || index >= buttons.count - 1
            divider.frame = NSRect(x: 40 + 37 * CGFloat(index), y: 10, width: 1, height: 18)
        }
        mic.isHidden = m != .compose
        voiceModeBtn.isHidden = m != .compose
        field.isHidden = m != .compose
        send.isHidden = m != .compose
        mic.frame = NSRect(x: 7, y: 5, width: 30, height: 30)
        voiceModeBtn.frame = NSRect(x: 37, y: 5, width: 30, height: 30)
        refreshSend()
    }

    private var text: String { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Empty: "tab to switch AI". Once a message covers the hint: who gets it, then the key.
    /// The text field gives up only as much room as that needs.
    private func layoutText() {

        let show = mode == .compose && canSwitch
        let shown = mode == .compose && picture != nil
        thumb.isHidden = !shown
        drop.isHidden = !shown
        thumb.frame = NSRect(x: 70, y: 7, width: 34, height: 26)
        drop.frame = NSRect(x: 96, y: 24, width: 14, height: 14)
        let end = size(.compose).width
        wave.isHidden = mode != .compose || !voiceMode
        if !wave.isHidden {
            let left: CGFloat = shown ? 58 : 16
            thumb.frame = NSRect(x: 14, y: 42, width: 34, height: 26)
            drop.frame = NSRect(x: 40, y: 59, width: 14, height: 14)
            let transcript = NSRect(x: left, y: 44, width: end - left - 16, height: 20)
            if field.frame != transcript { field.frame = transcript }
            tab.isHidden = true
            who.isHidden = true
            mic.frame = NSRect(x: 10, y: 6, width: 30, height: 30)
            wave.frame = NSRect(x: 48, y: 6, width: end - 136, height: 30)
            send.frame = NSRect(x: end - 80, y: 8, width: 26, height: 26)
            voiceModeBtn.frame = NSRect(x: end - 44, y: 6, width: 30, height: 30)
            return
        }
        let left: CGFloat = shown ? 114 : 70
        tab.isHidden = !show
        who.isHidden = !show
        send.frame = NSRect(x: end - 34, y: 7, width: 26, height: 26)
        var right = end - 42
        if show {
            func width(_ s: String) -> CGFloat { who.stringValue = s; return min(ceil(who.attributedStringValue.size().width) + 6, 96) } // labels need a little slack
            if field.stringValue.isEmpty, !listening, !voiceMode {
                let hint = ceil(field.placeholderAttributedString?.size().width ?? 0) + 12
                var w = width("to switch AI")
                if left + hint + 28 + 4 + w > right { w = width("to switch") }
                who.alignment = .left
                who.frame = NSRect(x: right - w, y: 13, width: w, height: 14)
                tab.frame = NSRect(x: right - w - 31, y: 12, width: 28, height: 16)
                right -= w + 37
            } else {
                let w = width(askWho == "Apple Intelligence" ? "Apple" : askWho)
                who.alignment = .right
                tab.frame = NSRect(x: right - 28, y: 12, width: 28, height: 16)
                who.frame = NSRect(x: right - 34 - w, y: 13, width: w, height: 14)
                right -= w + 40
            }
        }
        // Just tall enough for one line, placed so the middle of the letters is the bar's middle, where the mic and Send sit.
        let font = field.font ?? .systemFont(ofSize: 14)
        // Text draws from the top of the field, so the 2 points of slack go below, where they don't move it.
        let line = ceil(font.ascender - font.descender), slack: CGFloat = 2
        let y = (size(.compose).height / 2 - font.capHeight / 2 + font.ascender - line - slack) * 2
        let f = NSRect(x: left, y: y.rounded() / 2, width: right - left, height: line + slack)
        if field.frame != f { field.frame = f }
    }

    func refreshSend() {
        layoutText()
        let empty = text.isEmpty && picture == nil
        send.isEnabled = !empty
        send.layer?.backgroundColor = (empty ? NSColor(white: 0.34, alpha: 1) : accent).cgColor
    }

    /// Where the text cursor is on screen, so the cat can watch it.
    var caretOnScreen: CGPoint? {
        guard mode == .compose, let editor = field.currentEditor() as? NSTextView else { return nil }
        let r = editor.firstRect(forCharacterRange: NSRange(location: editor.selectedRange().location, length: 0), actualRange: nil)
        guard let window, r.origin.x.isFinite, r.height > 0 else { return nil }
        let box = window.convertToScreen(convert(field.frame, to: nil))
        return CGPoint(x: min(max(r.minX, box.minX), box.maxX), y: box.midY)
    }

    @objc private func tapAssistant() { onAssistant() }
    @objc private func tapPetVoice() { onPetVoice() }
    @objc private func tapCompose() { onCompose() }
    @objc private func tapVoice() {
        if mode == .assistant { onAssistantAction() }
        onVoice()
    }
    @objc private func tapVoiceMode() { onVoiceMode() }
    @objc private func tapPet() { onPet() }
    @objc private func tapDictate() {
        if mode == .assistant { onAssistantAction() }
        onDictate()
    }
    @objc private func tapSwitch() { onSwitch(1) }
    @objc private func tapScreenshot() {
        if mode == .assistant { onAssistantAction() }
        onScreenshot()
    }
    @objc private func tapSettings() { onSettings() }
    @objc private func tapDrop() { picture = nil }
    @objc private func tapSend() {
        guard !text.isEmpty || picture != nil else { return }
        onSend(text.isEmpty ? "Take a look at this screenshot." : String(text.prefix(DesktopApp.maxPrompt)))
    }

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
        NSColor(srgbRed: 0.54, green: 0.86, blue: 0.95, alpha: 1).setFill()
        let spacing = bounds.width / CGFloat(levels.count)
        for (index, level) in levels.enumerated() {
            let height = 2.5 + 26 * level
            let rect = NSRect(x: spacing * (CGFloat(index) + 0.5) - 1.25, y: bounds.midY - height / 2, width: 2.5, height: height)
            NSBezierPath(roundedRect: rect, xRadius: 1.25, yRadius: 1.25).fill()
        }
    }
}
