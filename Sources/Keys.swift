import AppKit
import Carbon.HIToolbox

/// Keystrokes, typing and clicks sent as if from the keyboard and mouse. Only with Click and type for you on,
/// and the Mac only delivers them once Accessibility is allowed.
enum Keys {
    struct Combo: Equatable {
        var code: CGKeyCode
        var flags: CGEventFlags
        var key: String          // "s", "return"
        var says: String         // "⌘⇧S"
        var hasCommand: Bool { flags.contains(.maskCommand) }
    }

    static let codes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
        "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
        "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41,
        "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51, "backspace": 51,
        "escape": 53, "esc": 53, "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]
    private static let names: [String: String] = ["return": "↩", "enter": "↩", "tab": "⇥", "space": "Space", "delete": "⌫", "backspace": "⌫", "escape": "Esc", "esc": "Esc",
                                                  "forwarddelete": "⌦", "left": "←", "right": "→", "up": "↑", "down": "↓", "pageup": "Page Up", "pagedown": "Page Down",
                                                  "home": "Home", "end": "End"]

    /// "command+shift+s", "cmd-s", "⌘S", "ctrl option right", "return". Nil if it isn't a key she knows.
    static func parse(_ said: String) -> Combo? {
        var s = said.lowercased()
        for (sym, word) in [("⌘", " command "), ("⇧", " shift "), ("⌥", " option "), ("⌃", " control "), ("↩", " return "), ("⌫", " delete "), ("←", " left "), ("→", " right "), ("↑", " up "), ("↓", " down ")] {
            s = s.replacingOccurrences(of: sym, with: word)
        }
        s = s.replacingOccurrences(of: "arrow", with: "").replacingOccurrences(of: "page up", with: "pageup").replacingOccurrences(of: "page down", with: "pagedown")
            .replacingOccurrences(of: "forward delete", with: "forwarddelete").replacingOccurrences(of: "key", with: "")
        var parts = s.split(whereSeparator: { $0 == "+" || $0 == " " || $0 == "," }).map(String.init)
        // "cmd-s": a dash between words, but a lone dash is the minus key.
        parts = parts.flatMap { p -> [String] in p.count > 1 && p.contains("-") && !p.hasPrefix("-") ? p.split(separator: "-").map(String.init) : [p] }
        var flags: CGEventFlags = [], key: String?
        var says = ""
        for p in parts where !p.isEmpty {
            switch p {
            case "command", "cmd", "meta": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "option", "opt", "alt": flags.insert(.maskAlternate)
            case "control", "ctrl", "ctl": flags.insert(.maskControl)
            default: if key == nil { key = p } else { return nil }
            }
        }
        guard let k = key, let code = codes[k] else { return nil }
        if flags.contains(.maskControl) { says += "⌃" }
        if flags.contains(.maskAlternate) { says += "⌥" }
        if flags.contains(.maskShift) { says += "⇧" }
        if flags.contains(.maskCommand) { says += "⌘" }
        says += names[k] ?? k.uppercased()
        return Combo(code: code, flags: flags, key: k, says: says)
    }

    /// Shortcuts that close, quit, delete or send. She asks before pressing these.
    static func risky(_ c: Combo, app: String, inSearchField: Bool) -> String? {
        let k = c.key
        if c.hasCommand, k == "q" { return "quits the app" }
        if c.hasCommand, k == "w" { return "closes the window" }
        if c.hasCommand, ["delete", "backspace", "forwarddelete"].contains(k) { return "can delete things" }
        if c.hasCommand, ["return", "enter"].contains(k) { return "often sends or submits" }
        if c.hasCommand, c.flags.contains(.maskAlternate), k == "escape" { return "force quits apps" }
        if c.hasCommand, c.flags.contains(.maskShift), k == "q" { return "logs you out" }
        if ["return", "enter"].contains(k), !inSearchField, !calmReturn.contains(app) { return "can send, submit or run something here" }
        return nil
    }
    /// Apps where Return only starts a new line.
    static let calmReturn: Set<String> = ["com.apple.Notes", "com.apple.TextEdit", "com.apple.iWork.Pages", "com.apple.Stickies", "com.apple.iWork.Keynote", "com.apple.iWork.Numbers"]

    @MainActor static func press(_ c: Combo) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: c.code, keyDown: down) else { continue }
            e.flags = c.flags // only these: keys they're holding don't leak in
            e.post(tap: .cghidEventTap)
        }
    }

    /// Types text into whatever has the keyboard. New lines go in as Shift-Return, which makes a new line
    /// without sending in most chat apps. Returns false if macOS is guarding a password box.
    @MainActor static func type(_ text: String) async -> Bool {
        guard !IsSecureEventInputEnabled() else { return false }
        let src = CGEventSource(stateID: .hidSystemState)
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        let most = text.count > 40 ? 16 : 1 // Calculator and the like only take the first letter of each event
        for (n, line) in lines.enumerated() {
            if n > 0, let nl = parse("shift return") { press(nl); try? await Task.sleep(for: .milliseconds(30)) }
            var chars = Array(String(line))
            while !chars.isEmpty {
                if Reach.stopped || IsSecureEventInputEnabled() { return false }
                var piece = Array(String(chars.prefix(most)).utf16)
                chars.removeFirst(min(most, chars.count))
                for down in [true, false] {
                    guard let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { continue }
                    e.flags = []
                    e.keyboardSetUnicodeString(stringLength: piece.count, unicodeString: &piece)
                    e.post(tap: .cghidEventTap)
                }
                try? await Task.sleep(for: .milliseconds(12))
            }
        }
        return true
    }

    /// A real mouse click, for things that don't answer Accessibility's press. The pointer goes back where it was.
    @MainActor static func click(at p: CGPoint, double: Bool = false) {
        let top = NSScreen.screens.first?.frame.height ?? 0
        let was = NSEvent.mouseLocation
        let q = CGPoint(x: p.x, y: top - p.y)
        for n in 1...(double ? 2 : 1) {
            for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: q, mouseButton: .left) else { continue }
                e.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                e.post(tap: .cghidEventTap)
            }
        }
        CGWarpMouseCursorPosition(CGPoint(x: was.x, y: top - was.y))
    }

    @MainActor static func scroll(_ lines: Int32) {
        CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
    }
}
