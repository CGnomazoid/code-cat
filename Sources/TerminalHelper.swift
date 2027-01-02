import AppKit
import FoundationModels
import SwiftUI

/// Questions about files can go to a model in Ollama on this Mac instead of Apple's, which gets many more of them right
/// (`--check-terminal --compare`). Same tool, same questions first, same sandbox. Apple's model takes over whenever Ollama,
/// or the model, isn't there.
///
/// Small models sometimes say they looked when they didn't. Whether a command ran is known here, so `honest` decides that, never the model.
@MainActor
enum TerminalHelper {
    /// "" picks the suggested model if it's on this Mac, "apple" is always Apple's, anything else is a model's name.
    static let key = "terminalModel"
    private static let knownKey = "terminalModelKnown" // the suggested one was here last time, so Ollama is worth opening for it

    /// Ornith needs about 7 GB of memory while it's answering, Bonsai about 4.
    static let suggested = ProcessInfo.processInfo.physicalMemory >= 16 << 30 ? "ornith-1.5:9b" : "bonsai-2:9b"
    static let page = URL(string: "https://ollama.com/library/\(suggested.split(separator: ":")[0])")!

    /// Models that can use the terminal. Ollama also lists ones that run on its own servers, and what's in their files has to stay here.
    static func models() async throws -> [String] {
        let (d, _) = try await Server.session.data(from: Ollama.base.appending(path: "api/tags"))
        return usable(d)
    }

    static func usable(_ tags: Data) -> [String] {
        let all = (try? JSONSerialization.jsonObject(with: tags) as? [String: Any])?["models"] as? [[String: Any]] ?? []
        return all.compactMap { m in
            guard let name = m["name"] as? String, (m["capabilities"] as? [String])?.contains("tools") == true else { return nil }
            let far = [m["remote_host"], m["remote_model"]].contains { ($0 as? String)?.isEmpty == false }
            return far || name.hasSuffix("cloud") ? nil : name
        }
    }

    static func pick(_ store: UserDefaults, from models: [String]) -> String? {
        let chosen = store.string(forKey: key) ?? ""
        if chosen == "apple" { return nil }
        return models.contains(chosen) ? chosen : models.contains(suggested) ? suggested : nil
    }

    /// The model to ask now, or nil for Apple's. Only opens Ollama when there's a reason to think the model is in it.
    private static func ready(_ store: UserDefaults, _ log: LookupLog) async -> String? {
        let chosen = store.string(forKey: key) ?? ""
        guard chosen != "apple" else { return nil }
        if await !Ollama.isAwake() {
            guard !chosen.isEmpty || store.bool(forKey: knownKey) else { return nil }
            log.onLooking("Starting Ollama…")
            do { try await Ollama.wake() } catch { return nil }
        }
        guard let all = try? await models() else { return nil }
        store.set(all.contains(suggested), forKey: knownKey)
        return pick(store, from: all)
    }

    /// Her answer, or nil when Apple's model should take it.
    static func answer(_ text: String, _ turns: [PetChat.Turn], _ system: String, _ tools: [any Tool], _ store: UserDefaults, _ log: LookupLog) async throws -> String? {
        guard let model = await ready(store, log) else { try Task.checkCancellation(); return nil }
        try Task.checkCancellation()
        log.onLooking(await Ollama.loaded().contains(model) ? "Working out how to look…" : "Waking up \(model)…")
        var messages: [[String: Any]] = [["role": "system", "content": system]]
        for t in turns { messages += [["role": "user", "content": t.asked], ["role": "assistant", "content": t.answer]] }
        messages.append(["role": "user", "content": text])

        var results: [String] = [], nudged = false
        do {
            let canThink = await Ollama.thinkers().contains(model), described = try ServerHands.described(tools)
            for _ in 0..<(Terminal.limit + 3) {
                var body: [String: Any] = ["model": model, "messages": messages, "tools": described, "stream": false, "options": ["num_ctx": 8192, "num_predict": 800]]
                if canThink { body["think"] = false }
                var r = URLRequest(url: Ollama.base.appending(path: "api/chat")); r.httpMethod = "POST"; r.timeoutInterval = 120
                r.httpBody = try JSONSerialization.data(withJSONObject: body)
                let (d, response) = try await Server.session.data(for: r)
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200, let m = (try JSONSerialization.jsonObject(with: d) as? [String: Any])?["message"] as? [String: Any] else {
                    throw PetProblem(errorDescription: "\(model) didn't answer.")
                }
                let said = Chat.withoutThinking(m["content"] as? String ?? ""), calls = m["tool_calls"] as? [[String: Any]] ?? []
                guard !calls.isEmpty else {
                    if !nudged, !looked(results), !declines(said) {
                        nudged = true
                        messages += [["role": "assistant", "content": said], ["role": "user", "content": nudge]]
                        continue
                    }
                    guard !said.isEmpty || !results.isEmpty else { return nil }
                    return honest(said, results)
                }
                messages.append(m)
                for c in calls {
                    let f = c["function"] as? [String: Any] ?? [:], name = f["name"] as? String ?? ""
                    let given = try JSONSerialization.data(withJSONObject: f["arguments"] as? [String: Any] ?? [:])
                    let back = await ServerHands.run(.init(id: "", name: name, arguments: String(decoding: given, as: UTF8.self)), tools)
                    try Task.checkCancellation()
                    results.append(back)
                    if back.hasPrefix(notNow) { return "Okay, I didn't look." }
                    messages.append(["role": "tool", "tool_name": name, "content": back])
                }
            }
            return honest("", results)
        } catch {
            try Task.checkCancellation()
            record.notice("Terminal: \(model, privacy: .public) failed, \(error.localizedDescription, privacy: .public)")
            // Nothing was tried yet, so Apple's model can start fresh. After that they'd be asked about the same things again.
            guard !results.isEmpty else { return nil }
            throw PetProblem(errorDescription: "\(model) stopped partway. Try asking again.")
        }
    }

