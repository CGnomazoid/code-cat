import AppKit

final class IconButton: NSButton {
    init(_ symbol: String, _ label: String, size: CGFloat, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        let conf = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(conf)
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

/// The pill under the cat: a small handle, a few buttons on hover, or a text box.
final class Bar: NSView, NSTextFieldDelegate {
    enum Mode { case handle, buttons, compose }

    private(set) var mode = Mode.handle
    var onCompose: () -> Void = {}
    var onVoice: () -> Void = {}
    var onDictate: () -> Void = {}
    var onScreenshot: () -> Void = {}
    var onResize: () -> Void = {}
    var onSend: (String) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onType: () -> Void = {}
    var onSwitch: (_ step: Int) -> Void = { _ in }

    let field = NSTextField()
    private lazy var write = IconButton("square.and.pencil", "Write", size: 15, target: self, action: #selector(tapCompose))
    private lazy var voice = IconButton("waveform", "Talk", size: 15, target: self, action: #selector(tapVoice))
    private lazy var send = IconButton("arrow.up", "Send", size: 12, target: self, action: #selector(tapSend))
    private lazy var dictate = IconButton("mic", "Dictate", size: 15, target: self, action: #selector(tapDictate))
    private lazy var mic = IconButton("mic", "Dictate", size: 14, target: self, action: #selector(tapDictate))
    private lazy var shoot = IconButton("camera.viewfinder", "Screenshot", size: 15, target: self, action: #selector(tapScreenshot))
    private let thumb = NSImageView()
    private lazy var drop = IconButton("xmark.circle.fill", "Remove picture", size: 11, target: self, action: #selector(tapDrop))
    private let dividers = [NSView(), NSView(), NSView()]
    private let who = NSTextField(labelWithString: "") // who gets the message, once it covers the hint
    private lazy var tab = NSButton(title: "", target: self, action: #selector(tapSwitch))
    private let coral = NSColor(srgbRed: 0.85, green: 0.46, blue: 0.34, alpha: 1)

    var listening = false {
        didSet {
            mic.contentTintColor = listening ? coral : NSColor(white: 0.8, alpha: 1)
            mic.toolTip = listening ? "Stop dictating" : "Dictate"
            setHint(listening ? "Listening…" : "Ask \(askWho)")
            layoutText()
        }
    }

    func setHint(_ s: String) {
        field.placeholderAttributedString = NSAttributedString(string: s, attributes: [
            .foregroundColor: NSColor(white: 1, alpha: 0.45), .font: NSFont.systemFont(ofSize: 14)])
    }

    var askWho = "Claude" { didSet { if !listening { setHint("Ask \(askWho)") }; layoutText() } }
    /// Shows the Tab hint when there's someone else to switch to.
    var canSwitch = false { didSet { layoutText() } }
    var hasVoice = true { didSet { if hasVoice != oldValue { apply(mode) } } }

    /// A screenshot waiting to go with the message.
    var picture: CGImage? {
        didSet {
            thumb.image = picture.map { NSImage(cgImage: $0, size: .zero) }
            if !listening { setHint("Ask \(askWho)") }
            refreshSend()
            onResize()
        }
    }

    /// Turns the handle coral when a Claude Code session is waiting.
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
        setHint("Ask \(askWho)")
        mic.contentTintColor = NSColor(white: 0.8, alpha: 1)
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

        ([write, dictate, shoot, voice, mic, thumb, drop, field, who, tab, send] + dividers).forEach(addSubview)
        apply(.handle)
    }
    required init?(coder: NSCoder) { fatalError() }

    func size(_ m: Mode) -> CGSize {
        switch m {
        case .handle: return CGSize(width: 24, height: 6)
        case .buttons: return CGSize(width: hasVoice ? 155 : 118, height: 38)
        case .compose: return CGSize(width: picture == nil ? 330 : 374, height: 40)
        }
    }

    func apply(_ m: Mode) {
        mode = m
        let s = size(m)
        layer?.cornerRadius = s.height / 2
        layer?.backgroundColor = NSColor(white: m == .handle ? 0.42 : 0.19, alpha: m == .handle ? 0.75 : 0.96).cgColor
        if m == .handle, alert { layer?.backgroundColor = coral.cgColor }
        write.isHidden = m != .buttons
        voice.isHidden = m != .buttons || !hasVoice
        dictate.isHidden = m != .buttons
        shoot.isHidden = m != .buttons
        dividers.forEach { $0.isHidden = m != .buttons }
        dividers[2].isHidden = voice.isHidden
        mic.isHidden = m != .compose
        field.isHidden = m != .compose
        send.isHidden = m != .compose
        write.frame = NSRect(x: 4, y: 0, width: 36, height: 38)
        dictate.frame = NSRect(x: 41, y: 0, width: 36, height: 38)
        shoot.frame = NSRect(x: 78, y: 0, width: 36, height: 38)
        voice.frame = NSRect(x: 115, y: 0, width: 36, height: 38)
        for (i, d) in dividers.enumerated() { d.frame = NSRect(x: 40 + 37 * CGFloat(i), y: 10, width: 1, height: 18) }
        mic.frame = NSRect(x: 7, y: 5, width: 30, height: 30)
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
        thumb.frame = NSRect(x: 40, y: 7, width: 34, height: 26)
        drop.frame = NSRect(x: 66, y: 24, width: 14, height: 14)
        let left: CGFloat = shown ? 84 : 40
        tab.isHidden = !show
        who.isHidden = !show
        let end = size(.compose).width
        send.frame = NSRect(x: end - 34, y: 7, width: 26, height: 26)
        var right = end - 42
        if show {
            func width(_ s: String) -> CGFloat { who.stringValue = s; return min(ceil(who.attributedStringValue.size().width) + 6, 96) } // labels need a little slack
            if field.stringValue.isEmpty, !listening {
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
        let f = NSRect(x: left, y: 10, width: right - left, height: 20)
        if field.frame != f { field.frame = f }
    }

    func refreshSend() {
        layoutText()
        let empty = text.isEmpty && picture == nil
        send.isEnabled = !empty
        send.layer?.backgroundColor = (empty ? NSColor(white: 0.34, alpha: 1)
            : coral).cgColor
    }

    /// Where the text cursor is on screen, so the cat can watch it.
    var caretOnScreen: CGPoint? {
        guard mode == .compose, let editor = field.currentEditor() as? NSTextView else { return nil }
        let r = editor.firstRect(forCharacterRange: NSRange(location: editor.selectedRange().location, length: 0), actualRange: nil)
        guard let window, r.origin.x.isFinite, r.height > 0 else { return nil }
        let box = window.convertToScreen(convert(field.frame, to: nil))
        return CGPoint(x: min(max(r.minX, box.minX), box.maxX), y: box.midY)
    }

    @objc private func tapCompose() { onCompose() }
    @objc private func tapVoice() { onVoice() }
    @objc private func tapDictate() { onDictate() }
    @objc private func tapSwitch() { onSwitch(1) }
    @objc private func tapScreenshot() { onScreenshot() }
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
