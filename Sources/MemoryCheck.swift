import Foundation
import FoundationModels

/// "Code Cat.app/Contents/MacOS/CodeCat" --check-memory          the rules, the file and what's held back from searches. Asks no model.
///                                       --check-memory --ask [keep|answers]    what Apple's model thinks is worth keeping, and how it answers with memories. Nothing is saved.
extension Memories {
    static func selfCheck(_ args: [String]) async -> Bool {
        setvbuf(stdout, nil, _IOLBF, 0)
        if args.first == "--ask" { await askAll(args.dropFirst().first ?? "keep"); return true }
        var fails = 0
        func expect(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }

        let asks: [(String, Request?)] = [
            ("Remember that my sister is Amy", .remember("My sister is Amy", more: false)),
            ("remember i'm allergic to peanuts!", .remember("I'm allergic to peanuts", more: false)),
            ("Hey, can you remember that I like short answers?", .remember("I like short answers", more: false)),
            ("please remember my birthday is May 3.", .remember("My birthday is May 3", more: false)),
            ("don't forget I'm vegan", .remember("I'm vegan", more: false)),
            ("Keep in mind that I work nights", .remember("I work nights", more: false)),
            ("remember to call me Bob", .remember("Call me Bob", more: false)),
            ("remember the wifi network is Barn", .remember("The wifi network is Barn", more: false)),
            ("remember: trash day is Tuesday", .remember("Trash day is Tuesday", more: false)),
            ("Remember that I'm vegetarian and suggest a dinner", .remember("I'm vegetarian", more: true)),
            ("remember I live in Denver. What should I do this weekend?", .remember("I live in Denver", more: true)),
            ("remember my birthday", .unclear),
            ("remember to buy milk", nil), ("remember when we talked about boats?", nil), ("remember the Alamo", nil), ("do you remember my name?", nil),
            ("what's a good way to remember names", nil), ("I can't remember my password", nil),
            ("what do you remember about me?", .list), ("What do you know about me", .list), ("show me everything you remember", .list), ("can you tell me what you remember about me?", .list),
            ("what do you know about cats", nil), ("what do you know", nil),
            ("forget my sister", .forget("my sister")), ("Forget that I'm vegan", .forget("I'm vegan")), ("please forget about my birthday.", .forget("my birthday")), ("forget where I live", .forget("where I live")),
            ("forget everything", .forgetAll), ("forget everything you know about me", .forgetAll), ("forget it", nil), ("forget that, what's 2 plus 2?", nil), ("forget the last question", nil), ("I always forget my keys", nil), ("make a note that the wifi is on the fridge", nil),
        ]
        for (s, want) in asks { let got = request(s); expect(got == want, "“\(s)” \(got == want ? "" : "-> \(got.map { "\($0)" } ?? "nil")")") }

        for (s, want) in [("My name is Sam", "The user's name is Sam"), ("I'm allergic to nuts", "The user is allergic to nuts"), ("Call me Jo", "Call the user Jo"), ("I don't eat pork", "The user don't eat pork"), ("My son was born in the US", "The user's son was born in the US")] {
            expect(aboutUser(s) == want, "for her model: “\(s)” is “\(aboutUser(s))”")
        }
        let passing: [(String, [String])] = [
            ("I'm vegetarian, what should I cook?", ["I'm vegetarian"]), ("My name is Sam. How are you?", ["My name is Sam"]), ("my dog is called Biscuit", ["My dog is called Biscuit"]),
            ("I have a 3 year old and can you suggest a game", ["I have a 3 year old"]), ("call me Jo btw", ["Call me Jo"]),
            ("what's my name?", []), ("What is the capital of France?", []), ("I need help with my essay", []), ("I want to open Safari", []), ("I'm tired", []), ("my wifi password is hunter2", []),
            ("I'm flying to Rome tomorrow", []), ("I'd like a story", []), ("open my email", []), ("you're a hamster", []), ("My card is 4111 1111 1111 1111", []), ("is my Mac slow?", []),
        ]
        for (s, want) in passing { let got = told(s); expect(got == want, "said in passing: “\(s)” \(got == want ? "" : "-> \(got)")") }
        expect(told(String(repeating: "I like long text. ", count: 200)).isEmpty, "a pasted page isn't someone talking about themselves")

        let file = FileManager.default.temporaryDirectory.appending(path: "codecat-memories-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let m = Memories(file: file)
        m.add("my favorite color is teal"); m.add("My sister is Amy"); m.add("my sister is a nurse")
        m.add("My favourite color is blue.")
        expect(m.all.map(\.text) == ["My sister is Amy", "My sister is a nurse", "My favourite color is blue"], "a new favorite takes the old one's place, and nothing else's \(m.all.map(\.text))")
        if case .known = m.add("my sister is amy!") { expect(true, "the same thing isn't kept twice") } else { expect(false, "the same thing isn't kept twice") }
        expect(Memories(file: file).all == m.all, "they're there after a restart")
        expect((try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int) == 0o600, "other accounts on the Mac can't read the file")
        m.edit(m.all[0].id, "My sister is Amelia"); m.edit(m.all[1].id, "   ")
        expect(Memories(file: file).all.map(\.text) == ["My sister is Amelia", "My sister is a nurse", "My favourite color is blue"], "changing one saves it, and clearing one doesn't")
        expect(m.answer("forget my sister", isOn: true)?.gone == nil && m.all.count == 3, "two that fit: she asks which")
        let gone = m.answer("forget my favorite color", isOn: true)?.gone
        expect(gone != nil && m.all.count == 2, "forgetting one by name")
        if let gone { m.restore(gone) }; expect(m.all.last?.text == "My favourite color is blue", "and undoing it")
        expect(m.answer("forget my boat", isOn: true)?.says.contains("don't have") == true && m.all.count == 3, "forgetting what isn't there says so")
        expect(m.answer("remember my password is hunter2", isOn: true)?.added == nil && m.answer("remember my card number is 4111 1111 1111 1111", isOn: true)?.added == nil, "passwords and card numbers aren't kept")
        expect(m.answer("remember my sister's phone is 555 123 4567", isOn: true)?.added != nil, "a phone number is")
        expect(m.answer("forget everything", isOn: true)?.showsList == true && m.all.count == 4, "forgetting everything is done in the list, not by a sentence")
        expect(m.answer("remember I like tea", isOn: false)?.added == nil && m.all.count == 4, "nothing is kept while it's off")
        for i in 0..<most + 5 { m.add("My plant number \(i) is a fern that lives by the big window") }
        expect(m.all.count == most, "the list has an end")
        let fits = m.notes(for: "how is Amelia?")
        expect(fits.contains { $0.text.contains("Amelia") } && fits.map(\.text.count).reduce(0, +) <= room, "her model gets what fits, with what the question is about (\(fits.count))")
        expect(m.notes(for: "tell me a joke").isEmpty && !m.notes(for: "a joke for Amelia").isEmpty, "jokes leave them out, unless that's who it's about")
        m.deleteAll(); expect(Memories(file: file).all.isEmpty, "deleting all leaves none")
        try? Data("not json".utf8).write(to: file)
        let broken = Memories(file: file), dir = file.deletingLastPathComponent()
        let kept = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(file.deletingPathExtension().lastPathComponent + ".unreadable") }
        expect(broken.all.isEmpty && kept.count == 1, "an unreadable file is set aside")
        kept.forEach { try? FileManager.default.removeItem(at: dir.appending(path: $0)) }

        let log = LookupLog()
        log.keepPrivate(Set(["I have diabetes", "I live in Denver", "My sister is Amy"].flatMap(telling)).subtracting(spoken("anything fun in denver?")))
        expect(log.refuses("diabetic desserts") != nil && log.refuses("gifts for Amy") != nil, "what she remembers stays out of searches")
        expect(log.refuses("things to do in Denver") == nil && log.refuses("easy desserts") == nil, "unless they said it, and other searches go through")
        let r = await WebSearchTool(log: log).search("diabetic desserts"); expect(r.hasPrefix("Nothing was looked up"), "the search tool itself refuses")
        log.reset(); expect(log.refuses("diabetic desserts") == nil, "the next question starts clean")
        print(fails == 0 ? "All fine." : "\(fails) FAILED")
        return fails == 0
    }

