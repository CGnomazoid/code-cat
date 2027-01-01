import Foundation
import FoundationModels
import Observation

/// One thing someone told their pet about themselves, in their own words.
struct MemoryNote: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var date = Date.now
}

/// What your pet remembers about you from one chat to the next. Kept in one file on this Mac. Only Apple's built-in model
/// ever gets it: never Claude, ChatGPT, Ollama or a server. `LookupLog.keepPrivate` holds its words back from web searches.
///
/// Notes are always the person's own words, never the model's, so nothing made up gets saved:
/// - "Remember that my sister is Amy", "forget my sister" and "what do you remember?" are word rules. No model is asked.
/// - Things said in passing, like "I'm vegetarian", are cut out by word rules (`told`), and Apple's model only says whether
///   each is worth keeping (`isLasting`). Her bubble shows what was kept, with a way to undo it.
@MainActor @Observable
final class Memories {
    /// Settings > Memory: "Remember things about me". On unless they turn it off.
    nonisolated static let key = "remember"
    nonisolated static func isOn(_ store: UserDefaults) -> Bool { store.object(forKey: key) as? Bool ?? true }

    nonisolated static let most = 50, longest = 160
    /// What fits in a prompt next to her tools and the chat, in characters. Apple's model is small.
    nonisolated static let room = 700
    static let home = URL.applicationSupportDirectory.appending(path: "Code Cat/Memories.json")

    /// Oldest first.
    private(set) var all: [MemoryNote] = []
    @ObservationIgnored private let file: URL