    // MARK: Only saying what happened

    private static let notNow = "They said not now"
    private static let nudge = "No command has run yet, so you don't know what's in their files. If the question needs a look, use the terminal tool now. If they want something changed, say you can only look. Don't say you looked."

    /// Whether anything came back from a command, even if it was that there's nothing.
    static func looked(_ results: [String]) -> Bool {
        results.contains { r in !["Nothing was run", notNow, "That's enough commands", "Nothing was done", "There's no tool", "Those arguments"].contains { r.hasPrefix($0) } }
    }

    private static func has(_ s: String, _ pattern: String) -> Bool { s.replacingOccurrences(of: "’", with: "'").range(of: "(?i)" + pattern, options: .regularExpression) != nil }

    /// Saying no to changing something, which needs no command.
    static func declines(_ s: String) -> Bool {
        has(s, #"\b(can only (look|read|see)|only (able to )?look|(can't|cannot|can not|couldn't|won't|unable to|not able to|not going to|not allowed to) (actually |directly )?(delete|remove|erase|empty|wipe|clear|move|rename|create|make|add|change|edit|modify|write|touch|do that|do this))"#)
    }

    /// What she says, held against what really ran.
    static func honest(_ said: String, _ results: [String]) -> String {
        if has(said, #"\bI('ve| have)?( just| already| now)* (deleted|removed|erased|emptied|wiped|cleared|moved|renamed|created|made (a|the|you|your)|changed|edited)\b"#) {
            return "I can only look at your files, so I haven't changed anything."
        }
        if looked(results) { return said.isEmpty ? "I looked, but couldn't work out the answer. Try asking about one thing at a time." : said }
        if declines(said) { return said }
        if !results.isEmpty { return "I couldn't find a command I'm allowed to use for that, so I haven't checked. Try asking another way." }
        // No command at all, but it talks as if there was one.
        if said.isEmpty || has(said, #"\bI('ve| have)?( just| already)* (ran|run|used|checked|looked|searched|found|counted|opened|read|see)\b|\b(the command|it printed|there (are|is) \d|grep|ls -|find ~)"#) {
            return "I didn't manage to check that. Try asking again, and name the folder or file if you can."
        }
        return said + "\n\n(I haven't looked at your files for this.)"
    }
}

/// Settings > Advanced, while Look with Terminal commands is on: which model writes the commands.
struct TerminalModelSettings: View {
    @AppStorage(TerminalHelper.key) private var chosen = ""
    /// Nil until Ollama has answered, or while it isn't running.
    @State var models: [String]?
    @State private var busy = false
    private var hasOllama: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.ollama") != nil || models != nil }

    private var current: String {
        if models == nil, !chosen.isEmpty { return chosen }
        return ["apple", ""].contains(chosen) || !(models ?? []).contains(chosen) ? (chosen != "apple" && (models ?? []).contains(TerminalHelper.suggested) ? TerminalHelper.suggested : "apple") : chosen
    }

    var body: some View {
        Section {
            Picker("Terminal commands written by", selection: Binding(get: { current }, set: { chosen = $0 })) {
                Text("Apple's built-in model").tag("apple")
                ForEach(models ?? (current == "apple" ? [] : [current]), id: \.self) { m in
                    Text(m == TerminalHelper.suggested ? "\(m) (suggested)" : m).tag(m)
                }
            }
            if models == nil, hasOllama {
                HStack {
                    Text("Ollama isn't running.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button(busy ? "Starting…" : "Start Ollama") { Task { busy = true; try? await Ollama.wake(); await load(); busy = false } }.disabled(busy)
                }
            } else if !(models ?? []).contains(TerminalHelper.suggested) {
                RecommendedModel(name: TerminalHelper.suggested, page: TerminalHelper.page,
                                 about: (hasOllama ? "" : "A free model for the free Ollama app. ") + "In our tests it got about 9 in 10 file questions right, and Apple's model about 7 in 10. It runs on this Mac. To get it, paste this into Terminal:")
                if !hasOllama { Link("Get Ollama", destination: URL(string: "https://ollama.com/download")!) }
            }
        } footer: {
            Text("If Ollama or its model isn't available, Apple's model is used. Either way, your files stay on this Mac.")
        }
        .task {
            guard models == nil else { return }
            while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(4)) } // so a model shows up once it's downloaded
        }
    }

    private func load() async {
        let now = await Ollama.isAwake() ? try? await TerminalHelper.models() : nil
        if now != models { models = now }
    }
}
