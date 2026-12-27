import AppKit
import ApplicationServices
import OSLog

/// What she did and where it stopped, never what you wrote. In Console, search for "local.codecat".
let record = Logger(subsystem: "local.codecat", category: "steps")

/// An AI app on this Mac that she hands messages to.
/// Links open a new chat with the text filled in, but can't press Send or start voice,
/// so with Accessibility allowed she presses those buttons herself.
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

    /// `openedOnly` says how far she got.
    enum Outcome: Equatable { case done, openedOnly(Stop), failed }
    enum Stop: String { case notAllowed = "not allowed to press buttons", noWindow = "couldn't see the app's window", noMessage = "didn't find the message in its box"
        case noPicture = "the picture didn't show up", noButton = "didn't find the button", notNew = "the new chat didn't load" }

    /// Whether she may press buttons in this app. From macOS 27.3 people can allow single apps.
    var canPress: Bool {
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
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// With `pasting`, there's a picture on the clipboard to add first. It's only sent once that shows up in the chat.
    func send(_ prompt: String, pasting: Bool = false, then: @escaping (Outcome) -> Void) {
        let paste = Paste()
        open(prompt, then: then) { page, waited, pid in
            guard page.composerContains(prompt) else {
                // No link to fill it in: type into the empty message box, then check it on the next look.
                if link == nil, let box = page.fields.first(where: { $0.text.isEmpty }) { box.node.type(prompt) }
                return page.isEmpty ? .noWindow : .noMessage
            }
            if pasting {
                guard let before = paste.before else {
                    guard let box = page.composer(prompt) else { return .noMessage }
                    AXUIElementSetAttributeValue(box.el, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                    paste.before = page.extras; paste.at = waited
                    Self.key(9, .maskCommand, pid) // command-V
                    return .noPicture
                }
                guard page.extras > before, waited - paste.at > 1.5 else { return .noPicture }
            }
            if link == nil { return Self.key(36, [], pid) ? nil : .noButton } // return
            guard let b = page.button(sendButtons), b.enabled else { return .noButton }
            return b.press() ? nil : .noButton
        }
    }

    func voice(then: @escaping (Outcome) -> Void) {
        open(nil, then: then) { page, waited, _ in
            // Don't start voice in whatever chat was open before the new one loads.
            guard (newChatPath != nil && page.path == newChatPath) || waited > 3 else { return page.isEmpty ? .noWindow : .notNew }
            guard let b = page.button(voiceButtons), b.enabled else { return page.isEmpty ? .noWindow : .noButton }
            return b.press() ? nil : .noButton
        }
    }

    private final class Paste { var before: Int?; var at = 0.0 }

    @discardableResult
    private static func key(_ code: CGKeyCode, _ flags: CGEventFlags, _ pid: pid_t) -> Bool {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { return false }
            e.flags = flags
            e.postToPid(pid)
        }
        return true
    }

    private func open(_ prompt: String?, then: @escaping (Outcome) -> Void, attempt: @escaping (Page, Double, pid_t) -> Stop?) {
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
                var stuck: Stop? = .noWindow
                while stuck != nil, Date().timeIntervalSince(start) < 15 {
                    Thread.sleep(forTimeInterval: 0.3)
                    stuck = attempt(Page(app: root), Date().timeIntervalSince(start), pid)
                }
                DispatchQueue.main.async { [stuck] in then(stuck.map { .openedOnly($0) } ?? .done) }
            }
        }
        if let link, let url = URL(string: link(prompt)) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config, completionHandler: opened)
        } else {
            NSWorkspace.shared.openApplication(at: app, configuration: config, completionHandler: opened)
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
        func type(_ s: String) {
            AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue)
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
        /// Goes up when a picture is added to the message: its thumbnail and remove button.
        var extras: Int { buttons.count + images }
        var isEmpty: Bool { buttons.isEmpty && fields.isEmpty }

        init(app: AXUIElement) {
            let top = Node(el: app)
            guard let win = top.attr(kAXFocusedWindowAttribute) ?? top.attr(kAXMainWindowAttribute) else { return }
            var queue = [Node(el: win as! AXUIElement)]
            var i = 0
            while i < queue.count, i < 6000 {
                let n = queue[i]; i += 1
                switch n.role {
                case "AXButton": buttons.append(n)
                case "AXImage": images += 1
                case "AXTextArea", "AXTextField":
                    if n.attr(kAXSubroleAttribute) as? String != "AXSearchField" { fields.append((n, n.attr(kAXValueAttribute) as? String ?? "")) }
                case "AXWebArea": if path == nil, let u = n.attr("AXURL") as? URL { path = u.path }
                default: break
                }
                if let kids = n.attr(kAXChildrenAttribute) as? [AXUIElement] { queue += kids.map(Node.init) }
            }
        }

        func button(_ labels: [String]) -> Node? { buttons.first { labels.contains($0.label) } }

        func composerContains(_ prompt: String) -> Bool { composer(prompt) != nil }

        func composer(_ prompt: String) -> Node? {
            func squash(_ s: String) -> String { s.filter { !$0.isWhitespace } }
            let want = squash(prompt)
            return fields.first { squash($0.text) == want }?.node
        }
    }
}