    init(file: URL) {
        self.file = file
        guard let d = try? Data(contentsOf: file) else { return }
        if let s = try? JSONDecoder().decode([MemoryNote].self, from: d) { all = s; return }
        // Unreadable: set aside, so the next save doesn't write over it.
        try? FileManager.default.moveItem(at: file, to: file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json"))
    }

    // MARK: Changing them

    enum Added { case new(MemoryNote, instead: MemoryNote?), known, full, empty }

    @discardableResult
    func add(_ text: String) -> Added {
        let t = Self.tidy(text)
        guard !t.isEmpty else { return .empty }
        guard !all.contains(where: { Self.plain($0.text) == Self.plain(t) }) else { return .known }
        // A new favorite color takes the old one's place.
        var old: MemoryNote?
        if let s = Self.subject(t) { old = all.first { Self.subject($0.text) == s } }
        guard old != nil || all.count < Self.most else { return .full }
        let new = MemoryNote(text: t)
        all = all.filter { $0.id != old?.id } + [new]
        save()
        return .new(new, instead: old)
    }

    func edit(_ id: UUID, _ text: String) {
        let t = Self.tidy(text)
        guard !t.isEmpty, let i = all.firstIndex(where: { $0.id == id }), all[i].text != t else { return }
        all[i].text = t
        save()
    }

    func delete(_ id: UUID) { all.removeAll { $0.id == id }; save() }
    func deleteAll() { all = []; save() }
    /// Puts one back where it was.
    func restore(_ n: MemoryNote) {
        guard !all.contains(where: { $0.id == n.id }) else { return }
        all.insert(n, at: all.firstIndex { $0.date > n.date } ?? all.count)
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(all).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) // just for this account
        } catch { record.error("memories: \(error.localizedDescription, privacy: .public)") }
    }

    // MARK: For her model

    /// The notes that go with a question: all of them when they fit, otherwise the ones that share its words, then the newest.
    func notes(for question: String) -> [MemoryNote] {
        let asked = Set(Self.telling(question))
        let ranked = all.enumerated().sorted { a, b in
            let x = Self.telling(a.element.text).filter(asked.contains).count, y = Self.telling(b.element.text).filter(asked.contains).count
            return x == y ? a.offset > b.offset : x > y
        }
        // A joke needs none of it, and Apple's model can't leave it out of one: it joked about someone's allergy.
        if Self.has(question, "\\b(?:jokes?|riddles?|puns?|fun facts?|trivia)\\b"), !ranked.contains(where: { Self.telling($0.element.text).contains(where: asked.contains) }) { return [] }
        var left = Self.room
        let fits = Set(ranked.prefix { left -= $0.element.text.count + 5; return left >= 0 }.map(\.element.id))
        return all.filter { fits.contains($0.id) }
    }

    /// Added to who she is. Empty when there's nothing to say.
    nonisolated static func prompt(_ notes: [MemoryNote]) -> String {
        guard !notes.isEmpty else { return "" }
        return " You remember these things about the user, the person you're talking to. When they ask about themselves or someone in this list, answer from it and don't look it up. Most questions have nothing to do with the list. Then don't mention anything from it, not even in a joke, and never guess more than it says:\n"
            + notes.map { "- " + aboutUser($0.text) }.joined(separator: "\n") + "\n"
    }

    /// "My name is Sam" as "The user's name is Sam". Left as "my", a small model took it for the pet's own name.
    nonisolated static func aboutUser(_ s: String) -> String {
        var t = straight(s)
        for (from, to) in [("i'?m|i am", "the user is"), ("i'?ve", "the user has"), ("we'?re", "the user's family is"), ("my|our", "the user's"), ("mine|ours", "the user's"), ("myself", "themselves"), ("i|me|we|us", "the user")] {
            // Not the US, and not an initial like "Michael I."
            t = t.replacingOccurrences(of: "(?<![\\w'])(?!US\\b)(?:\(from))(?![\\w'.])", with: to, options: [.regularExpression, .caseInsensitive])
        }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    // MARK: Words

    nonisolated private static func match(_ s: String, _ pattern: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
    nonisolated private static func has(_ s: String, _ pattern: String) -> Bool { match(s, pattern) != nil }
    nonisolated private static func straight(_ s: String) -> String { s.replacingOccurrences(of: "’", with: "'").split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    /// One line, a capital at the start, nothing hanging off the end.
    nonisolated static func tidy(_ s: String) -> String {
        var t = straight(s).trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-\"“”"))
        while let l = t.last, ".!,;".contains(l) { t.removeLast() }
        if t.hasPrefix("i "), t.count > 2 { t = "I" + t.dropFirst() } else if t.hasPrefix("i'") { t = "I" + t.dropFirst() }
        // A name like iPhone keeps its small letter.
        if let f = t.first, f.isLowercase, t.dropFirst().first?.isUppercase != true { t = f.uppercased() + t.dropFirst() }
        return String(t.prefix(longest)).trimmingCharacters(in: .whitespaces)
    }

    nonisolated static func plain(_ s: String) -> String {
        straight(s).lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
    }

    private static let common = Set("""
        about also always and anything are because been before birthday both call called could does doing dont every everything favorite favourite for
        from get goes going good got has have her his home how into its just kind know like likes live lives love loves lot made make many mine more most
        much name named names need needs never not now off often one only our out person please prefer really remember said says she some something
        sometimes than that the their them then there they thing things this time too use uses using usually very want wants was we well were what when where
        which who will with work works would year years you your hate hates my mom mum mother dad father sister brother wife husband partner son daughter friend
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// The words that say something: not "my", "is" or "favorite".
    static func telling(_ s: String) -> [String] { words(s).filter { !common.contains($0) } }
    /// Every word, for what they've already said themselves.
    static func spoken(_ s: String) -> [String] { straight(s).lowercased().replacingOccurrences(of: "'s\\b", with: "", options: .regularExpression).replacingOccurrences(of: "'", with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    private static func words(_ s: String) -> [String] {
        straight(s).replacingOccurrences(of: "'s\\b", with: "", options: [.regularExpression, .caseInsensitive])
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }.enumerated().compactMap { i, w in
            let low = w.lowercased().replacingOccurrences(of: "'", with: "")
            // Short names count, like Amy.
            return low.count >= 4 || w.allSatisfy(\.isNumber) && w.count >= 2 || i > 0 && w.first!.isUppercase && low.count >= 2 && !low.hasPrefix("i") ? low : nil
        }
    }

    /// What a note is about, for things there's one of. "My sister is Amy" and "my sister is a nurse" both stay.
    nonisolated static func subject(_ s: String) -> String? {
        let t = straight(s).lowercased()
        if let m = match(t, "^my ((?:favou?rite|full|first|last|middle|nick) ?[a-z ]{0,30}|name|birthday|age|address|zip code|hometown|(?:[a-z-]+ ){0,2}[a-z-]+'s (?:name|birthday|age|address)) (?:is|was|are)\\b") {
            return m[1].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "favourite", with: "favorite")
        }
        if has(t, "^(?:please )?call me ") { return "call me" }
        if has(t, "^(?:i|we) live in |^i(?:'ve| have)? (?:just )?moved to |^i'?m (?:based|living) in ") { return "live in" }
        return nil
    }

    /// Passwords and card numbers are never kept, even when asked.
    nonisolated static func isSecret(_ s: String) -> Bool {
        has(s, "\\b(?:pass ?words?|pass ?codes?|pass ?phrases?|pin(?: (?:number|code))?|cvv|cvc|social security|ssn|(?:credit|debit) card|(?:api|secret|private|recovery|seed) (?:key|phrase|code)s?|routing number|account number)\\b")
            || has(s, "\\b\\d{3}-\\d{2}-\\d{4}\\b") || has(s, "\\b(?:\\d[ -]?){12,18}\\d\\b")
    }

    // MARK: Asking her straight out

    enum Request: Equatable {
        /// `more`: there was something else to answer too.
        case remember(String, more: Bool)
        case unclear            // "remember my birthday", without saying when it is
        case forget(String), forgetAll, list
    }

    nonisolated static func request(_ said: String) -> Request? {
        var s = straight(said)
        s = s.replacingOccurrences(of: "^(?:(?:hey|hi|ok|okay|so|oh|and|also|please|pls|kitty),? )+", with: "", options: [.regularExpression, .caseInsensitive])
        let end = "[ .!?]*$"
        if has(s, "^(?:(?:can|could|would) you )?(?:please )?(?:tell me |show me |list )?(?:what|everything|all|the things)(?: (?:do|did|have|that))?(?: (?:do|did))? ?you(?:'ve)?(?: have)? (?:remember(?:ed)?|know|saved?)(?: (?:about|on) me)?(?: so far)?" + end),
           has(s, "remember|saved?|about me|on me") { return .list }
        if let m = match(s, "^(?:(?:can|could|would|will) you )?(?:please )?(?:forget|stop remembering|don'?t remember)(?: about)? (.+?)" + end) {
            if has(m[1], "^(?:everything|all (?:of )?(?:it|that|this|my stuff)|all)(?: (?:about me|you (?:know|remember|saved)(?: about me)?|i(?:'ve)? (?:ever )?told you))?$") { return .forgetAll }
            let what = m[1].replacingOccurrences(of: "^(?:that|what i (?:said|told you) about|the (?:thing|part|bit) about) ", with: "", options: [.regularExpression, .caseInsensitive])
            // "Forget it" and "forget that, what's 2 plus 2?" are only ways of talking.
            guard what.count <= 80, !has(s, "\\?"), has(what, "^(?:my|our|i|i'm|i've|the|where i|what i|how i|who|we)\\b"), !has(what, "^the (?:last|first|previous|question|whole)") else { return nil }
            return .forget(what)
        }
        guard let m = match(s, "^(?:(?:can|could|would|will) you )?(?:please )?(?:always )?(remember|don'?t (?:ever )?forget|keep in mind|make a note|take a note|note)(?: (that|this|down|for (?:me|later|next time)))*[:,]? (.+)$") else { return nil }
        let rest = m[3].hasSuffix("?") && !m[3].dropLast().contains(where: { ".!?,;".contains($0) }) && has(s, "^(?:can|could|would|will) ") ? String(m[3].dropLast()) : m[3]
        // "Remember when we…", "remember to buy milk" and "note the time" aren't about them.
        guard !has(rest, "^(?:when|how|what|who|why|where|the time|to (?!call me))\\b") else { return nil }
        let fact = cut(rest.replacingOccurrences(of: "^to (?=call me)", with: "", options: [.regularExpression, .caseInsensitive]))
        let isSaying = has(fact.text, "\\b(?:am|is|are|was|were|has|have|had|like|likes|love|loves|hate|hates|prefer|prefers|live|lives|work|works|want|wants|need|needs|call|goes|go|use|uses|can|can't|don't|doesn't|won't|speak|speaks|eat|eats|drink|drinks|play|plays|drive|drives|grew|born|moved|study|own|take|takes|start|starts|get|gets|wake|sleep|run|teach|got|married|always|never)\\b|\\w'(?:m|re|s [a-z]+ (?:is|are)|ve|s (?:a|an|the|on|in|at) )|\\d|: ")
        if isSaying { return .remember(tidy(fact.text), more: fact.more) }
        return has(rest, "^(?:my|our|i)\\b") && !has(s, "\\?") ? .unclear : nil
    }

    /// The part before "and suggest a dinner" or ", what should I cook?".
    nonisolated private static func cut(_ s: String) -> (text: String, more: Bool) {
        let asks = "(?:what|what's|which|who|where|when|why|how|can|could|would|should|do|does|is|are|any|got any|give|suggest|tell|show|help|find|write|explain|make|recommend|plan|pick|name|open|search|look|so what|so how|so can)\\b"
        guard let m = match(s, "^(.+?)(?:[.!;]+ +(?=\\S)|,? (?:and|so|but|then) (?:please )?(?=\(asks))|, *(?:please )?(?=\(asks)))(.*)$"), !m[2].isEmpty, m[1].split(separator: " ").count > 1 else { return (s, false) }
        return (m[1], true)
    }

    // MARK: Said in passing

    /// The parts of a message that say something about the person, as they said them. Nothing that's a question, a request or too long to be a fact.
    nonisolated static func told(_ said: String) -> [String] {
        guard said.count <= 1500 else { return [] } // something pasted in, not them talking
        var out: [String] = []
        for line in said.replacingOccurrences(of: "’", with: "'").components(separatedBy: .newlines) {
            for s in line.replacingOccurrences(of: "([.!?;])\\s+", with: "$1\n", options: .regularExpression).components(separatedBy: "\n") {
                var s = straight(s)
                s = s.replacingOccurrences(of: "^(?:(?:hey|hi|hello|ok|okay|so|oh|and|also|well|actually|btw|by the way|fyi|just so you know|no|yes|yeah|thanks),? )+", with: "", options: [.regularExpression, .caseInsensitive])
                s = s.replacingOccurrences(of: ",? (?:btw|by the way|fyi)[.!]*$", with: "", options: [.regularExpression, .caseInsensitive])
                let part = cut(s)
                if !part.more, s.hasSuffix("?") { continue }
                let t = tidy(part.text), n = t.split(separator: " ").count
                guard n >= 2, t.count <= 120, !isSecret(t),
                      has(t, "^(?:i|i'm|im|i've|ive|my|mine|we|we're|we've|our|call me|people call me|everyone calls me)\\b"),
                      // Wanting something now, or telling her about this moment.
                      !has(t, "^(?:i|we)(?:'m| am|'re| are)? ?(?:want|wanna|need|would|'d|could|should|can|will|'ll|think|guess|mean|see|hope|wonder|wondering|trying|try|looking|asked|said|told|just (?:want|need|wanted)|was (?:wondering|thinking|trying)|have (?:a|one|another) question|feel|tired|bored|hungry|sad|sorry|sure|not sure|ready|back|here|done|fine|good|okay|ok)\\b(?! (?:allergic|a |an ))"),
                      !has(t, "^(?:i|we)(?:'d|'ll) "),
                      !has(t, "\\b(?:right now|today|tonight|tomorrow|yesterday|this (?:morning|afternoon|evening|week)|at the moment|last night)\\b") else { continue }
                out.append(t)
            }
        }
        return Array(out.prefix(3))
    }

    @Generable enum Worth { case lasting, passing }
    @Generable struct Verdict { @Guide(description: "Whether it stays true") var kind: Worth }

    private nonisolated static let judging = """
        You sort things people say about themselves. Pick which kind each one is.
        lasting: still true months from now, like a name, family, a pet, where they live, their job, what they like, an allergy, a habit, or how they want to be talked to.
        passing: only true for now, like a mood, an errand, a problem they're fixing, something broken, or what they just did.
        Examples:
        "I'm a nurse" is lasting
        "My printer is jammed" is passing
        "We have two cats" is lasting
        "I lost my keys" is passing
        "I like short answers" is lasting
        "My flight is delayed" is passing
        """

    nonisolated static func isLasting(_ s: String) async -> Bool {
        guard SystemLanguageModel.default.isAvailable else { return false }
        let session = LanguageModelSession(instructions: judging)
        let v = try? await session.respond(to: "\"\(s)\"", generating: Verdict.self, options: GenerationOptions(samplingMode: .greedy)).content.kind
        return v == .lasting
    }

    /// Keeps what's worth keeping from something they said. Gives back what's new, for her bubble to show.
    func learn(from said: String) async -> [(new: MemoryNote, instead: MemoryNote?)] {
        var out: [(new: MemoryNote, instead: MemoryNote?)] = []
        for t in Self.told(said) where !all.contains(where: { Self.plain($0.text) == Self.plain(t) }) {
            guard await Self.isLasting(t), !Task.isCancelled else { continue }
            if case .new(let n, let old) = add(t) { out.append((n, old)) }
        }
        return out
    }

    // MARK: What she says

    struct Reply {
        var says: String
        /// Kept or forgotten just now, for Undo.
        var added: MemoryNote?, gone: MemoryNote?
        /// Offers the list in Settings.
        var showsList = false
    }

    /// Her answer when they ask her to remember or forget something, or what she knows. Nil when it's any other message.
    func answer(_ said: String, isOn: Bool) -> Reply? {
        guard let r = Self.request(said) else { return nil }
        guard isOn else {
            if case .remember(_, true) = r { return nil }
            return Reply(says: "My memory is turned off. You can turn it on in Settings > Memory.", showsList: true)
        }
        switch r {
        case .remember(let what, let more):
            if Self.isSecret(what) { return Reply(says: "I don't keep passwords, PINs or card numbers. The Passwords app is a safe place for those.") }
            switch add(what) {
            case .new(let n, let old): return Reply(says: more ? "" : "Got it. I'll remember this:\n“\(n.text)”", added: n, gone: old)
            case .known: return more ? nil : Reply(says: "I already remember that one.", showsList: true)
            case .full: return Reply(says: "My memory is full. Delete something I don't need anymore, then tell me again.", showsList: true)
            case .empty: return nil
            }
        case .unclear:
            return Reply(says: "Tell me the whole thing and I'll keep it, like “remember my birthday is May 3.”")
        case .forgetAll:
            return all.isEmpty ? Reply(says: "There's nothing to forget. I haven't saved anything about you.")
                : Reply(says: "You can clear everything from my list, or just pick what to delete.", showsList: true)
        case .forget(let what):
            let found = find(what)
            if found.isEmpty { return Reply(says: "I don't have anything like that saved.", showsList: !all.isEmpty) }
            if found.count > 1 { return Reply(says: "I remember a few things like that. Which one should go?\n" + found.prefix(5).map { "- \($0.text)" }.joined(separator: "\n"), showsList: true) }
            delete(found[0].id)
            return Reply(says: "Okay, I forgot this:\n“\(found[0].text)”", gone: found[0])
        case .list:
            guard !all.isEmpty else { return Reply(says: "Nothing yet. Tell me things like “remember that I'm vegetarian” and I'll keep them for next time.") }
            let some = all.suffix(6).reversed().map { "- \($0.text)" }.joined(separator: "\n")
            return Reply(says: "Here's what you've told me\(all.count > 6 ? " lately" : ""):\n" + some + (all.count > 6 ? "\nThere are \(all.count - 6) more in my list." : ""), showsList: true)
        }
    }

    /// The notes that best fit "my sister" or "where I live".
    private func find(_ what: String) -> [MemoryNote] {
        func bits(_ s: String) -> Set<String> {
            Set(Self.plain(s.replacingOccurrences(of: "'s\\b", with: "", options: .regularExpression)).split(separator: " ").map(String.init))
                .subtracting(["my", "i", "im", "ive", "is", "are", "am", "the", "a", "an", "that", "where", "what", "how", "who", "our", "we", "about", "do", "and", "of", "to", "in", "s"])
        }
        let w = bits(what)
        guard !w.isEmpty else { return [] }
        let scored = all.map { ($0, bits($0.text).intersection(w).count) }
        let best = scored.map(\.1).max() ?? 0
        // Most of what they said has to be in it.
        guard best > 0, best * 2 >= w.count else { return [] }
        return scored.filter { $0.1 == best }.map(\.0)
    }
}
