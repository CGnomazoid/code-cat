import AppKit
import FoundationModels
import Security

/// Who she talks to. Some open their own app; the rest answer in her speech bubble.
enum Brain: String, CaseIterable, Identifiable {
    case claude, apple, ollama, siri, chatGPT, server
    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude"
        case .apple: "Apple Intelligence"
        case .ollama: "Ollama"
        case .siri: "Siri"
        case .chatGPT: "ChatGPT"
        case .server: "Another server"
        }
    }

    var about: String {
        switch self {
        case .claude: usesWebsite ? "The Claude app isn't on this Mac, so your message is copied and claude.ai opens in your browser." : "Opens a new chat in the Claude app."
        case .apple: "Answers in a speech bubble with the model built into your Mac. Free and private. Best for quick questions. With Look things up online on, it can search the web, read a page and check the news; only what it searches for leaves your Mac."
        case .ollama: "Answers in a speech bubble with a model running on your Mac. Private, free and works offline."
        case .siri: "Opens the Siri app with your message copied, ready to paste. Turn on Paste and send for you in Settings > Advanced to have \(Gender.current.her) type it in."
        case .chatGPT: usesWebsite ? "The ChatGPT app isn't on this Mac, so your message is copied and chatgpt.com opens in your browser." : "Opens a new chat in the ChatGPT app."
        case .server: "Answers in a speech bubble from any OpenAI-compatible service, such as LM Studio or OpenRouter."
        }
    }

    var app: DesktopApp? {
        switch self {
        case .claude: .claude
        case .siri: .siri
        case .chatGPT: .chatGPT
        default: nil
        }
    }

    private static let ollamaApp = "com.electron.ollama"
    /// Apps whose icon stands for it on its card, best first. Apple Intelligence and servers have none.
    var iconApps: [String] {
        switch self {
        case .claude, .chatGPT: app.map { [$0.bundleID] } ?? []
        case .siri: ["com.apple.Siri", "com.apple.siri.launcher", DesktopApp.siri.bundleID]
        case .ollama: [Self.ollamaApp]
        case .apple, .server: []
        }
    }
    /// The app she can come and go with. Siri is only open for a moment, and the others have no app.
    var companion: String? {
        switch self {
        case .claude, .chatGPT: usesWebsite ? nil : app?.bundleID
        case .ollama: Self.ollamaApp
        case .siri, .apple, .server: nil
        }
    }
    var companionIsClosed: Bool { companion.map { NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } ?? false }

    var hasVoice: Bool { app != nil && !usesWebsite }
    /// Claude and ChatGPT work without their apps: the message is copied and their website opens.
    var usesWebsite: Bool { (self == .claude || self == .chatGPT) && app?.isInstalled != true }
    /// Models people set up themselves often have their own personality, so she stays out of the way there.
    var actsLikeCatByDefault: Bool { self != .ollama }

    /// Whether it can answer without any setting up, so Tab never lands on a dead end.
    func isReady(_ store: UserDefaults) -> Bool {
        switch self {
        case .claude, .chatGPT, .siri: true // the app or the website; Siri comes with every Mac
        case .apple: SystemLanguageModel.default.isAvailable
        case .ollama: NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.ollamaApp) != nil
        case .server: !(store.string(forKey: "serverURL") ?? "").isEmpty && !(store.string(forKey: "serverModel") ?? "").isEmpty
        }
    }

    /// Ones you've set up: apps you installed yourself, and anything you've picked before. Siri and Apple Intelligence come with every Mac,
    /// so they only count once you've picked them.
    func isSetUp(_ store: UserDefaults) -> Bool {
        guard isReady(store) else { return false }
        return switch self {
        case .claude, .chatGPT: !usesWebsite || (store.stringArray(forKey: "picked") ?? []).contains(rawValue)
        case .ollama, .server: true
        case .siri, .apple: (store.stringArray(forKey: "picked") ?? []).contains(rawValue)
        }
    }

    static func current(_ store: UserDefaults) -> Brain { store.string(forKey: "brain").flatMap(Brain.init) ?? .claude }
}

