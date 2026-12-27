import Foundation

/// What a pet knows about the app in front: its name and, in plain words, what it's for. Never what's in it.
struct AppInFront: Equatable {
    enum Kind: String, CaseIterable {
        case web, mail, chat, ai, music, notes, writing, code, terminal, design, photo, video, models, files, calendar, numbers, game, reading, call, settings, watching, slides, store, sound

        /// Said to the model after the app's name.
        var use: String {
            switch self {
            case .web: "a web browser, for looking at websites"
            case .mail: "for reading and writing email"
            case .chat: "for texting friends"
            case .ai: "an AI the person asks questions, and it writes back"
            case .music: "for playing songs"
            case .notes: "for writing notes"
            case .writing: "for writing long documents"
            case .code: "for writing code to make apps"
            case .terminal: "for typing commands to the computer"
            case .design: "for drawing and design"
            case .photo: "for looking at photos and fixing them"
            case .video: "for editing videos"
            case .models: "for making 3D models"
            case .files: "for finding files in folders"
            case .calendar: "for planning each day"
            case .numbers: "for spreadsheets"
            case .game: "for playing video games"
            case .reading: "for reading"
            case .call: "for video calls"
            case .settings: "for changing how the computer works"
            case .watching: "for watching movies and shows"
            case .slides: "for making presentations"
            case .store: "for getting new apps"
            case .sound: "for recording and mixing sound"
            }
        }
    }

    let id: String, name: String
    var kind: Kind?

    init(id: String, name: String, category: String? = nil) {
        self.id = id
        self.name = name
        let low = id.lowercased()
        kind = Self.known.first { low.hasPrefix($0.0) }?.1 ?? category.flatMap { c in
            let c = c.replacingOccurrences(of: "public.app-category.", with: "")
            return c.hasSuffix("games") ? .game : Self.categories[c]
        }
    }

