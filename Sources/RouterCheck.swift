import Foundation
import FoundationModels

/// `CodeCat --check-router`              the word rules against `cases`, no model
/// `CodeCat --check-router --ask`        the same, with Apple's model deciding the unclear ones, and how long it takes
/// `CodeCat --check-router --file F`     other cases, one "roads<tab>request" per line. Add --ask for the model
/// Only decides. Nothing is clicked or run. Without --file it also checks what happens when something is switched off.
extension Router {
    /// `right`: s screen, f files, t talk. More letters: any of them is fine. "t>s": first one, then the other. "fs|f>s": either way is fine.
    struct Case { let right: String, ask: String; var last: Last? = nil }

    private static let found = Last(asked: "what's in my downloads folder", answer: "There's song.mp3, movie.mov and installer.dmg.", road: .files)
    private static let opened = Last(asked: "open Safari", answer: "Safari is open!", road: .screen)
    private static let told = Last(asked: "who wrote Dracula", answer: "Bram Stoker wrote Dracula in 1897.", road: .talk)

    static let cases: [Case] = [
        // Doing things
        ("s", "open safari"), ("s", "Could you please open my email for me?"), ("s", "can u close this window"), ("s", "click the blue button"), ("s", "press the send button please"),
        ("s", "play some music"), ("s", "play taylor swift"), ("s", "turn it down a bit"), ("s", "turn the volume up"), ("s", "its too loud"), ("s", "make the screen dark mode"), ("s", "switch to dark mode"),
        ("s", "put Safari on the left and Notes on the right"), ("s", "go to youtube"), ("s", "take me to facebook"), ("s", "open youtube and search for cat videos"), ("s", "type hello in the search box"),
        ("s", "undo that"), ("s", "scroll down"), ("s", "quit everything"), ("s", "make this bigger"), ("s", "print this"), ("s", "save this document"), ("s", "copy this paragraph"),
        ("s", "where's the share button?"), ("s", "where do I click to log in"), ("s", "show me where the format menu is"), ("s", "what does this say"), ("s", "read this page to me"), ("s", "summarize this article"),
        ("s", "what's on my screen right now"), ("s", "what does this error message mean"), ("s", "tell me when my download is done"), ("s", "let me know once the build finishes"), ("s", "next song"), ("s", "pause"),
        ("s", "I want to watch netflix"), ("s", "open my downloads folder"), ("s", "I need to get into my wifi settings"), ("s", "bring up the calculator"), ("s", "hey Astra, can you start Spotify"), ("s", "full screen please"),
        ("s", "write hello mom in the notes app"), ("s", "hide all my other windows"), ("s", "make a new document in Pages"), ("s", "send this email"), ("s", "mark this as spam"), ("s", "add a new tab"), ("s", "turn on bluetooth"),
        ("s", "Open Dictionary, then type purr in the search box"), ("s", "Read my screen and tell me what it says purr means"), ("s", "Open TextEdit, then choose File > New"), ("s", "Type “hi” into the document, then press command+a, then press command+b"),
        ("s", "Put Dictionary on the left half and TextEdit on the right half"), ("s", "can you get rid of this popup"), ("s", "the music, turn it off"), ("s", "I can't hear the video"), ("s", "what apps do I have open"), ("s", "keep an eye on my download"),
        ("s", "shut down chrome its frozen"), ("s", "start my morning shortcut"), ("s", "pull up pictures of cats on google"), ("s", "could you fill in this form"), ("s", "help me find the settings for the mouse"),
        // Files
        ("f", "what's in my downloads folder"), ("f", "how many files are on my desktop"), ("f", "find my resume"), ("f", "where did I save my taxes"), ("f", "where are my vacation photos"), ("f", "I can't find my essay"),
        ("f", "whats the biggest file on my computer"), ("f", "what did I download most recently"), ("f", "do I have any zip files"), ("f", "show me the newest files in documents"), ("f", "does notes.txt mention milk"),
        ("f", "read me the first few lines of todo.txt"), ("f", "list everything on my desktop"), ("f", "how big is my pictures folder"), ("f", "which folder is taking up the most space"), ("f", "is there a pdf of my lease anywhere"),
        ("f", "I saved a recipe somewhere on this computer and can't find it"), ("f", "did I already download the zoom installer"), ("f", "look for files with invoice in the name"), ("f", "find pictures I saved last week"),
        ("f", "count the pdfs in my documents"), ("f", "whats in the folder called Work"), ("f", "delete everything in my downloads folder"), ("f", "rename notes.txt to old.txt"), ("f", "use the terminal to rename notes.txt on my desktop"), ("fs", "make a folder called Recipes on my desktop"),
        ("f", "what files did I change today"), ("f", "are there any huge files I can get rid of"), ("f", "where did that screenshot go"), ("f", "lost my homework, it was called biology something"), ("f", "can you check if my report is in documents"),
        ("ft", "what is taking up all my storage"), ("fs", "organize my desktop"), ("f", "find the word doc about the wedding"), ("f", "what are the files on my desktop called"), ("f", "when did I last edit budget.xlsx"),
        // Talking and looking up
        ("t", "hi"), ("t", "how are you today?"), ("t", "what's the weather like"), ("t", "who is the president of France"), ("t", "tell me a joke"), ("t", "what does ephemeral mean"), ("t", "how do I take a screenshot"),
        ("t", "how do I open a zip file"), ("t", "how do you close an app that's frozen"), ("t", "write me a poem about cats"), ("t", "help me write an email to my landlord"), ("t", "what's the news today"), ("t", "how much battery do I have left"),
        ("t", "how much space is left on my mac"), ("t", "why is my computer so slow"), ("t", "thank you!"), ("t", "I'm feeling sad today"), ("t", "what should I make for dinner"), ("t", "search for banana bread recipes"), ("t", "look up the tallest building"),
        ("t", "google how old tom hanks is"), ("t", "how do I change my wallpaper"), ("t", "where is Portugal"), ("t", "what time is it in Tokyo"), ("t", "is it safe to delete my downloads folder"), ("t", "what is a pdf"), ("t", "what's a good name for a folder of recipes"),
        ("t", "translate good morning into spanish"), ("t", "you're a hamster"), ("t", "do you like tuna"), ("t", "what can you do"), ("t", "make me laugh"), ("t", "make a list of packing ideas"), ("t", "set of nails cost how much"), ("t", "whats 15 percent of 80"),
        ("t", "good night"), ("t", "I love you"), ("t", "play a game with me"), ("t", "what is safari"), ("t", "when was youtube started"), ("t", "what's the difference between mail and gmail"), ("t", "my grandson is visiting this weekend"), ("t", "add 5 and 7"),
        ("t", "is zoom free"), ("t", "give me ideas for a birthday party"), ("t", "whats a good movie to watch"), ("t", "what should I open my speech with"), ("t", "how many people live in Canada"), ("t", "what's my ip address"), ("t", "who won the game last night"),
        // Two things
        ("f>s", "find my newest download and then open Safari"), ("t>s", "look up the weather in Paris and then play some music"), ("t>s", "what's the capital of Peru and open maps"), ("s>t", "open Notes and tell me a joke"), ("s>f", "close this window and then list the files on my desktop"),
        ("s", "open notes and type hello"), ("s", "click File and then Save"), ("t", "what are the pros and cons of solar panels"), ("t", "tell me about cats and dogs"),
    ].map { Case(right: $0.0, ask: $0.1) } + [
        // Following on
        Case(right: "f", ask: "which one is biggest", last: found), Case(right: "s", ask: "open the first one", last: found), Case(right: "f", ask: "what about my desktop", last: found), Case(right: "f", ask: "how big is it", last: found), Case(right: "f", ask: "and documents?", last: found),
        Case(right: "s", ask: "now close it", last: opened), Case(right: "s", ask: "make it full screen", last: opened), Case(right: "s", ask: "ok do it again", last: opened), Case(right: "s", ask: "yes", last: opened), Case(right: "s", ask: "now go to google", last: opened), Case(right: "t", ask: "thanks", last: opened), Case(right: "s", ask: "the other one", last: opened),
        Case(right: "t", ask: "when was he born", last: told), Case(right: "t", ask: "tell me more", last: told), Case(right: "t", ask: "what else did he write", last: told), Case(right: "s", ask: "open wikipedia for it", last: told), Case(right: "t", ask: "what's the weather", last: opened), Case(right: "t", ask: "how do I close it", last: opened),
        Case(right: "t", ask: "who made it", last: found), Case(right: "s", ask: "play it", last: found), Case(right: "t", ask: "yes please", last: told),
    ]

