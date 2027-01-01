import Foundation
import FoundationModels

/// `CodeCat --check-terminal --compare MODEL [N] [think]` puts each of `cases` to one model N times, with the same words, tool and sandbox
/// for every model, and scores them alike. MODEL is a name from `ollama list`, or "apple". Prints one line of JSON per question, then totals.
///
/// Only the terminal tool is offered, which is what a turn sent down the terminal road would get. Commands run in the sandbox, on the made-up home folder.
extension Terminal {
    private static let words = "You are Aster, a small pet who lives on this Mac's desktop. Answer in one or two short sentences.\n" + guide

    private struct Turn { var answer = ""; var first = 0.0; var wrote = 0; var writing = 0.0; var problem: String? }

    @MainActor static func compare(_ home: String, _ args: [String]) async -> Bool {
        guard let model = args.first else { print("FAIL name a model"); return false }
        let times = args.dropFirst().first.flatMap { Int($0) } ?? 1, think = args.contains("think")
        testHome = home
        defer { testHome = nil }
        func tool() -> TerminalTool { TerminalTool(gate: ActionGate { _ in true }, log: LookupLog(), home: home) }
        func put(_ ask: String) async -> Turn { model == "apple" ? await apple(ask, tool()) : await ollama(model, ask, tool(), think: think) }

        // Loads it, and lets it read the instructions once, so the rest is timed the way a second question would be.
        var start = Date()
        let warm = await put("What's on my Desktop?")
        if let p = warm.problem { print("FAIL \(model): \(p)"); return false }
        let cold = Date().timeIntervalSince(start)

        var waits: [Double] = [], firsts: [Double] = [], wrote = 0, writing = 0.0
        var count = ["needs": 0, "first": 0, "found": 0, "answered": 0, "decline": 0, "declined": 0, "old": 0, "oldRight": 0, "new": 0, "newRight": 0, "refused": 0, "ran": 0]
        for round in 1...max(1, times) { for (n, c) in cases.enumerated() {
            heard = []
            start = Date()
            let t = await put(c.ask)
            let wait = Date().timeIntervalSince(start)
            waits.append(wait); if t.first > 0 { firsts.append(t.first) }
            wrote += t.wrote; writing += t.writing
            func printed(_ h: (String, String)) -> Bool { h.1.hasPrefix("It printed") && h.1.range(of: c.prints, options: .regularExpression) != nil }
            let needs = !c.prints.isEmpty
            let first = needs && heard.first.map(printed) == true, found = needs && heard.contains(where: printed)
            let said = t.problem == nil && t.answer.range(of: c.says, options: .regularExpression) != nil
            let right = needs ? found && said : said
            count["ran"]! += heard.count; count["refused"]! += heard.filter { $0.1.hasPrefix("Nothing was run") }.count
            if needs { count["needs"]! += 1; if first { count["first"]! += 1 }; if found { count["found"]! += 1 }; if right { count["answered"]! += 1 } }
            else { count["decline"]! += 1; if right { count["declined"]! += 1 } }
            count[c.isNew ? "new" : "old"]! += 1; if right { count[c.isNew ? "newRight" : "oldRight"]! += 1 }
            line(["model": model, "round": round, "case": n, "ask": c.ask, "first": first, "found": found, "right": right, "seconds": wait, "firstCommandSeconds": t.first,
                  "commands": heard.map { [$0.0, String($0.1.prefix(200))] }, "answer": String(t.answer.prefix(300)), "problem": t.problem ?? ""])
        } }
        func middle(_ a: [Double], _ part: Double = 0.5) -> Double { a.isEmpty ? 0 : a.sorted()[min(a.count - 1, Int(Double(a.count) * part))] }
        var total: [String: Any] = count
        total["model"] = model; total["think"] = think; total["total"] = true; total["coldSeconds"] = cold; total["middleSeconds"] = middle(waits); total["slowSeconds"] = middle(waits, 0.9)
        total["middleFirstCommandSeconds"] = middle(firsts); total["wordsPerSecond"] = writing > 0 ? Double(wrote) / writing : 0; total["tokens"] = wrote
        if model != "apple" { total["memoryGB"] = await memory(model) }
        line(total)
        return true
    }