    /// Starts of bundle identifiers. The first match counts, so longer ones go first.
    private static let known: [(String, Kind)] = [
        ("com.apple.safari", .web), ("com.google.chrome", .web), ("org.mozilla.", .web), ("com.microsoft.edgemac", .web), ("company.thebrowser.", .web), ("com.brave.", .web), ("com.operasoftware.", .web), ("com.vivaldi.", .web), ("com.kagi.", .web), ("com.duckduckgo.", .web), ("org.torproject.", .web), ("app.zen-browser.", .web),
        ("com.apple.mail", .mail), ("com.microsoft.outlook", .mail), ("com.readdle.smartemail", .mail), ("com.superhuman.", .mail), ("com.mimestream.", .mail),
        ("com.apple.mobilesms", .chat), ("com.hnc.discord", .chat), ("com.tinyspeck.slack", .chat), ("net.whatsapp.", .chat), ("ru.keepcoder.telegram", .chat), ("org.whispersystems.signal", .chat), ("com.facebook.archon", .chat), ("com.microsoft.teams", .chat),
        ("com.anthropic.", .ai), ("com.openai.", .ai), ("com.electron.ollama", .ai), ("ai.perplexity.", .ai), ("com.google.gemini", .ai), ("ai.elementlabs.lmstudio", .ai), ("com.apple.campo", .ai),
        ("com.apple.music", .music), ("com.spotify.", .music), ("com.tidal.", .music),
        ("com.apple.logic", .sound), ("com.apple.garageband", .sound), ("com.ableton.", .sound), ("com.apple.voicememos", .sound),
        ("com.apple.notes", .notes), ("com.apple.stickies", .notes), ("com.apple.journal", .notes), ("md.obsidian", .notes), ("notion.id", .notes), ("net.shinyfrog.bear", .notes), ("com.apple.reminders", .notes),
        ("com.apple.pages", .writing), ("com.apple.textedit", .writing), ("com.microsoft.word", .writing), ("com.literatureandlatte.", .writing), ("com.apple.iwork.pages", .writing),
        ("com.apple.dt.xcode", .code), ("com.microsoft.vscode", .code), ("com.todesktop.230313mzl4w4u92", .code), ("dev.zed.", .code), ("com.jetbrains.", .code), ("com.sublimetext.", .code), ("com.github.", .code), ("ai.opencode.", .code), ("com.apple.playgrounds", .code), ("com.exafunction.windsurf", .code), ("org.godotengine.", .code),
        ("com.apple.terminal", .terminal), ("com.googlecode.iterm2", .terminal), ("com.mitchellh.ghostty", .terminal), ("dev.warp.", .terminal), ("net.kovidgoyal.kitty", .terminal),
        ("com.figma.", .design), ("com.bohemiancoding.sketch", .design), ("com.adobe.illustrator", .design), ("com.apple.freeform", .design), ("ca.derivative.touchdesigner", .design), ("com.adobe.indesign", .design), ("com.adobe.aftereffects", .video),
        ("com.apple.photos", .photo), ("com.adobe.photoshop", .photo), ("com.adobe.lightroom", .photo), ("org.gimp.", .photo), ("com.pixelmatorteam.", .photo),
        ("com.apple.finalcut", .video), ("com.apple.imovie", .video), ("com.adobe.premiere", .video), ("com.blackmagic-design.", .video), ("com.obsproject.", .video),
        ("org.blenderfoundation.", .models), ("com.autodesk.", .models), ("net.maxon.", .models), ("com.sidefx.", .models),
        ("com.apple.finder", .files), ("com.apple.ical", .calendar), ("com.flexibits.fantastical", .calendar),
        ("com.apple.numbers", .numbers), ("com.apple.iwork.numbers", .numbers), ("com.microsoft.excel", .numbers),
        ("com.apple.keynote", .slides), ("com.apple.iwork.keynote", .slides), ("com.microsoft.powerpoint", .slides),
        ("com.valvesoftware.", .game), ("com.epicgames.", .game), ("com.apple.chess", .game),
        ("com.apple.ibooks", .reading), ("com.amazon.lassen", .reading), ("com.apple.preview", .reading), ("com.apple.news", .reading),
        ("us.zoom.", .call), ("com.apple.facetime", .call), ("com.apple.systempreferences", .settings), ("com.apple.appstore", .store),
        ("com.apple.tv", .watching), ("com.apple.quicktimeplayer", .watching), ("org.videolan.vlc", .watching), ("com.colliderli.iina", .watching), ("com.firecore.infuse", .watching),
    ]
    /// For apps nobody listed. Broad categories, such as productivity, say too little to joke about. Money and health are left alone on purpose.
    private static let categories: [String: Kind] = ["music": .music, "graphics-design": .design, "photography": .photo, "video": .video, "social-networking": .chat, "developer-tools": .code, "books": .reading, "news": .reading]
}

/// Which app is in front, for how long, and how they got there. Kept in memory only, and never leaves here except as one plain fact.
struct Attention {
    enum Fact: Equatable { case opened, returned, backAndForth, early, late, long(hours: Int) }

    private(set) var app: AppInFront?
    private var since = 0.0
    private var arrivals: [(id: String, at: Double)] = []
    private var away = false, back = -1e9

    /// Call when an app comes to the front.
    mutating func front(_ a: AppInFront, at t: Double) {
        guard a.id != app?.id else { return }
        app = a
        since = t
        arrivals = arrivals.filter { t - $0.at < 600 }.suffix(40) + [(a.id, t)]
    }

    /// Call now and then with how long nobody has touched the Mac.
    mutating func idle(_ seconds: Double, at t: Double) {
        if seconds > 600 { away = true } else if away, seconds < 30 {
            away = false
            back = t
            since = t // time away isn't time in the app
            arrivals = []
        }
    }

    /// Everything true right now that's worth a thought.
    func facts(at t: Double, hour: Int) -> [Fact] {
        var f: [Fact] = []
        if t - back < 180 { f.append(.returned) }
        if let app {
            if arrivals.filter({ $0.id == app.id && t - $0.at < 600 }).count >= 4 { f.append(.backAndForth) }
            else if t - since < 60, arrivals.count > 1 { f.append(.opened) }
            if t - since >= 3000 { f.append(.long(hours: max(1, Int(((t - since) / 3600).rounded())))) }
        }
        if hour >= 23 || hour < 4 { f.append(.late) } else if (5..<8).contains(hour) { f.append(.early) }
        return f
    }
}