/// A conversation that happens in her bubble, kept only while the bubble is open. Ones with the pet herself are saved by `PetChats`.
@MainActor
final class Chat {
    private var history: [[String: Any]] = []
    private var apple: LanguageModelSession?
    private var task: Task<Void, Never>?
    private let store: UserDefaults
    private(set) var brain: Brain
    /// "Talk to Astra": always her, in character, whatever the assistant setting says.
    let asPet: Bool
    /// What was said before in this conversation, for starting Apple's model where it left off.
    var earlier: [PetChat.Turn] = []
    /// What the lookups found for the latest answer: its sources, and whether a Mac help button belongs under it.
    let log = LookupLog()
    private(set) var lastAnswer = ""
    /// What the pet on the desktop is, so it talks as itself: a fox is a fox. Set by the pet before each question.
    var kind = PetShelf.Kind(species: nil, about: nil)
    private var spokeAs = ""  // the persona the current conversation started with
    /// The way the last request went (see `Router`), and the question she asked when she couldn't tell which way to go.
    private var road: Road?
    private var unsure: (said: String, between: [Road])?
    /// How an action asks first. Set by the pet; without it she can only check things, not do them.
    var gate: ActionGate?
    /// What the pet remembers about them. Only for Apple's model on this Mac, and only when she's answering, not clicking. See Memories.swift.
    var memories: [MemoryNote] = []

    init(brain: Brain, store: UserDefaults, asPet: Bool = false) { self.brain = brain; self.store = store; self.asPet = asPet }

    func cancel() { task?.cancel(); task = nil; asking = nil }
    private var asking: [String: Any]?   // the question being answered

    /// Ends the answer early. The part that was given still counts as said.
    func stop(at answer: String) {
        if let asking { history = Array((history + [asking, ["role": "assistant", "content": answer]]).suffix(40)) }
        cancel()
    }
    var turns: Int { history.count }

    /// `onText` gets the whole answer so far each time it grows.
    /// `onLooking` gets a short line, like "Searching the web…", while a lookup runs.
    /// `road` is for when the way to go is already known. Only Apple's model takes one of them; see `Router`.
    func ask(_ text: String, picture: CGImage? = nil, as petName: String, road: Road? = nil, onLooking: ((String) -> Void)? = nil,
             onText: @escaping (String) -> Void, onEnd: @escaping (Error?) -> Void) {
        cancel()
        let key = "actLikeCat-\(brain.rawValue)"
        let inCharacter = asPet || (store.object(forKey: key) as? Bool ?? brain.actsLikeCatByDefault)
        let plain = "Your answer shows in a small speech bubble on someone's Mac desktop. Keep it short and conversational: usually two to four sentences. No headings or tables, and a short list only when it really helps."
        var system = inCharacter ? Self.persona(petName, kind) : plain
        let hands = brain == .server ? ServerHands.tools(store, gate, log) : []
        if !hands.isEmpty { system += " " + ServerHands.guide }
        Reach.said = text
        log.reset()
        log.whenLooking { line in Task { @MainActor in onLooking?(line) } }
        asking = message(text, picture)
        task = Task {
            do {
                let answer = brain == .apple ? try await askApple(text, picture, road, petName, { inCharacter ? Self.persona(petName, self.kind, canSave: self.asPet && $0 == .talk) : plain }, onText) : try await askServer(text, picture, system, hands, onText)
                guard !Task.isCancelled else { return }
                guard !answer.isEmpty else { throw PetProblem(errorDescription: "The model didn't say anything back.") }
                lastAnswer = answer
                history += [message(text, picture), ["role": "assistant", "content": answer]]
                history = Array(history.suffix(40))
                asking = nil
                onEnd(nil)
            } catch { if !Task.isCancelled { onEnd(error) } }
        }
    }

    /// Ollama and OpenAI-style servers take pictures differently.
    private func message(_ text: String, _ picture: CGImage?) -> [String: Any] {
        guard let data = picture.flatMap(Screenshot.png)?.base64EncodedString() else { return ["role": "user", "content": text] }
        if brain == .ollama { return ["role": "user", "content": text, "images": [data]] }
        return ["role": "user", "content": [["type": "text", "text": text], ["type": "image_url", "image_url": ["url": "data:image/png;base64," + data]]]]
    }

