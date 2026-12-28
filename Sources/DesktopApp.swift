import AppKit
import ApplicationServices
import OSLog

/// What she did and where it stopped, never what you wrote. In Console, search for "local.codecat".
let record = Logger(subsystem: "local.codecat", category: "steps")

/// An AI app on this Mac that she hands messages to.
/// By default she needs no permission: the message goes on the clipboard and an empty new chat opens, for them to paste and send.
/// With "Paste and send for you" on in Settings > Advanced, and Accessibility allowed, she pastes it in like a person and presses Return.
struct DesktopApp: Sendable {
    let name: String
    let bundleID: String
    /// Opens a new chat, with text if given. Nil when the app has no such link and she types instead.
    let link: (@Sendable (String?) -> String)?
    let sendButtons: [String]
    let voiceButtons: [String]
    /// The web page path of a fresh chat, when the app shows one.
    var newChatPath: String?

    static let claude = DesktopApp(
        name: "Claude", bundleID: "com.anthropic.claudefordesktop",
        link: { "claude://claude.ai/new?surface=chat" + ($0.map { "&q=" + encode($0) } ?? "") },
        sendButtons: ["Send message"], voiceButtons: ["Use voice mode"], newChatPath: "/new")
    static let chatGPT = DesktopApp(
        name: "ChatGPT", bundleID: "com.openai.codex",
        link: { "codex://new" + ($0.map { "?prompt=" + encode($0) } ?? "") },
        sendButtons: ["Send", "Send message"], voiceButtons: ["Start voice", "Start Voice", "Start voice chat"])
    static let siri = DesktopApp(name: "Siri AI", bundleID: "com.apple.campo", link: nil, sendButtons: [], voiceButtons: [])

    static let maxPrompt = 14_336 // Claude's own limit for link text

    /// Where the Advanced switch is read. Her own settings, so the self-check's stay apart.
    nonisolated(unsafe) static var settings: UserDefaults = .standard

    /// `openedOnly` says how far she got.
    enum Outcome: Equatable { case done, openedOnly(Stop), failed }
    enum Stop: String { case notAllowed = "left on the clipboard for you to paste", noWindow = "couldn't see the app's window", noMessage = "didn't find the message in its box"
        case notFront = "the app went to the back", leftForYou = "left it for you to send", pastedUnseen = "pasted at the cursor but couldn't check it"
        case noPicture = "the picture didn't show up", noButton = "didn't find the button", notNew = "the new chat didn't load" }

    /// Whether she presses keys and buttons in this app: turned on in Settings > Advanced, and allowed by the Mac.
    var canPress: Bool { Self.settings.bool(forKey: "advPress") && trusted }

