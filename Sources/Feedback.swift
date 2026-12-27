import AppKit
import OSLog
import SwiftUI

/// Settings > Feedback: a note, and if they want, the facts that help fix a bug. It goes to a new GitHub issue
/// that opens filled in, for them to look over and post. Nothing is sent from the app itself, so it needs no
/// server, no key and no permission.
enum Feedback {
    enum Kind: String, CaseIterable { case bug = "Bug", idea = "Idea", other = "Other" }

    static let issues = URL(string: "https://github.com/CGnomazoid/code-cat/issues/new")!
    /// For people without a GitHub account.
    static let email: String? = "code.cat.feedback@icloud.com"
    /// GitHub turns away very long links, so the log is cut down to fit.
    static let longestLink = 7_500

    /// Version, Mac, assistant and which switches are on. Never names, messages, pages, windows or anything typed.
    static func facts(_ store: UserDefaults) -> String {
        let i = Bundle.main.infoDictionary ?? [:]
        let switches = ["purr", "notice", "calls", "music", "thoughts", "roam", "perch", "stayPut", "menuBar", "follow",
                        "advPress", "autoSend", "advScreen", "advDictation", "beat", "checkUpdates", "autoUpdate"]
        let on = switches.filter { store.bool(forKey: $0) }
        return """
            Code Cat \(i["CFBundleShortVersionString"] ?? "?") (\(Dev.build ?? "release"))
            macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(model())
            Assistant: \(Brain.current(store).rawValue)\(Brain.current(store).usesWebsite ? " (website)" : "")
            Pet: \(store.string(forKey: "pet") == nil ? "built-in" : "added"), size \(store.double(forKey: "scale"))
            On: \(on.isEmpty ? "none" : on.joined(separator: ", "))
            """
    }

    /// Like "Mac15,3": the kind of Mac, not which one.
    static func model() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "unknown Mac" }
        var bytes = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &bytes, &size, nil, 0)
        return String(cString: bytes)
    }

    /// Code Cat's own log since it last opened: the steps it took and where they stopped, never what anyone wrote.
    static func log(limit: Int = 300) -> [String] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let entries = try? store.getEntries(matching: NSPredicate(format: "subsystem == %@", "local.codecat")) else { return [] }
        let time = DateFormatter()
        time.dateFormat = "HH:mm:ss"
        let lines = entries.compactMap { $0 as? OSLogEntryLog }.map { "\(time.string(from: $0.date)) \($0.category): \($0.composedMessage)" }
        return Array(lines.suffix(limit))
    }

    /// The issue page, filled in. `cut` is true when older log lines had to be left out to fit.
    static func link(kind: Kind, text: String, details: String?, log: [String]) -> (url: URL, cut: Bool) {
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = note.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let title = "[\(kind.rawValue)] " + (first.count > 70 ? String(first.prefix(69)) + "…" : first)
        func url(_ lines: [String]) -> URL {
            var body = note
            if let details {
                body += "\n\n---\n**Diagnostic info**\n```\n\(details)\n```"
                if !lines.isEmpty { body += "\n\n**Log**\n```\n\(lines.joined(separator: "\n"))\n```" }
            }
            var c = URLComponents(url: issues, resolvingAgainstBaseURL: false)!
            c.queryItems = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "body", value: body)]
            return c.url ?? issues
        }
        var lines = details == nil ? [] : log
        var made = url(lines)
        while made.absoluteString.count > longestLink, !lines.isEmpty {
            lines.removeFirst(max(1, lines.count / 8)) // oldest first
            made = url(lines)
        }
        return (made, lines.count < (details == nil ? 0 : log.count))
    }
}

struct FeedbackSettings: View {
    let store: UserDefaults
    @State private var kind = Feedback.Kind.bug
    @State private var text = ""
    @State private var include = true
    @State private var details = ""
    @State private var log: [String] = []
    @State private var showing = false
    @State private var cut = false
    @State private var copied = false
    @State private var mailed = false   // the log went on the clipboard for a mail

    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Form {
            Section {
                Picker("Kind", selection: $kind) { ForEach(Feedback.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden()
                TextEditor(text: $text).font(.body).frame(minHeight: 120)
                    .accessibilityLabel("Your feedback")
            } header: { Text("What happened, or what would you like?") }
            Section {
                Toggle(isOn: $include) {
                    Text("Include diagnostic info")
                    Text("Helps track down bugs. You can read and edit it first.")
                }
                if include {
                    DisclosureGroup("What's included", isExpanded: $showing) {
                        TextEditor(text: $details).font(.system(.caption, design: .monospaced)).frame(minHeight: 90)
                        Text(log.isEmpty ? "No log lines yet." : "Plus \(log.count) lines of Code Cat's own log since it last opened.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Your version, macOS, the kind of Mac, your assistant, which switches are on, and the steps Code Cat took. Never your messages, screen, clipboard, the pages you visit or your pet's name.")
            }
            Section {
                HStack {
                    if include, !log.isEmpty {
                        Button(copied ? "Copied" : "Copy Full Log") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(log.joined(separator: "\n"), forType: .string)
                            copied = true
                        }
                    }
                    Spacer()
                    if let address = Feedback.email {
                        Button("Send by Email…") { email(address) }.disabled(empty)
                    }
                    Button("Send on GitHub…") {
                        let made = Feedback.link(kind: kind, text: text, details: include ? details : nil, log: log)
                        cut = made.cut
                        NSWorkspace.shared.open(made.url)
                    }
                    .buttonStyle(.borderedProminent).disabled(empty)
                }
            } footer: {
                Text(mailed ? "Your mail app opened without the log attached, so it's on your clipboard. Press ⌘V in the mail to add it."
                     : cut ? "The log was too long for GitHub's link, so only the newest lines went in. Press Copy Full Log and paste it into the issue if you'd like to add the rest."
                     : "GitHub opens with this filled in, so you can look it over and post it. Posting needs a free GitHub account. Or send it by email, with the log attached.")
            }
        }
        .formStyle(.grouped)
        .task {
            details = Feedback.facts(store)
            log = await Task.detached { Feedback.log() }.value
        }
    }

    /// A new mail in their mail app, with the log as an attached file. Without a mail app set up, a mailto link
    /// carries the note and the facts, and the whole log goes on the clipboard to paste in.
    private func email(_ address: String) {
        let subject = "Code Cat: \(kind.rawValue)"
        let body = text + (include ? "\n\n---\n\(details)" : "")
        var items: [Any] = [body]
        if include, !log.isEmpty {
            let file = FileManager.default.temporaryDirectory.appending(path: "Code Cat log.txt")
            if (try? log.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)) != nil { items.append(file) }
        }
        if let mail = NSSharingService(named: .composeEmail), mail.canPerform(withItems: items) {
            mail.recipients = [address]
            mail.subject = subject
            mail.perform(withItems: items)
            return
        }
        var c = URLComponents()
        c.scheme = "mailto"; c.path = address
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body + (include && !log.isEmpty ? "\n\n(Log: paste it here. It's on your clipboard.)" : ""))]
        if include, !log.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(log.joined(separator: "\n"), forType: .string)
            mailed = true
        }
        if let u = c.url { NSWorkspace.shared.open(u) }
    }
}
