import Foundation
import FoundationModels
import os

/// Which way a request goes before Apple's model starts on it. The model is small: it picks better from two or three
/// tools than from twelve, and it shouldn't hold a terminal while it's clicking, or a mouse while it's chatting.
///
/// 1. `plan`: word rules. They take no time and settle most requests.
/// 2. `judge`: for the rest, Apple's model picks one of three, with nothing else to think about.
/// 3. Still not sure: she answers in words, which can't do any harm, or asks which of two they meant.
///
/// The roads only decide which tools she's offered. Every check a tool makes before it does something stays as it is.
enum Road: String, CaseIterable, Sendable {
    /// Does things on the Mac: apps, windows, clicking, typing, music, watching for something to finish.
    case screen
    /// Looks at files and folders with terminal commands.
    case files
    /// Answers, chats and looks things up. Can't change anything.
    case talk
}

enum Router {
    /// The exchange before this one, for "now close it" and "which one is biggest?".
    struct Last: Sendable { var asked: String, answer: String, road: Road? }
    struct Step: Equatable, Sendable { var road: Road, text: String }

    enum Plan: Equatable, Sendable {
        /// One step, or two when they asked for two different kinds of thing.
        case go([Step])
        /// The rules can't tell. `maybe` is what the words hint at.
        case unclear(maybe: Set<Road>)
    }

    // MARK: Rules

    private static func words(_ s: String) -> String {
        let plain = s.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "'", with: "")
        return String(plain.map { $0.isLetter || $0.isNumber || ".+/~>#%".contains($0) ? $0 : " " })
            .split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
    private static func has(_ s: String, _ pattern: String) -> Bool { match(s, "(?<![a-z0-9])(?:\(pattern))(?![a-z0-9]|\\.[a-z0-9])") }
    private static func starts(_ s: String, _ pattern: String) -> Bool { match(s, "^(?:\(pattern))(?![a-z0-9])") }