/// Thoughts written by hand, for what Apple's model does badly. {app} is the app in front, {time} is how long.
enum ThoughtLines {
    static func about(_ k: AppInFront.Kind) -> [String] {
        switch k {
        case .web: ["All those websites, and not one is about me. I checked.", "The whole internet, and they still can't find the treats.", "They're looking at other animals in there. I can feel it."]
        case .mail: ["Nobody has emailed me. It must be a mistake.", "They're writing back. I would have stared until it went away.", "Another email. I also ignore things until they go away."]
        case .chat: ["Whoever they're texting, I was here first.", "They're telling someone about me. I can tell by the typing.", "So much typing to say hello. I just blink slowly."]
        case .ai: ["They asked it a question. I knew the answer. It was treats.", "{app} answers every time. I find that a little desperate.", "They're talking to {app} again. I also give answers. Mostly no."]
        case .music: ["If they're picking a song, mine is the sound of a treat bag.", "A million songs, and none of them are about me. Strange.", "I also make noises at night. Nobody calls that an album."]
        case .notes: ["They're writing things down. I hope one of them is my dinner.", "If it's an important note, my name should be in it.", "I never write anything down. I just stare until somebody remembers."]
        case .writing: ["I'll proofread it later, by sitting on it.", "So many words. I say all of that with one look.", "If this is a book, I'd like to be on the cover."]
        case .code: ["They're looking for a bug. I'm excellent with bugs. Nobody asked.", "They told the computer what to do, and it argued. I respect that.", "It works now. I was sitting right here, so that's teamwork."]
        case .terminal: ["They're giving it commands. I've never followed one in my life.", "They type, it types back. Strangest pen pal I've ever seen.", "No pictures in there at all. I could be the picture."]
        case .design: ["They moved it a tiny bit left. Then back. I saw everything.", "It's nice. It needs a portrait of me, but it's nice.", "I'd model for this. I've been holding the pose all day."]
        case .photo: ["They're fixing a picture. Mine never need fixing.", "If there's a photo without me in it, I can explain. Bad planning."]
        case .video: ["If this is a movie, I'm available. I do my own stunts.", "The same five seconds again. I've had shorter naps.", "They cut that part out. I hope it wasn't my part."]
        case .models: ["They're turning it around to see the back. I just walk around things.", "They're making a shape. I hope it's a box.", "It has no fur and it can't sit. I'm not worried."]
        case .files: ["So many folders, and not one is full of treats.", "They've lost something. I didn't take it. I'd like that noted.", "They put things inside things inside things. I do that with couches."]
        case .calendar: ["I checked the calendar. Dinner isn't on it. I'm staying calm.", "Every day in there is full. Mine are too, if naps count."]
        case .numbers: ["All those little boxes, and none of them fit me.", "They're adding things up. I can count too. One treat. Not enough."]
        case .game: ["They're playing without me. I'm choosing to call it practice.", "I'd be good at this. I'd just sit on whoever was winning.", "Everyone in there keeps running. Has nobody told them about lying down?"]
        case .reading: ["They're reading. I'm helping by being quiet very close to them.", "If the story has no animal in it, I have notes."]
        case .call: ["There's a small person in the computer. They didn't bring me anything.", "Someone should hold me up to the camera. Everyone would feel better."]
        case .settings: ["They're changing the settings. I'm already set exactly right.", "I hope one of those switches is for dinner."]
        case .watching: ["We're watching something. I've decided it's about me.", "I missed the beginning. And the middle. I was asleep. Great show."]
        case .slides: ["One of those slides should just be me. For morale.", "A whole presentation, and I'm not in it. Bold choice."]
        case .store: ["If they're getting something new, I hope it comes in a box."]
        case .sound: ["They're recording. I have several noises they haven't asked about.", "That little noise again and again. When I do it, it's a problem."]
        }
    }