    private static func askAll(_ part: String) async {
        guard SystemLanguageModel.default.isAvailable else { return print("Apple's model isn't available here.") }
        // The second half was written before the first run and never tuned on.
        let sets: [(String, keep: [String], skip: [String])] = [
            ("first", ["My name is Max", "I'm vegetarian", "I have two kids", "My dog is called Biscuit", "I live in Denver", "I'm allergic to peanuts", "My favorite color is teal", "I work nights at a hospital", "I hate long answers", "Call me Jo"],
             ["My wifi is broken", "I spilled coffee on my keyboard", "I'm stuck on level 4", "My package is late", "I just finished lunch", "My head hurts", "I'm writing an email to my boss", "I can't find my charger", "My Mac is slow", "I got a weird error"]),
            ("second", ["My wife's name is Dana", "I'm 72 years old", "We have a boat", "I don't eat pork", "I'm learning Spanish", "My birthday is May 3", "I play the cello", "I'm colorblind", "I drive a Subaru", "I prefer Celsius", "My son is autistic", "I teach third grade"],
             ["My screen went black", "I'm waiting for a bus", "My meeting got cancelled", "I forgot to save my file", "My phone is charging", "I ate too much pizza", "My printer is out of ink", "I'm in a meeting", "I have a headache", "I missed my train", "My download is stuck", "I'm cleaning my desk"]),
        ]
        if part == "keep" { for s in sets {
            var right = 0, slow = 0.0
            for (list, want) in [(s.keep, true), (s.skip, false)] {
                for t in list {
                    let start = Date(), got = await isLasting(t); slow = max(slow, Date().timeIntervalSince(start))
                    if got == want { right += 1 } else { print("wrong: “\(t)” \(got ? "kept" : "not kept")") }
                    if told(t) != [tidy(t)] { print("rules drop: “\(t)”") }
                }
            }
            print("\(s.0) set: \(right) of \(s.keep.count + s.skip.count), slowest \(String(format: "%.1f", slow)) s\n")
        }; return }
        let notes = ["My name is Sam", "I'm vegetarian", "My sister is Amy", "I live in Denver", "My dog is called Biscuit", "I'm allergic to peanuts"]
        let pet = Memories(file: FileManager.default.temporaryDirectory.appending(path: "codecat-memories-\(UUID().uuidString).json"))
        notes.forEach { pet.add($0) }
        let asks: [(String, has: String?, not: String?)] = [("What's my name?", "sam", nil), ("What's your name?", "astra", "my name is sam"), ("Suggest one dinner for me, in one sentence.", nil, "chicken"), ("Who is Amy?", "sister", "my sister"),
                                                            ("What's the capital of France?", "paris", "biscuit"), ("Can you write a two line birthday note to my sister?", "amy", nil), ("Tell me a short joke.", nil, "denver"), ("What city do I live in?", "denver", nil), ("Do I have any pets?", "biscuit", nil), ("What is 12 times 7?", "84", "sam")]
        var good = 0
        for a in asks + asks { // twice: her answers vary
            let chat = Chat(brain: .apple, store: Pet.checkStore, asPet: true)
            chat.kind = PetShelf.Kind(species: "kitten", about: nil); chat.memories = pet.notes(for: a.0)
            let said: String = await withCheckedContinuation { k in
                chat.ask(a.0, as: "Astra", onText: { _ in }) { e in k.resume(returning: e.map { "PROBLEM \($0.localizedDescription)" } ?? chat.lastAnswer) }
            }
            let low = said.lowercased(), ok = !said.hasPrefix("PROBLEM") && (a.has.map(low.contains) ?? true) && !(a.not.map(low.contains) ?? false)
            if ok { good += 1 }
            print(ok ? "good " : "WRONG", a.0, "->", said.replacingOccurrences(of: "\n", with: " / "))
        }
        print("answers: \(good) of \(asks.count * 2)")
    }
}