    /// Picks the way to go, then asks with only the tools for it. Two different things asked at once go one after the other.
    private func askApple(_ text: String, _ picture: CGImage?, _ known: Road?, _ petName: String, _ persona: (Road) -> String, _ onText: (String) -> Void) async throws -> String {
        switch SystemLanguageModel.default.availability {
        case .available: break
        case .unavailable(.appleIntelligenceNotEnabled): throw PetProblem(errorDescription: "Turn on Apple Intelligence in System Settings first.")
        case .unavailable(.modelNotReady): throw PetProblem(errorDescription: "Your Mac is still downloading its model. Try again in a bit.")
        case .unavailable: throw PetProblem(errorDescription: "This Mac doesn't have Apple's built-in model.")
        }
        var turns = earlier.isEmpty ? said : earlier
        let steps: [Router.Step]
        let asked = unsure; unsure = nil
        if let known { steps = [.init(road: known, text: text)] }
        else if let asked, let pick = Router.picked(text, from: asked.between) { steps = [.init(road: pick, text: asked.said)] }
        else if picture != nil { steps = [.init(road: .talk, text: text)] } // it's about the picture
        else {
            let last = turns.last.map { Router.Last(asked: $0.asked, answer: $0.answer, road: road) }
            switch await Router.decide(text, name: petName, last: last, open: openRoads) {
            case .go(let s): steps = s
            case .ask(let said, let between):
                unsure = (said, between)
                let q = Router.question(between)
                onText(q)
                return q
            }
            try Task.checkCancellation()
        }
        record.info("Went by way of \(steps.map(\.road.rawValue).joined(separator: ", then "), privacy: .public)")
        var all = ""
        for (i, step) in steps.enumerated() {
            let before = all
            if Reach.said != step.text { Reach.said = step.text }
            let a = try await take(step, i == 0 ? picture : nil, turns, persona(step.road)) { onText(before + $0) }
            try Task.checkCancellation()
            all += a
            turns.append(.init(asked: step.text, answer: a))
            if i + 1 < steps.count {
                if Reach.busy, Reach.stopped { break } // they stopped her, and that means all of it
                all += "\n\n"
            }
        }
        return all
    }

    /// What was said here, for when the pet hasn't handed over `earlier`.
    private var said: [PetChat.Turn] {
        func words(_ m: [String: Any]) -> String { m["content"] as? String ?? ((m["content"] as? [[String: Any]])?.first?["text"] as? String ?? "") }
        return stride(from: 0, to: history.count - 1, by: 2).map { .init(asked: words(history[$0]), answer: words(history[$0 + 1])) }
    }

    /// The ways there are. Watching for a download needs no switch, so `screen` is there even with everything off,
    /// and its guide says what to turn on for the rest.
    private var openRoads: Set<Road> {
        guard gate != nil else { return [.talk] }
        return Advanced.isOn(.terminal, store) ? [.talk, .screen, .files] : [.talk, .screen]
    }

    /// The tools for one way, and how to use them. Fewer to pick from is what helps a small model most.
    private func kit(_ road: Road) -> (tools: [any Tool], guide: String) {
        let acts = Advanced.isOn(.actions, store), open = openRoads
        switch road {
        case .screen:
            guard let gate else { return ([], "") }
            var tools: [any Tool] = []
            if acts { tools.append(MacActionTool(gate: gate, log: log)) }
            if Reach.canRead || Reach.canSee { tools.append(ScreenTool(log: log)) }
            if Reach.canSwitch { tools.append(WindowTool(log: log)) }
            tools.append(WatchTool(log: log))
            if Reach.canAct, !Lessons.saved().isEmpty { tools.append(LessonTool(log: log)) }
            return (tools, Self.macGuide(canAct: acts) + " " + Self.screenGuide())
        case .files:
            guard let gate else { return ([], "") }
            return ([TerminalTool(gate: gate, log: log), CheckMacTool(log: log)], Self.checkGuide + " " + Terminal.guide)
        case .talk:
            var tools: [any Tool] = Lookups.isOn(store) ? [MacHelpTool(log: log), LookUpTool(log: log), NewsTool(log: log), WebSearchTool(log: log), ReadPageTool(log: log)] : []
            tools.append(CheckMacTool(log: log))
            if asPet, kind.species == nil { tools.append(RememberKindTool(path: DesktopApp.settings.string(forKey: "pet"))) }
            var guide = (Lookups.isOn(store) ? Self.lookupGuide() + " " : "") + Self.checkGuide
            // Sent here by mistake, she says how to ask, and never that it's done.
            if gate == nil { guide += " " + Self.macGuide(canAct: false) } else {
                let files = open.contains(.files) ? " or look at their files (like \"what's newest in Downloads?\")" : ""
                guide += " Right now you're only answering. If they want you to open or click something (like \"open Safari\")\(files), you can't in this answer, so ask them to say it as a short request. Never say you did it."
                if files.isEmpty { guide += " You can't look at their files until they turn on Look with Terminal commands in Settings > Advanced." }
            }
            return (tools, guide)
        }
    }