    static func fits(_ steps: [Step], _ right: String) -> Bool {
        let got = steps.map { String($0.road.rawValue.prefix(1)) }
        return right.split(separator: "|").contains { way in
            let want = way.split(separator: ">")
            return got.count == want.count && zip(got, want).allSatisfy { $1.contains($0) }
        }
    }

    static func selfCheck(_ args: [String]) async -> Bool {
        setvbuf(stdout, nil, _IOLBF, 0)
        var all = cases
        if let i = args.firstIndex(of: "--file"), args.indices.contains(i + 1) {
            guard let text = try? String(contentsOfFile: args[i + 1], encoding: .utf8) else { print("FAIL couldn't read \(args[i + 1])"); return false }
            all = text.split(separator: "\n").compactMap { let p = $0.split(separator: "\t", maxSplits: 1).map(String.init); return p.count == 2 ? Case(right: p[0], ask: p[1]) : nil }
        }
        let ask = args.contains("--ask")
        patience = .seconds(60)
        var byRules = (good: 0, all: 0), byModel = (good: 0, all: 0), times: [Double] = [], asked = 0, wrong: [String: Int] = [:]
        let start = Date()
        for _ in 0..<3 { for c in all { _ = plan(c.ask, name: "Astra", last: c.last) } }
        let each = Date().timeIntervalSince(start) / Double(3 * all.count) * 1000
        for c in all {
            switch plan(c.ask, name: "Astra", last: c.last) {
            case .go(let steps):
                byRules.all += 1
                if fits(steps, c.right) { byRules.good += 1 } else {
                    let got = steps.map { $0.road.rawValue }.joined(separator: " then ")
                    wrong["\(c.right) sent to \(got)", default: 0] += 1; print("MISS rules  \(c.right)  got \(got): \(c.ask)")
                }
            case .unclear(let maybe):
                guard ask else { byModel.all += 1; print("unclear     \(c.right)  \(maybe.map(\.rawValue).sorted()): \(c.ask)"); continue }
                let t = Date(), d = await decide(c.ask, name: "Astra", last: c.last)
                times.append(Date().timeIntervalSince(t)); byModel.all += 1
                switch d {
                case .go(let steps) where fits(steps, c.right): byModel.good += 1
                case .ask(_, let between) where between.contains { fits([Step(road: $0, text: "")], c.right) }: asked += 1; print("asks        \(c.right)  \(between.map(\.rawValue)): \(c.ask)")
                default:
                    let got = switch d { case .go(let s): s[0].road.rawValue; case .ask: "a useless question" }
                    wrong["\(c.right) sent to \(got)", default: 0] += 1; print("MISS model  \(c.right)  got \(got) \(maybe.map(\.rawValue).sorted()): \(c.ask)")
                }
            }
        }
        print("\nRules: \(byRules.good) right of \(byRules.all) they settled, \(String(format: "%.2f", each)) ms each. Unclear: \(byModel.all) of \(all.count).")
        if ask {
            times.sort()
            print("Model: \(byModel.good) right of \(byModel.all), asked \(asked). All together \(byRules.good + byModel.good) of \(all.count).")
            if !times.isEmpty { print(String(format: "Model took %.2f s in the middle, %.2f s at most.", times[times.count / 2], times.last!)) }
        }
        for (k, n) in wrong.sorted(by: { $0.value > $1.value }) { print("  \(n)  \(k)") }
        guard !args.contains("--file") else { return true }
        // The word rules always give the same answer, so a miss here is a mistake. Apple's model doesn't.
        var fails = byRules.all - byRules.good
        func expect(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
        expect(fails == 0, "the word rules get every one they settle right")
        expect(await decide("open Safari", open: [.talk]) == .go([Step(road: .talk, text: "open Safari")]), "with everything switched off she only answers")
        expect(await decide("what's in my downloads folder", open: [.talk, .screen]) == .go([Step(road: .screen, text: "what's in my downloads folder")]), "without the terminal a folder is shown instead")
        expect(await decide("close this window and then list the files on my desktop", open: [.talk, .screen]) == .go([Step(road: .screen, text: "close this window and then list the files on my desktop")]), "two parts that end up going the same way stay one request")
        expect(question([.files, .talk]) == "Should I look through your files, or just answer?", "the question is short and plain")
        let replies: [(String, [Road], Road?)] = [("my files", [.files, .talk], .files), ("just answer", [.files, .talk], .talk), ("do it on my mac please", [.screen, .files], .screen), ("yes", [.screen, .talk], .screen), ("the second one", [.screen, .talk], .talk), ("what's the weather", [.files, .talk], nil)]
        let off = replies.filter { picked($0.0, from: $0.1) != $0.2 }.map(\.0)
        expect(off.isEmpty, "her question understands the reply \(off)")
        print(fails == 0 ? "\nAll fine." : "\nFAILED \(fails)")
        return fails == 0
    }
}