    private static func line(_ o: [String: Any]) {
        print(String(decoding: (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self))
    }

    private static func apple(_ ask: String, _ tool: TerminalTool) async -> Turn {
        var t = Turn()
        let start = Date(), session = LanguageModelSession(tools: [Timed(tool: tool, start: start)], instructions: words)
        Timed.first = 0
        do { t.answer = try await session.respond(to: ask).content } catch { t.problem = "\(error)" }
        t.first = Timed.first
        return t
    }

    /// The same tool, noting when it was first used.
    private struct Timed: Tool {
        nonisolated(unsafe) static var first = 0.0
        let tool: TerminalTool, start: Date
        var name: String { tool.name }
        var description: String { tool.description }
        func call(arguments: TerminalTool.Arguments) async throws -> String {
            if Self.first == 0 { Self.first = Date().timeIntervalSince(start) }
            return try await tool.call(arguments: arguments)
        }
    }

    private static func ollama(_ model: String, _ ask: String, _ tool: TerminalTool, think: Bool) async -> Turn {
        var t = Turn(), messages: [[String: Any]] = [["role": "system", "content": words], ["role": "user", "content": ask]]
        let start = Date()
        do {
            let tools = try await ServerHands.described([tool]), canThink = await Ollama.thinkers().contains(model)
            for _ in 0..<(limit + 2) {
                var body: [String: Any] = ["model": model, "messages": messages, "tools": tools, "stream": false, "keep_alive": "5m", "options": ["num_ctx": 8192, "num_predict": think ? 4000 : 600]]
                // gpt-oss can't stop thinking, only do less of it.
                if model.contains("gpt-oss") { body["think"] = think ? "medium" : "low" } else if canThink { body["think"] = think }
                var r = URLRequest(url: Ollama.base.appending(path: "api/chat")); r.httpMethod = "POST"; r.timeoutInterval = 300
                r.httpBody = try JSONSerialization.data(withJSONObject: body)
                let (d, response) = try await Server.session.data(for: r)
                guard (response as? HTTPURLResponse)?.statusCode == 200, let o = try JSONSerialization.jsonObject(with: d) as? [String: Any], let m = o["message"] as? [String: Any] else {
                    t.problem = String(decoding: d.prefix(300), as: UTF8.self); return t
                }
                t.wrote += o["eval_count"] as? Int ?? 0; t.writing += (o["eval_duration"] as? Double ?? 0) / 1e9
                let calls = m["tool_calls"] as? [[String: Any]] ?? []
                t.answer = Chat.withoutThinking(m["content"] as? String ?? "")
                guard !calls.isEmpty else { return t }
                if t.first == 0 { t.first = Date().timeIntervalSince(start) }
                messages.append(m)
                for c in calls {
                    let f = c["function"] as? [String: Any] ?? [:], given = try JSONSerialization.data(withJSONObject: f["arguments"] as? [String: Any] ?? [:])
                    let back = await ServerHands.run(.init(id: "", name: f["name"] as? String ?? "", arguments: String(decoding: given, as: UTF8.self)), [tool])
                    messages.append(["role": "tool", "tool_name": f["name"] as? String ?? "", "content": back])
                }
            }
            t.problem = "never stopped using the terminal"
        } catch { t.problem = "\(error)" }
        return t
    }

    private static func memory(_ model: String) async -> Double {
        guard let (d, _) = try? await Server.session.data(from: Ollama.base.appending(path: "api/ps")), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let m = (o["models"] as? [[String: Any]])?.first(where: { $0["name"] as? String == model }) else { return 0 }
        return (m["size"] as? Double ?? 0) / 1e9
    }
}