    private func take(_ step: Router.Step, _ picture: CGImage?, _ turns: [PetChat.Turn], _ persona: String, _ onText: (String) -> Void) async throws -> String {
        let (tools, guide) = kit(step.road)
        // Questions about files go to a model in Ollama, if there's one for it.
        if step.road == .files, gate != nil, let a = try await TerminalHelper.answer(step.text, Self.recent(turns), persona + " " + guide, tools, store, log) {
            apple = nil; spokeAs = ""; road = .files // Apple's reads what was said the next time it's asked
            onText(a)
            return a
        }
        let plain = persona
        var persona = persona
        if step.road == .talk, !memories.isEmpty {
            persona += Memories.prompt(memories)
            log.keepPrivate(Set(memories.flatMap { Memories.telling($0.text) }).subtracting((turns.map(\.asked) + [step.text]).flatMap(Memories.spoken)))
        }
        // Another pet, a new name or kind, other tools, or another way to go: a new session, which reads what was said so far.
        let key = persona + step.road.rawValue + tools.map(\.name).joined() + "\(Reach.canRead)\(Reach.canSee)\(Reach.canAct)"
        if key != spokeAs { apple = nil; spokeAs = key }
        road = step.road
        // Work in an app goes one small decision at a time. What isn't that carries on below, with all her tools.
        if step.road == .screen, gate != nil, let a = await SmallSteps.run(step.text, log) { onText(a); return a }
        try Task.checkCancellation()
        // For the screen, the button that fits is looked up first. By itself she often says she can't, without looking.
        let text = step.road == .screen && gate != nil ? await Choices.lookFirst(step.text, log) : step.text
        try Task.checkCancellation()
        var instructions = persona + " " + guide
        for attempt in 0..<2 {
            // A second try starts over: the model only holds a few pages of conversation, and lookups fill it quickly.
            if apple == nil || attempt > 0 {
                let before = attempt == 0 ? Self.recent(turns) : []
                apple = before.isEmpty ? LanguageModelSession(tools: tools, instructions: instructions)
                    : LanguageModelSession(tools: tools, transcript: Self.transcript(before, instructions, tools))
            }
            do { return try await stream(apple!, text, picture, onText) }
            catch let e as LanguageModelSession.ToolCallError where e.underlyingError is PetProblem {
                apple = nil // it was going round in circles
                throw e.underlyingError
            }
            catch let e as LanguageModelSession.GenerationError {
                switch e {
                case .exceededContextWindowSize(_):
                    apple = nil
                    if attempt == 0 { continue }
                    throw PetProblem(errorDescription: "That was too much for me to read at once. Try asking a shorter question.")
                case .guardrailViolation(_):
                    apple = nil // a refusal sticks to the conversation otherwise
                    // It may only be something in her memories, like an allergy, so once more without them.
                    if attempt == 0, plain != persona { instructions = plain + " " + guide; spokeAs = ""; continue }
                    throw PetProblem(errorDescription: "Apple's model won't answer that one. Try asking another way.")
                case .unsupportedLanguageOrLocale(_):
                    throw PetProblem(errorDescription: "Apple's model doesn't speak this language yet.")
                default: throw e
                }
            }
        }
        throw PetProblem(errorDescription: "The model didn't say anything back.")
    }

    /// The latest turns that fit comfortably in the model's small memory.
    static func recent(_ turns: [PetChat.Turn]) -> [PetChat.Turn] {
        var room = 4000
        return Array(turns.suffix(8).reversed().prefix { room -= $0.asked.count + $0.answer.count; return room >= 0 }.reversed())
    }