    /// Kept once made: a request goes through a few dozen of these.
    private static func match(_ s: String, _ pattern: String) -> Bool {
        let r = made.withLock { kept -> NSRegularExpression? in
            if let r = kept[pattern] { return r }
            let r = try? NSRegularExpression(pattern: pattern); kept[pattern] = r; return r
        }
        return r?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    private static let made = OSAllocatedUnfairLock<[String: NSRegularExpression]>(initialState: [:])

    /// "Hey Aster, could you please open Safari for me" is "open safari for me".
    private static let polite = "hey|hi|hello|ok|okay|so|um+|uh+|well|now|then|and|also|oh|yo|pls|plz|please|kindly|just|quickly|actually|sorry|dear|sweetie|kitty|cat|buddy|bro|dude|man"
        + "|(?:can|could|would|will|cld|can) (?:you|u|ya)(?: please| pls| plz| kindly)?(?: be able to| help me(?: to)?)?|do you think you (?:can|could)|would you mind|(?:are|r) (?:you|u) able to|(?:is it|is there any way) (?:possible )?(?:for you )?to"
        + "|(?:i|id) (?:want|need|like|would like|would love|wanna)(?: for)? (?:you|u) to|(?:i|id) (?:want to|need to|like to|would like to|wanna|gotta|have to)|i was wondering if you could|lets|let us|go ahead and|try to|try and|help me(?: to)?|quick question|excuse me|use (?:the )?terminal to|good (?:morning|afternoon|evening)|for me"
    private static func bare(_ s: String, name: String) -> String {
        var t = s
        // "I'm about to leave, so could you please close everything": what they ask for is what counts.
        if let ask = t.range(of: "(?<![a-z0-9])(?:(?:can|could|would|will) (?:you|u)|is it possible to|please|kindly)(?: please| kindly| perhaps| maybe| just| be so kind as to| be able to| go ahead and| mind)* (?=(?:\(doing)|\(finding)|read|write)(?![a-z0-9]))", options: .regularExpression), ask.lowerBound > t.startIndex { t = String(t[ask.upperBound...]) }
        let call = name.isEmpty ? polite : polite + "|" + NSRegularExpression.escapedPattern(for: words(name))
        while let r = t.range(of: "^(?:\(call))(?![a-z0-9])\\s*", options: .regularExpression), !r.isEmpty, r.upperBound < t.endIndex { t.removeSubrange(r) }
        return t
    }

    /// The request as the rules see it: lower case, no punctuation, no politeness.
    @MainActor static func plain(_ said: String) -> String { bare(words(said), name: Reach.pet?.sprites.name ?? "") }

    private static let place = "downloads?(?: folder)?|desk ?top|documents?(?: folder)?|home folder|pictures folder|movies folder|music folder|trash|usb(?: stick| drive)?|external drive"
    private static let fileWord = "file[sz]?|folders?|subfolders?|director(?:y|ies)|pdfs?|zips?|dmgs?|jpe?gs?|pngs?|mp3s?|mp4s?|docx?|xlsx?|csvs?|txt|spreadsheets?|screenshots?|installers?|[a-z0-9_-]+\\.(?:txt|md|pdf|csv|docx?|xlsx?|pages|numbers|key|jpe?g|png|heic|mov|mp4|mp3|zip|dmg|py|js|swift|json|html|log)|~/\\S*"
    /// Things people keep that are usually files. Only with a word that says they're looking for it on this Mac.
    private static let kept = "photos?|pictures?|pics?|videos?|movies?|songs?|resume|cv|essay|homework|letter|report|taxes|tax (?:stuff|forms?|return)|receipts?|invoices?|lease|contract|recipes?|notes|papers?|presentation|slides|scans?|backup|thing|stuff|document|doc"
    /// A part of a window.
    private static let part = "buttons?|menus?|menu bar|tabs?|icons?|links?|checkbox|box|toolbar|sidebar|pop ?up|dialog|windows?|cursor|screen|scroll ?bar"
    /// Words that mean what's in front of them now.
    private static let here = "(?:on|in|at|read|see|off|from) (?:my|the|this|that) (?:screen|window|page|tab|website|webpage|web page|site|article|email|message|popup|pop up|error|error message|dialog|box)|on here|on screen|onscreen|(?:this|that) (?:screen|window|page|tab|error|error message|popup|pop up|dialog|article|email|website|webpage|message|site|form|button|box|document|doc|file|picture|paragraph)|(?:im|i am|am i) looking at|in front of me|(?:my|the) screen"

    private static let doing = "open(?: up)?|close(?: out)?|quit|exit|launch|start(?: up)?|restart|reopen|click(?: on)?|press|hit|tap(?: on)?|select|choose|pick|scroll|switch|swap|minimi[sz]e|maximi[sz]e|hide|unhide|play|pause|resume|unpause|skip|mute|unmute|undo|redo|paste|drag|drop|resize|shrink|enlarge|zoom|center|type(?: in| out)?|turn|lower|raise|crank|dim|brighten|set|toggle|enable|disable|run|go (?:to|back|forward|full screen|fullscreen)|take me to|bring (?:up|back)|pull up|put|move|shut(?: down| off)?|point|show me where|untick|uncheck|tick|submit|send|reply|bookmark|refresh|reload|sign|log|print|highlight|fill|make|save|copy|cut|stop|navigate|head (?:to|over to)|visit|get rid of|clear|add|crop|rename|delete|remove|trash|increase|decrease|change|push|slide|shift|take me back|rewind|replay|shuffle|next|previous|arrange|snap|dismiss|accept|cancel|attach|upload|download|install|update"
    /// Of those, the ones that could as easily be about words or files: "make a list of ideas", "add 5 and 7", "sign of rain".
    private static let loose = "make|save|copy|cut|set|run|add|send|reply|print|fill|get rid of|clear|move|put|rename|delete|remove|trash|change|point|sign|log|stop|pick|choose|select|start|hit|drop|cancel|download|install|update|upload|accept|next|previous|increase|decrease|attach|crop|highlight|turn|push|shift"
    private static let sound = "volume|sound|music|song|track|playlist|album|spotify|podcast|dark mode|light mode|brightness|wi ?fi|bluetooth|do not disturb|night shift|settings?|full ?screen|shortcut|speakers?|lights?|sleep"
    private static let app = "safari|chrome|firefox|browser|mail|messages|notes|calendar|finder|photos|facetime|maps|reminders|preview|textedit|text edit|pages|numbers|keynote|word|excel|powerpoint|outlook|zoom|slack|discord|spotify|itunes|apple music|youtube|netflix|gmail|facebook|amazon|instagram|tiktok|calculator|terminal|system settings|system preferences|app store|dictionary|apps?|program|facetime|whatsapp|minecraft|roblox|steam"

    private static let changes = "delete|remove|trash|move|rename|copy|duplicate|get rid of|clear(?: out)?|empty|clean(?: up| out)?|organi[sz]e|sort(?: out)?|tidy(?: up)?|zip|unzip|compress|(?:make|create|add)(?: me)?(?: a| another)?(?: new)? folder"
    private static let finding = "find|locate|look (?:for|in|through|inside|at)|search(?: for| in| through)?|check(?: in| if)?|list(?: out)?|count|show(?: me)?|tell me|see|figure out|read(?: me)?|give me|see if|get me"
    private static let asking = "whats?|what is|what are|which|how (?:many|much|big|large|old|long)|wheres?|where (?:is|are|did|do|r)|is there|are there|do i|did i|have i|is my|are my|does|when did|any|got any|cant find|lost|looking for|biggest|largest|newest|latest|most recent|oldest|smallest|recently|last thing|huge|large|taking up|hogging|eating"
    private static let missing = "cant find|cannot find|lost|misplaced|looking for|where did (?:i|my|the|that)|where (?:is|are) my|wheres my|did i (?:save|put|keep|download|already)|i saved|i downloaded|somewhere (?:on|in)|on (?:this|my) (?:mac|computer|laptop|machine)|have i got|do i (?:still )?have|got saved|disappeared|where (?:it|they|that) went"

    /// What the words alone say, or nil.
    private static func byWords(_ whole: String, _ s: String, last: Last?) -> (road: Road?, maybe: Set<Road>) {
        // Small talk and thanks.
        if starts(whole, "(?:hi|hello|hey|yo|thanks|thank you|thx|ty|good (?:morning|night|evening|afternoon|job|girl|boy|kitty)|bye|goodbye|lol|haha+|wow|nice|cool|great|awesome|i love you|love you|sorry|never ?mind|nvm)(?: .{0,18})?$"),
           !has(whole, doing), !has(whole, finding) { return (.talk, []) }

        // The Mac itself, answered without touching it.
        if !starts(s, doing), has(whole, "battery|disk space|storage(?: space)? (?:is |do i have )?left|(?:enough|free|how much) (?:\\w+ )?(?:space|storage)|space (?:is |do i have )?left|ip address|uptime|macos version|how much (?:memory|ram)"), !has(whole, "which|taking up|biggest|largest|icon|how big") { return (.talk, []) }

        // How to do it, or what it means, is an answer, even when it's about buttons. What to press right here is the screen.
        // With a reason in front ("my screen's a mess, so could you list…"), only what they ask for says where.
        let onScreen = has(whole.hasSuffix(s) && whole.count - s.count > 40 ? s : whole, here)
        if has(whole, "how many (?:photos|pictures|videos|songs|notes)|(?:written|whats) (?:inside|in) the (?:note|letter|list)"), has(whole, "i|my") { return (.files, []) }
        if has(whole, "my (?:\(place)|[a-z]+) folders?|my files"), has(whole, "why|how many"), !has(whole, "how (?:do|can|to)") { return (.files, []) }
        if has(whole, "where (?:do|should|would|can) (?:i|you|u) (?:click|press|tap|go|type|find)|what (?:do|should) i (?:click|press|tap)|which (?:button|one do i|menu|tab)") { return (.screen, []) }
        if has(whole, "how (?:do|does|can|could|would|should) (?:i|you|u|we|one|someone|people)|how to|hows? come|whats the (?:best )?way to|whats the shortcut|the shortcut for|figure out the shortcut|on (?:the|my) keyboard to|walk me through|guide me|make it sound|explain (?:how|why|what)|teach me|what happens (?:if|when)|should i|is it (?:safe|ok|okay|bad)|do i need to|why (?:is|are|does|do|did|cant|wont|isnt|doesnt|would)") {
            return onScreen && !has(whole, "how to|how (?:do|can) i") ? (.screen, [.screen, .talk]) : (.talk, [])
        }
        if has(whole, "what (?:does|do|is the meaning of) .{1,40} mean"), !onScreen, !has(whole, "what (?:does|do) (?:this|that|it|these)") { return (.talk, []) }
        if has(s, "^when .{3,50} (?:finish(?:es)?|is done|is finished|is ready|completes?)"), !has(whole, "when (?:does|do|did|will|is|was)") { return (.screen, []) }
        if has(whole, "if (?:you|u) (?:just |could |can )?(?:click|press|tap|hit)") { return (.screen, []) }
        if has(whole, "(?:tell|let|warn|notify|ping|alert|ask|give) me (?:a shout |a heads up )?(?:know )?(?:when|once|as soon as)|watch (?:for|my|the|this)|keep an eye|(?:is|are) (?:my|the|that) downloads? (?:done|finished|ready)") { return (.screen, []) }

        // One of her ready-made actions, like a timer or a web search.
        if MacActions.asksForOne(s) { return (.screen, []) }

        // Files: something kept on this Mac, and wanting to know about it.
        if has(s, "^(?:find|search for|look for|check) .{0,20}(?:emails?|messages?|texts?|link|button|tab|website|page)"), !has(s, fileWord) { return (.screen, []) }
        let file = has(s, fileWord), spot = has(s, place), asks = has(whole, asking) || starts(s, finding), lost = has(whole, missing), keeps = has(s, kept)
        // Photos, Notes and Pages are apps, and also things people have.
        let inApp = has(s, app), onlyApp = has(s.replacingOccurrences(of: "\\b(?:photos|notes|pages|numbers|word|messages)\\b", with: "", options: .regularExpression), app), thisOne = has(s, "(?:this|that|the current|the open|these|those) (?:file|folder|document|doc|pdf|spreadsheet|screenshot|download|one)")
        let does = starts(s, doing), looseVerb = starts(s, loose)
        if starts(s, changes), file || spot, !inApp, !thisOne, !has(s, "window|icon|button|tab") { return (.files, []) }
        if starts(s, "open|show(?: me)?|bring up|pull up|go to|take me to"), has(s, "(?:my|the) (?:\(place))$|(?:\(place)) folder$"), !has(whole, "whats? in|biggest|newest|latest|how many") { return (.screen, []) }
        if has(s, "^(?:whats|what is|what are|whos|who is) (?:an?|some) ") || starts(s, "(?:whats|what is) an? [a-z]+") { return (.talk, []) }
        if !does || has(s, "^make (?:me )?a list of") {
            if asks || lost, (file && !onScreen) || (spot && !inApp) { return (.files, []) }
            if has(whole, "biggest|largest|heaviest|newest|most recent|oldest|smallest|most space"), has(whole, "my|these|of the"), keeps, !onlyApp, !onScreen { return (.files, []) }
            if lost || starts(s, "(?:find|locate|look for|search for) (?:my|the|that)"), keeps, !onlyApp { return (.files, []) }
            if file || spot, !onScreen { return (nil, [.files, .talk]) }
        }

        // What's in front of them, and where a button is.
        if onScreen || has(whole, "what (?:does|do|is) (?:this|that|it|these) (?:say|saying|mean|asking|for)|whats (?:this|that|it) (?:say|saying|mean|asking|for)|(?:turn|shut|switch) (?:it|that|this|them) (?:on|off|up|down)"), !does { return (.screen, []) }
        if has(whole, "where(?:s| is| are)? (?:the|my|a|that) .{0,30}(?:\(part)|settings?)|show me where|point (?:to|at|out|me)|whats? (?:on|open)(?: on)? (?:my|the) screen|what (?:apps|windows|programs)(?: do i have| are| have i)?(?: got)? (?:open|running)|what did you just do") { return (.screen, []) }

        // Asked to do something.
        if does {
            if has(s, "^(?:play|pick|choose|run|start) (?:a |an )?(?:game|word|number|name|riddle|trivia|20 questions|story)|^(?:make|add|set|start) (?:me )?(?:up )?(?:a |an |some )?(?:list|joke|story|poem|song|plan|schedule|recipe|meal|quiz|rhyme|haiku|name)|^make me (?:laugh|smile|happy|feel)|^(?:add|take|divide|multiply) \\d") { return (.talk, []) }
            if !looseVerb { return (.screen, []) }
            if has(s, sound) || has(s, app) || has(s, part) || onScreen || thisOne || has(s, "^(?:\(loose)) (?:it|this|that|these|those|them|everything|all)(?: .*)?$|^(?:turn|put|set) .{0,30}(?:on|off|up|down|left|right|half|side|\\d+%?)$|^stop$|^(?:next|previous)(?: one)?$|^(?:save|print|cancel|submit|send)$") { return (.screen, []) }
            return (nil, [.screen, .talk])
        }
        if has(s, "^write (?:down )?.+ (?:in|into|on) (?:my |the |a new |a |this )?(?:\(app)|document|page|box|search bar|note)"), !has(s, "^write (?:me )?(?:a|an) ") { return (.screen, []) }
        if has(s, "^(?:\(sound)|louder|quieter|softer|too loud|too quiet|too bright|too dark|next song|skip|back|scroll down|scroll up|full ?screen|bigger|smaller)(?: (?:up|down|on|off|please|pls|plz|max|\\d+%?))*$|^its? (?:way |so |really |a bit |a little )?too (?:loud|quiet|bright|dark)|cant hear (?:it|this|the|my|anything)") { return (.screen, []) }

        if starts(s, "read(?: me)?"), !file, has(s, "email|message|article|page|box|window|screen|what") { return (.screen, []) }
        if starts(s, "watch|listen to|get (?:in)?to|get on|mark|use"), inApp || has(s, sound) || has(s, "^mark (?:this|it|that|them|all)|^listen to") { return (.screen, []) }

        // About something of theirs, but not what: "where did I put that list?", "which one takes up the most space?"
        if has(whole, "did i|do i have|have i|i (?:put|saved?|made|have|wrote)|here|these|this|those|open|most space") , has(whole, "how many|which|where|wheres|find|show me|what|whats"), !has(whole, "should|mean|you") { return (nil, []) }

        // Plain questions, and things to write or look up.
        if starts(s, "who|whos|what|whats|when|whens|why|how|hows|is|are|was|were|does|do|did|will|would|should|which|wheres?|define|explain|describe|look up|google|search (?:for|up|the web|online|google)|search|news|weather|translate|spell|calculate|convert|tell me (?:a|an|about|something|more|what|who|why|how|another)|write|draft|compose|summari[sz]e|recommend|suggest|give me|teach|sing|rhyme|brainstorm|come up with|compare|guess|say|im|i am|i feel|i like|i love|i hate|i had|i think|my|you|your|youre|u|ur"),
           !inApp || starts(s, "who|whos|when|why|how|what|whats|is|are|does|do") { return (.talk, []) }
        return (nil, file || spot || keeps ? [.files, .talk] : inApp ? [.screen, .talk] : [])
    }

    /// Whether it only makes sense after what was said before.
    private static func leans(_ s: String) -> Bool {
        s.split(separator: " ").count <= 9 && has(s, "it|its|that|this|them|they|those|these|one|ones|there|same|another|other|again|else|more|instead|first|second|third|last|yes|yeah|yep|yup|sure|no|nope|ok|okay|do it|go ahead|what about|how about|and")
    }

    static func plan(_ said: String, name: String = "", last: Last? = nil) -> Plan {
        if let two = twoParts(said, name: name) { return .go(two) }
        let whole = words(said), s = bare(whole, name: name)
        guard !whole.isEmpty else { return .go([Step(road: .talk, text: said)]) }
        if let last, let before = last.road, leans(whole) {
            // "Yes", "the other one" and "what about Documents?" carry on with whatever it was.
            if starts(whole, "(?:yes|yeah|yep|yup|sure|ok|okay|do it|go ahead|no|nope|try again|again|what about|how about|and(?: the| in| what about)?|the (?:first|second|third|last|other)|same|one more|more|another|keep going)(?: .{0,30})?$"),
               !starts(s, doing), !has(whole, "thanks|thank you") { return .go([Step(road: before, text: said)]) }
            // "How big is it?" is about the file, if that's what they were talking about.
            if before != .talk, !starts(s, doing), has(whole, asking + "|when|read|show|open|inside"), !has(whole, "who|how (?:do|does|can|should)|you|your|weather|news|mean|means") { return .go([Step(road: before, text: said)]) }
        }
        let r = byWords(whole, s, last: last)
        return r.road.map { .go([Step(road: $0, text: said)]) } ?? .unclear(maybe: r.maybe)
    }

    /// "Find my newest download and then open Safari": split only when the rules are sure of both halves and they go different ways.
    private static func twoParts(_ said: String, name: String) -> [Step]? {
        // "It's messy, and I want to clear some space, so is it possible to…" is one request with a reason in front.
        guard !has(words(said), "so (?:is it|could|can|would|i)|because|since") else { return nil }
        for joint in [#/[,.;]?\s+(?:and\s+)?then\s+/#.ignoresCase(), #/[,;]?\s+and\s+(?:also\s+)?/#.ignoresCase()] {
            for m in said.matches(of: joint) {
                let a = String(said[..<m.range.lowerBound]), b = String(said[m.range.upperBound...])
                let wa = words(a), wb = words(b), sb = bare(wb, name: name)
                guard wa.split(separator: " ").count > 1, wb.split(separator: " ").count > 1,
                      starts(sb, doing + "|" + finding + "|look up|google|write|explain") || starts(wb, "whats|what is|how many|which"),
                      let ra = byWords(wa, bare(wa, name: name), last: nil).road, let rb = byWords(wb, sb, last: nil).road, ra != rb,
                      // "Open YouTube and search for cats" stays in YouTube.
                      !((starts(bare(wa, name: name), doing) || ra == .screen) && starts(sb, "search|look|find|type|write|check|read|see|tell me (?:what|which|if|how|who) (?:it|this|that|the|they)")) else { continue }
                return [Step(road: ra, text: a), Step(road: rb, text: b)]
            }
        }
        return nil
    }

    // MARK: Apple's model, for the rest

    @Generable enum Kind { case useApps, findFiles, answer }
    @Generable struct Choice { @Guide(description: "What the message needs") var kind: Kind }

    private static let judging = """
        You sort messages people send to a helper on their Mac. Pick what the message needs.
        useApps: act in apps, like open, click, type, play, or read what is on the screen.
        findFiles: find or count their own saved files, or say what is in a file or folder.
        answer: a question, a fact, news, advice, writing help, a feeling or small talk.
        Examples:
        "gimme some tunes" is useApps
        "the thing I saved yesterday, is it still around" is findFiles
        "dinner ideas" is answer
        """

    /// Nil when it can't say, or takes longer than `patience`.
    static func judge(_ said: String, last: Last? = nil) async -> Road? {
        guard SystemLanguageModel.default.isAvailable else { return nil }
        let before = last.map { "Just before, they said \"\($0.asked.prefix(120))\" and the helper answered \"\($0.answer.prefix(160))\".\n" } ?? ""
        let prompt = before + "Message: \"\(said.prefix(400))\""
        return await withTaskGroup(of: Road?.self) { g in
            g.addTask {
                let session = LanguageModelSession(instructions: judging)
                switch try? await session.respond(to: prompt, generating: Choice.self, options: GenerationOptions(samplingMode: .greedy)).content.kind {
                case .useApps: return .screen
                case .findFiles: return .files
                case .answer: return .talk
                case nil: return nil
                }
            }
            g.addTask { try? await Task.sleep(for: patience); return nil }
            defer { g.cancelAll() }
            return await g.next() ?? nil
        }
    }
    nonisolated(unsafe) static var patience = Duration.seconds(3)   // the checks wait longer, so a busy Mac can't change a score

    // MARK: Both together

    enum Decision: Equatable, Sendable { case go([Step]), ask(said: String, between: [Road]) }

    /// `open`: the roads that are switched on. Talking always is.
    static func decide(_ said: String, name: String = "", last: Last? = nil, open: Set<Road> = Set(Road.allCases)) async -> Decision {
        guard open != [.talk] else { return .go([Step(road: .talk, text: said)]) }
        func usable(_ r: Road) -> Road {
            if open.contains(r) { return r }
            // Without the terminal she can still show a folder.
            return r == .files && open.contains(.screen) ? .screen : .talk
        }
        switch plan(said, name: name, last: last) {
        case .go(let steps):
            let s = steps.map { Step(road: usable($0.road), text: $0.text) }
            return .go(Set(s.map(\.road)).count == 1 && s.count > 1 ? [Step(road: s[0].road, text: said)] : s)
        case .unclear(let maybe):
            guard let pick = await judge(said, last: last) else { return .go([Step(road: .talk, text: said)]) }
            // The words point one way and the model another: a short question beats doing the wrong thing.
            if !maybe.isEmpty, !maybe.contains(pick), usable(pick) != .talk {
                let between = ([pick] + maybe.sorted { $0.rawValue < $1.rawValue }).map(usable).reduce(into: [Road]()) { if !$0.contains($1) { $0.append($1) } }
                if between.count > 1 { return .ask(said: said, between: Array(between.prefix(2))) }
            }
            return .go([Step(road: usable(pick), text: said)])
        }
    }

    static func question(_ between: [Road]) -> String {
        let ways = between.map { r in switch r { case .screen: "do that on your Mac"; case .files: "look through your files"; case .talk: "just answer" } }
        return "Should I \(ways.joined(separator: ", or "))?"
    }

    /// Which one they meant, from their reply. Nil when it's something else, and then it's a new request.
    static func picked(_ reply: String, from between: [Road]) -> Road? {
        let s = words(reply)
        guard s.split(separator: " ").count <= 8 else { return nil }
        if starts(s, "(?:yes|yeah|yep|sure|ok|okay|the first(?: one)?|first(?: one)?|do it)$") { return between.first }
        if starts(s, "(?:the )?(?:second|last|other)(?: one)?$") { return between.last }
        let said = between.filter { r in switch r {
            case .screen: has(s, "do (?:it|that)(?: on)?|on (?:my|the) (?:mac|screen|computer)|screen|mac")
            case .files: has(s, "files?|folders?|look(?: through)?")
            case .talk: has(s, "answer|tell me|explain|just (?:answer|talk|say)")
        } }
        return said.count == 1 ? said[0] : nil
    }
}