    /// Whether the Mac lets her press buttons in this app. From macOS 27.3 people can allow single apps. Never asks.
    var trusted: Bool {
        guard AXIsProcessTrusted() else { return false }
        guard #available(macOS 27.3, *) else { return true }
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleID] as CFDictionary)
    }

    /// Strict encoding: "+" and "&" must not survive as query syntax.
    static func encode(_ s: String) -> String {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: safe) ?? ""
    }

    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }
    /// A new chat on the web, for when the app isn't on this Mac.
    var website: URL? {
        switch bundleID {
        case Self.claude.bundleID: URL(string: "https://claude.ai/new")
        case Self.chatGPT.bundleID: URL(string: "https://chatgpt.com/")
        default: nil
        }
    }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// Hands a message over the way a person would: opens a new, empty chat, pastes the words and then each picture
    /// into its box, and presses Return. Nothing comes in through the link, so Claude doesn't show its warning
    /// about prompts sent from other apps. Whatever was on the clipboard goes back once she's done.
    /// Without "Paste and send for you" she presses nothing: a link opens a new chat with the words filled in,
    /// any screenshot is left on the clipboard, and she ends with `.openedOnly(.notAllowed)` so they're told to press ⌘V and Return.
    /// The clipboard isn't put back that way, since reading it first would make the Mac ask about pasting.
    /// With `autoSend` off she stops before Return and says so with `.leftForYou`.
    func send(_ prompt: String, pictures: [CGImage] = [], autoSend: Bool = true, then: @escaping (Outcome) -> Void) {
        guard canPress else {
            // The link fills in the words, so they always arrive (Claude shows its warning about outside prompts).
            // A screenshot waits on the clipboard for ⌘V. Siri has no link, so its words go on the clipboard instead.
            let board = NSPasteboard.general
            if link == nil { board.clearContents(); board.setString(prompt, forType: .string) }
            else if let png = pictures.first.flatMap(Screenshot.png) { board.clearContents(); board.setData(png, forType: .png) }
            return open(link == nil ? nil : prompt, then: then) { _, _, _ in .done }
        }
        let loan = ClipboardLoan()
        let pngs = pictures.compactMap(Screenshot.png)
        let feed = Feed()
        let tries = pngs.isEmpty ? 2 : 4 // pictures can take a while to upload before Return takes
        open(nil, limit: pngs.isEmpty ? 15 : 35, then: { outcome in
            // A picture that never showed up stays on the clipboard, so ⌘V there adds it.
            if outcome != .openedOnly(.noPicture) { loan.giveBack() }
            then(outcome)
        }) { snap, waited, pid in
            // Keys only ever go to the app in front, so wait for it, and stop if they switch away.
            guard Self.isFront(pid) else {
                if waited < 4 { Self.bringForward(pid); return .wait(.noWindow) }
                return .give(feed.step == 0 ? .noWindow : .notFront)
            }
            // The words: pasted into the new chat's box, never into the chat that was open before.
            if feed.step == 0 {
                if !feed.pasted {
                    let page = snap.page
                    if let new = newChatPath, page.path != new, page.path != nil || waited < 3 {
                        return waited > 8 ? .give(.notNew) : .wait(page.isEmpty ? .noWindow : .notNew)
                    }
                    if let box = page.messageBox {
                        // Seen on two looks a moment apart, so a chat that's still loading doesn't wipe what she pastes.
                        // Claude's page says when its new chat is up, so it needs less of a wait.
                        guard let seen = feed.seenAt else { feed.seenAt = waited; return .wait(.noMessage) }
                        guard waited - seen >= (newChatPath == nil ? 0.6 : 0.15) else { return .wait(.noMessage) }
                        box.focus()
                        if link == nil { box.type(prompt) } // Siri's box takes typing
                        else {
                            DispatchQueue.main.sync { loan.put(prompt) }
                            guard Self.paste() else { return .wait(.noMessage) }
                        }
                        feed.box = box; feed.pasted = true; feed.at = waited
                        return .wait(.noMessage)
                    }
                    // Some apps never name their message box. After a few seconds she pastes where the app's own cursor is,
                    // as a person would, and checks afterwards.
                    guard link != nil, waited > (page.isEmpty ? 6 : 3) else { return .wait(page.isEmpty ? .noWindow : .noMessage) }
                    DispatchQueue.main.sync { loan.put(prompt) }
                    guard Self.paste() else { return .wait(.noMessage) }
                    record.notice("\(name, privacy: .public): no message box found (\(page.fields.count) fields, \(page.buttons.count) buttons), pasted at the cursor")
                    feed.blind = true; feed.pasted = true; feed.at = waited
                    return .wait(.noMessage)
                }
                // Did it land? The box itself first, which is quick; the whole window only if that doesn't say.
                if let box = feed.box, Page.has(box.text, prompt) { feed.step = 1 }
                else if let f = snap.focused, Page.has(f.text, prompt) { feed.box = f; feed.step = 1 }
                else if let n = snap.page.holder(prompt) { feed.box = n; feed.step = 1 }
                else {
                    let since = waited - feed.at
                    if since > 1.5, let t = feed.box?.text, !t.allSatisfy(\.isWhitespace) {
                        feed.step = 1 // something's in the box, just not readable as her words
                    } else if since > 2.5, !feed.retried, !feed.blind {
                        // Pasted while the chat was still loading, and wiped: once more, into the box as it is now.
                        feed.retried = true
                        let box = snap.page.messageBox ?? feed.box
                        box?.focus(); feed.box = box; feed.at = waited
                        if link == nil { box?.type(prompt) }
                        else { DispatchQueue.main.sync { loan.put(prompt) }; Self.paste() }
                        return .wait(.noMessage)
                    } else if since > 5 {
                        let page = snap.page
                        record.notice("\(name, privacy: .public): pasted but couldn't read it back (box \(feed.box?.role ?? "none", privacy: .public), \(page.fields.count) fields, path known \(page.path != nil))")
                        return .give(feed.blind ? .pastedUnseen : .noMessage)
                    } else { return .wait(.noMessage) }
                }
                feed.pasted = false
            }
            // Each picture, one at a time, waiting for its thumbnail before the next.
            if feed.step <= pngs.count {
                if !feed.pasted {
                    feed.box?.focus()
                    DispatchQueue.main.sync { loan.put(png: pngs[feed.step - 1]) }
                    feed.before = snap.page.extras
                    guard Self.paste() else { return .wait(.noPicture) }
                    feed.pasted = true; feed.at = waited
                    return .wait(.noPicture)
                }
                guard snap.page.extras > feed.before, waited - feed.at > 1 else { return waited - feed.at > 8 ? .give(.noPicture) : .wait(.noPicture) }
                feed.step += 1; feed.pasted = false
                return .wait(.noPicture)
            }
            guard autoSend else { return .give(.leftForYou) }
            // Return, then check it really went: the box empties, or the new chat becomes a conversation.
            if feed.returns == 0 {
                if feed.ready == nil { feed.ready = waited }
                let since = waited - (feed.ready ?? waited)
                if !pngs.isEmpty {
                    // Claude dims Send while pictures upload, and Return does nothing until then.
                    if let b = snap.page.button(sendButtons), !b.enabled { return since > 25 ? .give(.noButton) : .wait(.noButton) }
                    guard since > 0.4 else { return .wait(.noButton) }
                }
                guard Self.key(36, [], pid) else { return .wait(.noButton) }
                feed.returns = 1; feed.at = waited
                return link == nil ? .done : .wait(.noButton) // Siri has no box to watch empty, so one Return it is
            }
            if let box = feed.box, !Page.squash(prompt).isEmpty, !Page.has(box.text, prompt) { return .done }
            if snap.page.wasSent(prompt, from: feed.box, newChat: newChatPath) { return .done }
            guard waited - feed.at > 1.5 else { return .wait(.noButton) }
            guard feed.returns < tries else { return .give(.noButton) }
            feed.returns += 1; feed.at = waited
            // Return didn't take: press Send itself, or Return again.
            if let b = snap.page.button(sendButtons), b.enabled, b.press() { return .wait(.noButton) }
            Self.key(36, [], pid)
            return .wait(.noButton)
        }
    }

    func voice(then: @escaping (Outcome) -> Void) {
        open(nil, then: then) { snap, waited, _ in
            let page = snap.page
            // Don't start voice in whatever chat was open before the new one loads.
            guard (newChatPath != nil && page.path == newChatPath) || waited > 3 else { return .wait(page.isEmpty ? .noWindow : .notNew) }
            guard let b = page.button(voiceButtons), b.enabled else { return .wait(page.isEmpty ? .noWindow : .noButton) }
            return b.press() ? .done : .wait(.noButton)
        }
    }

    /// Only opens a new chat: nothing typed, nothing pressed, so no permission. True if the app opened.
    func openChat(then: @escaping (Bool) -> Void) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return then(false) }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let opened: @Sendable (NSRunningApplication?, Error?) -> Void = { running, error in
            DispatchQueue.main.async { then(running != nil && error == nil) }
        }
        if let link, let url = URL(string: link(nil)) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config, completionHandler: opened)
        } else {
            NSWorkspace.shared.openApplication(at: app, configuration: config, completionHandler: opened)
        }
    }

    /// After each look: keep looking, stop here, or finished.
    private enum Look { case wait(Stop), give(Stop), done }

    /// How far a send has got.
    private final class Feed {
        var step = 0 // 0 is the words, then each picture in turn, then Return
        var pasted = false
        var at = 0.0
        var before = 0
        var box: Node?
        var ready: Double?
        var returns = 0
        var seenAt: Double? // when the message box first showed up
        var retried = false
        var blind = false   // pasted at the app's own cursor, with no box to check first
    }

    /// One look at the app. Reading the whole window is slow in big chat apps, so it's only read when asked for.
    final class Snap {
        let root: AXUIElement
        init(_ root: AXUIElement) { self.root = root }
        lazy var page = Page(app: root)
        /// The text box with the cursor in it, without reading the whole window.
        lazy var focused: Node? = {
            guard let f = Node(el: root).attr(kAXFocusedUIElementAttribute) else { return nil }
            let n = Node(el: f as! AXUIElement)
            return n.isTextBox ? n : nil
        }()
    }

    private static func isFront(_ pid: pid_t) -> Bool { NSRunningApplication(processIdentifier: pid)?.isActive == true }
    private static func bringForward(_ pid: pid_t) { NSRunningApplication(processIdentifier: pid)?.activate() }

    /// Command-V.
    @discardableResult
    private static func paste() -> Bool { key(9, CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x8), nil) }

    /// Presses a key as if on the keyboard, but only while the app is still in front, so it never lands anywhere else.
    /// Electron apps tend to ignore keys sent straight to them, so this goes through the session like real typing.
    @discardableResult
    private static func key(_ code: CGKeyCode, _ flags: CGEventFlags, _ pid: pid_t?) -> Bool {
        if let pid, !isFront(pid) { return false }
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return false }
            e.flags = flags
            e.post(tap: .cgSessionEventTap)
        }
        return true
    }

    private func open(_ prompt: String?, limit: Double = 15, then: @escaping (Outcome) -> Void, attempt: @escaping (Snap, Double, pid_t) -> Look) {
        let then: (Outcome) -> Void = { [name] o in
            switch o {
            case .done: record.info("\(name, privacy: .public): done")
            case .openedOnly(let why): record.error("\(name, privacy: .public): opened, but \(why.rawValue, privacy: .public)")
            case .failed: record.error("\(name, privacy: .public): didn't open")
            }
            then(o)
        }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return then(.failed) }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let opened: @Sendable (NSRunningApplication?, Error?) -> Void = { running, error in
            guard let running, error == nil else { return DispatchQueue.main.async { then(.failed) } }
            guard canPress else { return DispatchQueue.main.async { then(.openedOnly(.notAllowed)) } }
            let pid = running.processIdentifier
            DispatchQueue.global(qos: .userInitiated).async {
                let root = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(root, 1)
                // Electron only builds its accessibility tree when asked.
                let shown = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                if shown != .success, link != nil { record.notice("\(name, privacy: .public): wouldn't show its buttons (\(shown.rawValue))") }
                defer { AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanFalse) }
                let start = Date()
                var last = Look.wait(.noWindow)
                while case .wait = last, Date().timeIntervalSince(start) < limit {
                    Thread.sleep(forTimeInterval: 0.15)
                    last = attempt(Snap(root), Date().timeIntervalSince(start), pid)
                }
                let outcome: Outcome
                switch last {
                case .done: outcome = .done
                case .wait(let why), .give(let why): outcome = .openedOnly(why)
                }
                DispatchQueue.main.async { then(outcome) }
            }
        }
        if let link, let url = URL(string: link(prompt)) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config, completionHandler: opened)
        } else {
            NSWorkspace.shared.openApplication(at: app, configuration: config, completionHandler: opened)
        }
    }

    /// Lends the clipboard for pasting, and puts back what was on it, unless they copy something meanwhile.
    final class ClipboardLoan: @unchecked Sendable {
        private let board: NSPasteboard
        private let old: [[NSPasteboard.PasteboardType: Data]]
        private var mark: Int

        init(board: NSPasteboard = .general) {
            self.board = board
            old = (board.pasteboardItems ?? []).map { item in Dictionary(uniqueKeysWithValues: item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }) }
            mark = board.changeCount
        }

        func put(_ text: String) { board.clearContents(); board.setString(text, forType: .string); mark = board.changeCount }
        func put(png: Data) { board.clearContents(); board.setData(png, forType: .png); mark = board.changeCount }

        func giveBack() {
            guard board.changeCount == mark else { return }
            board.clearContents()
            board.writeObjects(old.map { kinds in
                let item = NSPasteboardItem()
                for (t, d) in kinds { item.setData(d, forType: t) }
                return item
            })
        }
    }

    struct Node {
        let el: AXUIElement
        func attr(_ name: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
        }
        var role: String { attr(kAXRoleAttribute) as? String ?? "" }
        var label: String {
            for a in [kAXDescriptionAttribute, kAXTitleAttribute] {
                if let s = attr(a) as? String, !s.isEmpty { return s }
            }
            return ""
        }
        var enabled: Bool { attr(kAXEnabledAttribute) as? Bool ?? false }
        var text: String { attr(kAXValueAttribute) as? String ?? "" }
        var isTextBox: Bool { ["AXTextArea", "AXTextField"].contains(role) && attr(kAXSubroleAttribute) as? String != "AXSearchField" }
        func focus() { AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue) }
        func type(_ s: String) {
            focus()
            AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, s as CFString)
        }
        func press() -> Bool { AXUIElementPerformAction(el, kAXPressAction as CFString) == .success }
    }

    /// A snapshot of the app's front window.
    struct Page {
        private(set) var buttons: [Node] = []
        private(set) var fields: [(node: Node, text: String)] = []
        private(set) var path: String?
        private(set) var images = 0
        /// The text box with the cursor in it, if any.
        private(set) var focused: Node?
        /// Goes up when a picture is added to the message: its thumbnail and remove button.
        var extras: Int { buttons.count + images }
        var isEmpty: Bool { buttons.isEmpty && fields.isEmpty }

        init(app: AXUIElement) {
            let top = Node(el: app)
            if let f = top.attr(kAXFocusedUIElementAttribute) { let n = Node(el: f as! AXUIElement); if n.isTextBox { focused = n } }
            guard let win = top.attr(kAXFocusedWindowAttribute) ?? top.attr(kAXMainWindowAttribute) else { return }
            var queue = [Node(el: win as! AXUIElement)]
            var i = 0
            while i < queue.count, i < 6000 {
                let n = queue[i]; i += 1
                switch n.role {
                case "AXButton": buttons.append(n)
                case "AXImage": images += 1
                case "AXTextArea", "AXTextField":
                    if n.isTextBox { fields.append((n, n.text)) }
                case "AXWebArea": if path == nil, let u = n.attr("AXURL") as? URL { path = u.path }
                default: break
                }
                if let kids = n.attr(kAXChildrenAttribute) as? [AXUIElement] { queue += kids.map(Node.init) }
            }
        }

        func button(_ labels: [String]) -> Node? { buttons.first { labels.contains($0.label) } }

        /// Where a new message goes: the box with the cursor in it, or else the first empty one.
        var messageBox: Node? { focused ?? fields.first { $0.text.isEmpty }?.node }

        /// Whether the message is in that box, or any box. Only letters and digits are compared,
        /// since a chat box can turn pasted Markdown into formatting, and long text may be read back cut short.
        func holds(_ prompt: String, in box: Node?) -> Bool {
            if let box, Self.has(box.text, prompt) { return true }
            return holder(prompt) != nil
        }

        /// The box that has the message in it: the one with the cursor, or any other.
        func holder(_ prompt: String) -> Node? {
            ([focused].compactMap { $0 } + fields.map(\.node)).first { Self.has($0.text, prompt) }
        }

        static func has(_ text: String, _ prompt: String) -> Bool {
            let want = String(squash(prompt).prefix(80))
            return want.isEmpty || squash(text).contains(want)
        }

        /// Sent once the box lets go of the message, or the new chat has turned into a conversation.
        func wasSent(_ prompt: String, from box: Node?, newChat: String?) -> Bool {
            if let newChat, let path, path != newChat { return true }
            // Nothing to compare, like a lone emoji: sent once the box is empty.
            guard !Self.squash(prompt).isEmpty else { return (box?.text ?? "").allSatisfy(\.isWhitespace) }
            return !holds(prompt, in: box)
        }

        static func squash(_ s: String) -> String { String(s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init)).lowercased() }
    }
}