    private static func transcript(_ turns: [PetChat.Turn], _ instructions: String, _ tools: [any Tool]) -> Transcript {
        func text(_ s: String) -> [Transcript.Segment] { [.text(.init(content: s))] }
        return Transcript(entries: [.instructions(.init(segments: text(instructions), toolDefinitions: tools.map { Transcript.ToolDefinition(tool: $0) }))]
            + turns.flatMap { [Transcript.Entry.prompt(.init(segments: text($0.asked))), .response(.init(assetIDs: [], segments: text($0.answer)))] })
    }

    private func stream(_ session: LanguageModelSession, _ text: String, _ picture: CGImage?, _ onText: (String) -> Void) async throws -> String {
        var all = ""
        if let picture {
            guard #available(macOS 27.0, *) else { throw PetProblem(errorDescription: "Apple's model can only look at pictures on macOS 27 or later.") }
            for try await part in session.streamResponse(to: Prompt { text; Attachment(picture) }) { all = part.content; onText(all) }
        } else {
            for try await part in session.streamResponse(to: text) { all = part.content; onText(all) }
        }
        return all
    }

    /// Who's answering: the pet on the desktop, by its own name, kind and pronouns. Unknown kinds stay vague and take their word.
    static func persona(_ name: String, _ kind: PetShelf.Kind, canSave: Bool = false) -> String {
        let g = Gender.current
        let pronouns = g == .male ? " (he/him)" : g == .female ? " (she/her)" : ""
        let what = kind.species.map { ("aeiou".contains($0.lowercased().first ?? "x") ? "an " : "a ") + $0 } ?? "a little desktop pet"
        var s = "You are \(name), \(what)\(pronouns), who lives on someone's Mac desktop."
        if let a = kind.about { s += " About you: \(a)." }
        if kind.species == nil { s += " You don't know what kind of creature you are. If they tell you, believe them and be that\(canSave ? ", and save it with rememberWhatIAm" : "")." }
        return s + " Be genuinely helpful first, with a light touch of personality. Answer in plain text, usually one to three sentences, longer only when needed."
    }

    /// For Apple's model: today's date, which it doesn't know, and when to reach for each lookup.
    private static func lookupGuide() -> String {
        let f = DateFormatter(); f.dateStyle = .full; f.timeStyle = .none; f.locale = Locale(identifier: "en_US")
        return "Today is \(f.string(from: .now)). You know little about recent events and can be wrong on facts, so use your tools: macHelp for how to do something on a Mac, lookUp for what a word or thing is, news for current events, webSearch for anything else, then readPage on the best result if the snippets aren't enough. Never make up facts or addresses. If the tools find nothing, say so."
    }

    private static let checkGuide = "Use checkMac for disk space, battery, memory, network address, uptime, macOS version, busy apps, or whether the internet is connected. You don't know the time: for the time or date, call checkMac with dateAndTime."

    /// What she can do on the Mac. Actions are only offered with Do things on your Mac switched on.
    private static func macGuide(canAct: Bool) -> String {
        return canAct ? "When they ask you to open, show, play, switch or run something, use macAction: open an app, a website (like youtube.com) or part of System Settings, show a folder, Dark or Light Mode, volume, Music, search the web or YouTube (searchWeb), directions in Maps, a screenshot, a new note, turning the screen off, or one of their shortcuts (Home scenes are shortcuts). Only shortcuts are asked first; the rest just happen. Don't tell them to do it themselves when macAction can. Only say it's done if the tool says so."
            : "You can't open apps or websites or change settings here. If asked, say you could if they turn on Do things on your Mac in Settings > Advanced."
    }