    /// For any app, known or not.
    static let anyApp = ["{app} gets both hands. I get one. We should talk.", "They picked {app} over me. I'll remember that until dinner.",
                         "Is {app} soft? Then I don't see the point of it.", "I've been watching {app}. It hasn't done one trick.", "{app} has their full attention. I taught it that."]

    static let strangeApp = ["I don't know what {app} is, but it's sitting in my spot.", "What is {app}? Never mind. I've already decided I don't like it.", "I sniffed {app}. Nothing. I'll allow it."]

    static func about(_ f: Attention.Fact) -> [String] {
        switch f {
        case .opened: ["Oh good, {app}. I had nothing planned either.", "They opened {app}. Nobody checked with me first.", "{app} now. Fine. I'll sit here and look interested.", "New window. I'll have to get used to it before I can nap.", "So we're doing {app} now. I was just getting comfortable."]
        case .returned: ["They're back. I didn't move, so nobody can prove I missed them.", "They left me in charge. I'm happy to report nothing happened.", "They were gone forever. Or a few minutes. I don't do clocks.", "Oh, they're back. I was just about to not worry.", "They came back. They always come back. I was never worried. Much."]
        case .backAndForth: ["Back to {app}. It's like watching me at the front door.", "In and out of {app}. I do that with doors. Good system.", "They keep checking {app}. I check my bowl the same way.", "{app} again. Whatever they lost in there, I didn't take it.", "They left {app}. They came back. I respect not deciding."]
        case .early: ["They're up early. I've been up since I felt like it.", "It's early. I'd say good morning, but breakfast comes first."]
        case .late: ["It's the middle of the night. Finally, normal hours.", "I'm not staying up to keep them company. I just happen to be here.", "Everyone else is asleep. We do our best work like this.", "It's very quiet. Just me, them and {app}. I don't hate it.", "I'm in charge at this hour. They can stay, though."]
        case .long: ["{time} of {app}. I'd clap, but I'm comfortable.", "{time} in {app}. I slept through most of it. Great work, though.", "{time} of {app}. I've been supervising with my eyes closed.", "That's {time} in {app}. My record for sitting is much longer.", "{time} in {app}, and I've been here the whole time. You're welcome."]
        }
    }

    static let pet = ["I had a plan. Then I had a nap. The nap was better.", "I've been sitting very still. I think it's going well.", "Dinner is later. I've decided later should be now.", "I look good from this side. I checked. Also the other side.",
                      "I heard a noise. I've decided it was nothing. I'm watching it, though.", "I like them. Nobody needs to know that.", "I've guarded this corner all day. Nobody has taken it. Success.", "Somewhere there's a box with nobody in it. I think about that.",
                      "My schedule is full. It's this, and then more of this.", "I was going to do something today. I did this instead. No regrets.", "If I stare at the kitchen long enough, dinner happens. It's science.", "They looked at me. I looked away first, so I won."]
    static let cat = ["My tail moved. I didn't ask it to. We'll talk later.", "I cleaned one paw. The other one can wait its turn.", "The little arrow went past again. One day I'll catch it.", "My whiskers know something. They won't tell me what.",
                      "I'm purring. It's a private matter.", "They keep a mouse on the desk. They never let me have it.", "I could knock something over. I won't. But I could.", "I sat in the box. The box is mine now. That's the law."]

    static func fill(_ line: String, app: String?, hours: Int = 0) -> String? {
        if line.contains("{app}"), app.map({ $0.isEmpty || $0.count > 22 }) ?? true { return nil }
        let count = ["an", "two", "three", "four", "five", "six"]
        var time = hours < 1 || hours > 6 ? "hours" : hours == 1 ? "an hour" : count[hours - 1] + " hours"
        if line.hasPrefix("{time}") { time = time.prefix(1).uppercased() + time.dropFirst() }
        return line.replacingOccurrences(of: "{time}", with: time).replacingOccurrences(of: "{app}", with: app ?? "")
    }
}