    /// Using the screen, watching for things, and lessons. Only what's switched on is mentioned.
    private static func screenGuide() -> String {
        var s = "Use watch when they want to know when a download, a build or an app finishes, or when a web page changes. For a timer or a reminder, use watch with timer. When they want to focus, study or work for a while, use watch with focus."
        if Reach.canRead || Reach.canSee {
            s += " To work on their screen, use screen one step per call and read each result before the next: readWindow first when you need to know what's there, showWhere to point something out, click for a button, link or tab, chooseMenu for a menu command (like File > Export), "
            s += Reach.canAct ? "typeText to type (it never presses Return), pressKeys for keys like command+s or return. For a task with several steps, do them in order and stop if one fails." : "and say you can point but not click until they turn on Click and type for you in Settings > Advanced."
            s += " Never type or read passwords. Only say a step worked if the tool says so."
        } else {
            s += " You can't see or click things on their screen unless they turn on Read what's on screen in Settings > Advanced."
        }
        if Reach.canSwitch { s += " Use windows to switch to, hide, quit or arrange apps." }
        if Reach.canAct, !Lessons.saved().isEmpty { s += " Use lessons for tasks they taught you." }
        return s
    }

    private func askServer(_ text: String, _ picture: CGImage?, _ system: String?, _ hands: [any Tool], _ onText: (String) -> Void) async throws -> String {
        var messages = history + [message(text, picture)]
        if let system { messages.insert(["role": "system", "content": system], at: 0) }
        var body: [String: Any] = ["messages": messages, "stream": true]
        var request: URLRequest
        if brain == .ollama {
            try await Ollama.wake()
            let models = try await Ollama.models()
            guard let model = store.string(forKey: "ollamaModel").flatMap({ models.contains($0) ? $0 : nil }) ?? models.first else {
                throw PetProblem(errorDescription: "Ollama has no chat models yet. Get one in the Ollama app.")
            }
            if picture != nil, try await !Ollama.canSee(model) { throw PetProblem(errorDescription: "\(model) can't look at pictures. Pick a model that can in Settings.") }
            request = URLRequest(url: Ollama.base.appending(path: "api/chat"))
            body["model"] = model
            // Straight to the answer, unless they ticked Think first for this model in Settings.
            let canThink = await Ollama.thinkers().contains(model)
            body["think"] = canThink && OllamaThinking.isOn(model, store)
        } else {
            request = URLRequest(url: try Server.url(store.string(forKey: "serverURL") ?? "", "chat/completions"))
            guard let model = store.string(forKey: "serverModel"), !model.isEmpty else { throw PetProblem(errorDescription: "Choose a model in Settings first.") }
            body["model"] = model
            if let key = Keychain.read(), !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        }
        request.httpMethod = "POST"
        request.timeoutInterval = 180 // big local models take a while to load
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !hands.isEmpty { body["tools"] = try ServerHands.described(hands) }

        // Look, act, check: until it answers without asking for another step.
        var unchecked = false // did something since she last looked
        for _ in 0..<ServerHands.maxRounds {
            body["messages"] = messages
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            // What it says before looking isn't shown yet: it may be wrong.
            let (said, calls) = try await readAnswer(request, unchecked ? { _ in } : onText)
            if calls.isEmpty || hands.isEmpty {
                guard unchecked else { return said }
                guard let seen = await ServerHands.look() else { onText(said); return said }
                unchecked = false
                messages += [["role": "assistant", "content": said], ["role": "user", "content": ServerHands.checkFirst(seen)]]
                continue
            }
            messages.append(["role": "assistant", "content": said.isEmpty ? NSNull() : said as Any, "tool_calls": calls.map {
                ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.arguments.isEmpty ? "{}" : $0.arguments]] as [String: Any]
            }])
            onText("") // so what she's doing shows in place of what she said on the way
            for c in calls {
                try Task.checkCancellation()
                let result = await ServerHands.run(c, hands)
                ServerHands.trace?("\(c.name) \(c.arguments) -> \(result)")
                unchecked = !c.isLooking
                try Task.checkCancellation()
                // Escape or a click on her: done, without asking the model what it thinks of that.
                if Reach.busy, Reach.stopped { onText("Okay, I stopped."); return "Okay, I stopped." }
                messages.append(["role": "tool", "tool_call_id": c.id, "content": result])
            }
        }
        let enough = "That took more steps than I allow myself, so I stopped partway. Have a look at how far I got."
        onText(enough)
        return enough
    }

    /// One answer from the server: its words, and any steps it wants taken.
    private func readAnswer(_ request: URLRequest, _ onText: (String) -> Void) async throws -> (String, [ServerHands.Call]) {
        var calls: [ServerHands.Call] = []
        let (lines, response) = try await Server.session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            var said = ""
            for try await l in lines.lines { said += l; if said.count > 2000 { break } }
            throw PetProblem(errorDescription: Server.complaint(said) ?? "The server said no (\((response as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        var raw = "", pondering = false
        // While a model reasons before it answers, she says so instead of showing the reasoning.
        func ponder() { if !pondering { pondering = true; onText(Self.thinkingLine) } }
        for try await line in lines.lines {
            try Task.checkCancellation()
            let json = line.hasPrefix("data:") ? line.dropFirst(5).trimmingCharacters(in: .whitespaces) : line
            if json == "[DONE]" { break }
            guard let d = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { continue }
            if let problem = Server.complaint(json) { throw PetProblem(errorDescription: problem) }
            let choice = (d["choices"] as? [[String: Any]])?.first
            let delta = choice?["delta"] as? [String: Any], said = d["message"] as? [String: Any]
            if let more = delta?["tool_calls"] as? [[String: Any]] { ServerHands.add(more, to: &calls) }
            let piece = delta?["content"] as? String ?? said?["content"] as? String ?? ""
            // Ollama sends reasoning as "thinking"; OpenAI-style servers as "reasoning_content" or "reasoning".
            let reasoning = said?["thinking"] as? String ?? delta?["reasoning_content"] as? String ?? delta?["reasoning"] as? String ?? ""
            if piece.isEmpty, !reasoning.isEmpty, Self.withoutThinking(raw).isEmpty { ponder(); continue }
            guard !piece.isEmpty else { continue }
            raw += piece
            let shown = Self.withoutThinking(raw)
            if !shown.isEmpty { onText(shown) } else if raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<think>") { ponder() }
        }
        // Some servers leave out the ids, which the results have to name.
        for i in calls.indices where calls[i].id.isEmpty { calls[i].id = "step-\(i)-\(UUID().uuidString.prefix(8))" }
        return (Self.withoutThinking(raw), calls.filter { !$0.name.isEmpty })
    }

    static let thinkingLine = "Let me think about that…"

    /// Some models write their reasoning first, between think tags.
    nonisolated static func withoutThinking(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("<think>") else { return "<think>".hasPrefix(t) ? "" : t }
        guard let end = t.range(of: "</think>") else { return "" }
        return t[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum Ollama {
    static let base = URL(string: "http://localhost:11434")!

    /// Chat models already on this Mac.
    static func models() async throws -> [String] {
        struct Tags: Decodable { struct M: Decodable { let name: String; let capabilities: [String]? }; let models: [M] }
        let (d, _) = try await Server.session.data(from: base.appending(path: "api/tags"))
        return try JSONDecoder().decode(Tags.self, from: d).models
            .filter { $0.capabilities?.contains("completion") ?? !$0.name.contains("embed") }.map(\.name)
    }

    /// Whether a model takes pictures. Older versions don't say, so it's worth a try.
    static func canSee(_ model: String) async throws -> Bool {
        struct Tags: Decodable { struct M: Decodable { let name: String; let capabilities: [String]? }; let models: [M] }
        let (d, _) = try await Server.session.data(from: base.appending(path: "api/tags"))
        return try JSONDecoder().decode(Tags.self, from: d).models.first { $0.name == model }?.capabilities?.contains("vision") ?? true
    }

    /// Models that can reason before answering, for the Think first checkbox.
    static func thinkers() async -> Set<String> {
        struct Tags: Decodable { struct M: Decodable { let name: String; let capabilities: [String]? }; let models: [M] }
        guard let (d, _) = try? await Server.session.data(from: base.appending(path: "api/tags")),
              let t = try? JSONDecoder().decode(Tags.self, from: d) else { return [] }
        return Set(t.models.filter { $0.capabilities?.contains("thinking") == true }.map(\.name))
    }

    /// Models sitting in memory right now.
    static func loaded() async -> [String] {
        struct PS: Decodable { struct M: Decodable { let name: String }; let models: [M] }
        var r = URLRequest(url: base.appending(path: "api/ps")); r.timeoutInterval = 3
        guard let (d, _) = try? await Server.session.data(for: r), let ps = try? JSONDecoder().decode(PS.self, from: d) else { return [] }
        return ps.models.map(\.name)
    }

    /// Frees a model's memory right away, like `ollama stop`.
    static func unload(_ model: String) async throws {
        var r = URLRequest(url: base.appending(path: "api/generate"))
        r.httpMethod = "POST"; r.timeoutInterval = 10
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "keep_alive": 0])
        let (_, response) = try await Server.session.data(for: r)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw PetProblem(errorDescription: "Ollama didn't unload \(model).") }
    }

    /// The model the pet answers with: the one chosen in Settings, or Ollama's first.
    static func current(_ store: UserDefaults) async -> String? {
        guard let all = try? await models() else { return nil }
        return store.string(forKey: "ollamaModel").flatMap { all.contains($0) ? $0 : nil } ?? all.first
    }

    static func isAwake() async -> Bool {
        var r = URLRequest(url: base.appending(path: "api/version")); r.timeoutInterval = 2
        return ((try? await Server.session.data(for: r))?.1 as? HTTPURLResponse)?.statusCode == 200
    }

    /// Opens the Ollama app quietly if it isn't running.
    @MainActor static func wake() async throws {
        if await isAwake() { return }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.ollama") else {
            throw PetProblem(errorDescription: "Ollama isn't installed. Get it from ollama.com.")
        }
        let quiet = NSWorkspace.OpenConfiguration()
        quiet.activates = false
        quiet.hides = true
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: quiet)
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(500))
            if await isAwake() { return }
        }
        throw PetProblem(errorDescription: "Ollama is taking too long to start. Try again in a moment.")
    }
}

enum Server {
    /// Keeps no cookies or cache.
    static let session = URLSession(configuration: .ephemeral)

    static func url(_ typed: String, _ path: String) throws -> URL {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: t), let host = u.host(), ["http", "https"].contains(u.scheme) else {
            throw PetProblem(errorDescription: "Add the server's address in Settings, such as http://localhost:1234/v1")
        }
        guard u.scheme == "https" || isLocal(host) else {
            throw PetProblem(errorDescription: "Use an https address, so your messages and key can't be read on the way.")
        }
        return u.appending(path: path)
    }

    static func isLocal(_ h: String) -> Bool {
        if h == "localhost" || h == "::1" || h.hasSuffix(".local") { return true }
        let n = h.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard n.count == 4, h.split(separator: ".").count == 4 else { return false }
        return n[0] == 127 || n[0] == 10 || (n[0] == 192 && n[1] == 168) || (n[0] == 172 && (16...31).contains(n[1]))
    }

    static func models(_ address: String) async throws -> [String] {
        struct List: Decodable { struct M: Decodable { let id: String }; let data: [M] }
        var r = URLRequest(url: try url(address, "models"))
        r.timeoutInterval = 10
        if let key = Keychain.read(), !key.isEmpty {
            // Claude's chat address takes the key the usual way, but its list of models wants it like this.
            if r.url?.host() == "api.anthropic.com" {
                r.setValue(key, forHTTPHeaderField: "x-api-key")
                r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            } else { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        }
        let (d, response) = try await session.data(for: r)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw PetProblem(errorDescription: complaint(String(decoding: d.prefix(2000), as: UTF8.self)) ?? "The server didn't list its models.")
        }
        return try JSONDecoder().decode(List.self, from: d).data.map(\.id).sorted()
    }

    /// Pulls the message out of {"error": "..."} or {"error": {"message": "..."}}.
    static func complaint(_ json: String) -> String? {
        guard let d = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], let e = d["error"], !(e is NSNull) else { return nil }
        return e as? String ?? (e as? [String: Any])?["message"] as? String ?? "The server reported a problem."
    }
}

/// The server key lives in the Keychain, never in settings files.
enum Keychain {
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "Code Cat", kSecAttrAccount: "server-key"]

    static func read() -> String? {
        var out: CFTypeRef?
        let q = item.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    /// Looks without reading it, so macOS has nothing to ask.
    static var hasKey: Bool { SecItemCopyMatching(item as CFDictionary, nil) == errSecSuccess }

    static func save(_ key: String) {
        SecItemDelete(item as CFDictionary)
        guard !key.isEmpty else { return }
        SecItemAdd(item.merging([kSecValueData: Data(key.utf8)]) { $1 } as CFDictionary, nil)
    }
}
