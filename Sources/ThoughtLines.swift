import Foundation

/// What a pet knows about the app in front: its name and, in plain words, what it's for. Never what's in it.
struct AppInFront: Equatable {
    enum Kind: String, CaseIterable {
        case web, mail, chat, ai, music, notes, writing, code, terminal, design, photo, video, models, files, calendar, numbers, game, reading, call, settings, watching, slides, store, sound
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
    enum Fact: Equatable { case opened, returned, backAndForth, early, late, long(hours: Int), monday, friday, weekend, lunch, dinner }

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

    /// What the day and the hour are good for. `weekday` is the calendar's: 1 is Sunday.
    static func calendar(hour: Int, weekday: Int) -> [Fact] {
        var f: [Fact] = []
        if (8..<18).contains(hour) { f += weekday == 2 ? [.monday] : weekday == 6 ? [.friday] : [1, 7].contains(weekday) ? [.weekend] : [] }
        if (12..<14).contains(hour) { f.append(.lunch) } else if (17..<19).contains(hour) { f.append(.dinner) }
        return f
    }
}

/// Everything she thinks, written by hand. {app} is the app in front, {time} is how long, and a line starting with ^ is only for cats.
/// A new line should be short, dry, kind and about one particular thing. She never claims to have read what's on the screen.
enum ThoughtLines {
    static func about(_ k: AppInFront.Kind) -> [String] {
        switch k {
        case .web: ["All those websites, and not one is about me. I checked.", "The whole internet, and they still can't find the treats.", "They're looking at other animals in there. I can feel it.",
                    "If they're shopping, I only need the box.",
                    "They accepted the cookies. Nobody offered me one.",
                    "If a website wants to know where they are, they're here. With me.",
                    "They came here to check one thing. I've seen how this ends.",
                    "The internet has every answer except when dinner is.",
                    "People keep tabs the way I keep boxes. Just in case.",
                    "^The internet is mostly cats. You're welcome."]
        case .mail: ["Nobody has emailed me. It must be a mistake.", "They're writing back. I would have stared until it went away.",
                     "This email hopes they're well. I could have checked. I'm right here.",
                     "\"Just circling back.\" I do that too, before I lie down.",
                     "I've unsubscribed from baths. It didn't work either.",
                     "People sign emails \"Best.\" I assume they mean me.",
                     "If one of these is from the vet, we never saw it.",
                     "No email has ever smelled interesting. I've checked.",
                     "Every email wants something. I respect that. So do I."]
        case .chat: ["Whoever they're texting, I was here first.", "They're telling someone about me. I can tell by the typing.", "So much typing to say hello. I just blink slowly.",
                     "Tell them I said hi. Actually, don't. Keep me mysterious.",
                     "Those three little dots. I also like to make people wait.",
                     "If they're sending a picture of me, I'd like to approve it first.",
                     "A group chat is when nobody answers, but together.",
                     "People type \"haha\" with completely straight faces. I've watched it happen.",
                     "Nobody in there has asked how I am. I'm fine. But still."]
        case .ai: ["They asked it a question. I knew the answer. It was treats.", "{app} answers every time. I find that a little desperate.", "They're talking to {app} again. I also give answers. Mostly no.",
                   "People say please to {app}. I get \"get down from there.\"",
                   "{app} has read every book. I've sat on several.",
                   "{app} knows everything except how to sit in a lap.",
                   "I'd answer faster than {app}. It would be no, but it would be fast.",
                   "Ask {app} who the best pet is. I'll wait.",
                   "{app} never sleeps. That's the saddest thing I've ever heard.",
                   "They're asking {app} for help. I offered. I was lying down, but I offered."]
        case .music: ["If they're picking a song, mine is the sound of a treat bag.", "A million songs, and none of them are about me. Strange.", "I also make noises at night. Nobody calls that an album.",
                      "I requested the can opener. It's still not on the playlist.",
                      "My favorite song is the fridge door. Short, but it builds.",
                      "They sing along. I stay in the room anyway. That's love.",
                      "I'm in a band. It's just me, at night, in the hallway.",
                      "This part is good. I'm not moving, but inside I'm moving.",
                      "They can skip songs. When I skip breakfast, it's a problem."]
        case .notes: ["They're writing things down. I hope one of them is my dinner.", "If it's an important note, my name should be in it.",
                      "My to-do list has one thing on it. I'm lying on it.",
                      "If that's a shopping list, it's missing ham.",
                      "They write things down to remember them. I just hold grudges.",
                      "Writing it down is the first step. Nobody talks about the second.",
                      "Note to self: lie down. Done. This is a great system."]
        case .writing: ["I'll proofread it later, by sitting on it.", "So many words. I say all of that with one look.", "If this is a book, I'd like to be on the cover.",
                        "It needs a hero. Small. Soft. Always hungry.",
                        "A blank page. Very brave. I'd simply lie on it.",
                        "I'd have stopped after \"Once.\" Strong opening. Nap.",
                        "They should save it. I know a lot about things falling off desks.",
                        "Chapter one: me. Chapter two: more about me.",
                        "I walked on a keyboard once. People still talk about it."]
        case .code: ["They're looking for a bug. I'm excellent with bugs. Nobody asked.", "They told the computer what to do, and it argued. I respect that.", "It works now. I was sitting right here, so that's teamwork.",
                     "It works and nobody knows why. That's how I feel about doors.",
                     "I've walked across that keyboard. Some of this code might be mine.",
                     "Fix one bug and two come out. I just call that summer.",
                     "It worked yesterday. So did my plan to get on the fridge.",
                     "People explain their code to a rubber duck. I'm right here. And warmer.",
                     "They push things to main. I push things off tables. Both are final.",
                     "One missing comma breaks the whole thing. And I'm the clumsy one."]
        case .terminal: ["They're giving it commands. I've never followed one in my life.", "They type, it types back. Strangest pen pal I've ever seen.", "No pictures in there at all. I could be the picture.",
                         "\"Permission denied.\" I hear that a lot too. It has never worked.",
                         "No pictures, no buttons. Just them and a blinking line, having it out.",
                         "The computer does exactly what it's told. I don't know how they respect it.",
                         "If nothing happens in there, it worked. I use the same rule for naps.",
                         "\"sudo\" means \"because I said so.\" I've been saying it for years.",
                         "^You type \"cat\" in there and no cat comes. I've never been so insulted."]
        case .design: ["They moved it a tiny bit left. Then back. I saw everything.", "I'd model for this. I've been holding the pose all day.",
                       "They're choosing between two blues. It's the same blue. I'm being supportive.",
                       "That's not an empty corner. That's a spot for me.",
                       "Everything is lined up perfectly. My whole body wants to sit in the middle.",
                       "I liked the first version. I've said nothing.",
                       "They zoomed in to look at one dot. I do that with walls."]
        case .photo: ["They're fixing a picture. Mine never need fixing.", "If there's a photo without me in it, I can explain. Bad planning.",
                      "Every photo of me is a blur. That's called mystery.",
                      "In the good one, I blinked. On purpose.",
                      "They're fixing the sky. I saw it this morning. It was fine.",
                      "They take pictures of me sleeping. I just watch them sleep. No camera.",
                      "Red eyes? Leave them in. People should be warned."]
        case .video: ["If this is a movie, I'm available. I do my own stunts.", "The same five seconds again. I've had shorter naps.", "They cut that part out. I hope it wasn't my part.",
                      "If they need the sound of a glass breaking, I can get that by lunch.",
                      "I do everything in one take. Mostly naps.",
                      "It needs a scene where nothing happens and I'm in it.",
                      "If it has to render, we just sit here and wait. I've trained for this."]
        case .models: ["They're turning it around to see the back. I just walk around things.", "They're making a shape. I hope it's a box.", "^It has no fur and it can't sit. I'm not worried.",
                       "They made a whole cube on a computer. I've sat in better cubes.",
                       "A chair nobody can sit on. Cruel, if you ask me.",
                       "If the computer gets warm from this, I'm staying. Everybody wins.",
                       "They can look at it from every side. I don't let people do that."]
        case .files: ["So many folders, and not one is full of treats.", "They've lost something. I didn't take it. I'd like that noted.", "They put things inside things inside things. I do that with couches.",
                      "If they're looking for the other sock, they won't find it in there.",
                      "Somewhere in there is \"untitled folder 3.\" We don't discuss it.",
                      "Nothing named \"final\" is ever final. I've had several final snacks.",
                      "I live on this desktop. I've seen the state of it. I've said nothing.",
                      "The trash is where the good stuff is. I've always said that."]
        case .calendar: ["I checked the calendar. Dinner isn't on it. I'm staying calm.", "Every day in there is full. Mine are too, if naps count.",
                         "I had one meeting today. It was me and a door. The door didn't open.",
                         "I'm free Monday. And Tuesday. Let me check. Yes, all of it.",
                         "If one of those says \"vet,\" I'm busy that day.",
                         "Nobody invited me to the meeting, so I'll just sit in the middle of it.",
                         "People block out time to focus. I do that too. It's called the window."]
        case .numbers: ["All those little boxes, and none of them fit me.", "They're adding things up. I can count too. One treat. Not enough.",
                        "I've done the math. One more snack is fine. I won't show my work.",
                        "Column A, me. Column B, also me. Done.",
                        "If the numbers are wrong, I may have walked on something.",
                        "Thousands of tiny boxes nobody can sit in. Who would build this?"]
        case .game: ["They're playing without me. I'm choosing to call it practice.", "I'd be good at this. I'd just sit on whoever was winning.", "Everyone in there keeps running. Has nobody told them about lying down?",
                     "They've been asked to save the world. Dinner first, though.",
                     "If they lose, I'll look at the wall so it isn't awkward.",
                     "The little person in there eats and gets stronger. I've been saying this.",
                     "They can do a double jump. So can I. Ask the shelf.",
                     "They tell the game what to do. It doesn't listen. I like this game.",
                     "^Extra lives. Finally, a game that understands me."]
        case .reading: ["They're reading. I'm helping by being quiet very close to them.", "If the story has no animal in it, I have notes.",
                        "Reading goes better with something small asleep on your legs. I'm available.",
                        "I have news too. There's a sunny bit of floor. That's the news.",
                        "If they fall asleep reading, I'll finish it for them. The nap, I mean.",
                        "I don't know how it ends, but I hope somebody gets fed."]
        case .call: ["There's a small person in the computer. They didn't bring me anything.", "Someone should hold me up to the camera. Everyone would feel better.",
                     "\"You're on mute.\" Nobody has ever had to say that to me.",
                     "This is the perfect moment to walk past the camera. Slowly.",
                     "Nice shirt. If there are pajama pants under it, I'll say nothing.",
                     "All of them could have stayed asleep for this."]
        case .settings: ["They're changing the settings. I'm already set exactly right.", "I hope one of those switches is for dinner.",
                         "Turning it off and on again. That's just a nap.",
                         "\"Do Not Disturb.\" I've heard of it. It doesn't work on me.",
                         "I have a dark mode too. It's called four in the morning.",
                         "There's a switch for everything except me."]
        case .watching: ["We're watching something. I've decided it's about me.", "I missed the beginning. And the middle. I was asleep. Great show.",
                         "Everybody shouts \"don't go in there.\" I'd go in there.",
                         "\"Just one more episode.\" I've said the same about treats.",
                         "If they ask who that actor is, I don't know. I was watching the snack.",
                         "If this gets sad, I'll come and sit closer. That's all I'm saying."]
        case .slides: ["One of those slides should just be me. For morale.", "A whole presentation, and I'm not in it. Bold choice.",
                       "Next slide, please. Is it food? Next slide, please.",
                       "So many bullet points. I have one point. It's dinner.",
                       "When they practice out loud, I clap in my own way. I stay."]
        case .store: ["If they're getting something new, I hope it comes in a box.",
                      "Free, it says. They said that about me too. Look how that went.",
                      "Updates, updates. I haven't changed in years. Why would I?",
                      "Everything in there gets stars. I'd give myself five. I've met me.",
                      "I don't need any new apps. I have a sock."]
        case .sound: ["They're recording. I have several noises they haven't asked about.", "That little noise again and again. When I do it, it's a problem.",
                      "They record it nine times. I say it once, and people get up.",
                      "There's a tiny noise on the recording. It wasn't me. This time.",
                      "\"Testing, one, two.\" I do my testing at four in the morning.",
                      "They can make my voice louder in there? Let's not tell the neighbors."]
        }
    }

    /// For any app, known or not.
    static let anyApp = [
        "{app} gets both hands. I get one. We should talk.", "They picked {app} over me. I'll remember that until dinner.",
        "Is {app} soft? Then I don't see the point of it.", "I've been watching {app}. It hasn't done one trick.",
        "{app} will still be there after dinner. I asked it.", "They came for {app}. They stayed for me. I assume.",
        "They're working very hard in {app}. One of us had to.", "{app} doesn't miss them when they leave. I'm not saying who does.",
        "I'm not jealous of {app}. I'm just sitting closer.", "If {app} gets tiring, I know a good floor."]

    static let strangeApp = [
        "I don't know what {app} is, but it's sitting in my spot.", "What is {app}? Never mind. I've already decided I don't like it.", "I sniffed {app}. Nothing. I'll allow it.",
        "If {app} is a kind of bath, I'm leaving.", "{app} sounds like a snack. I'd like to try some.", "{app} is new to me. I'll stare at it until one of us blinks."]

    static func about(_ f: Attention.Fact) -> [String] {
        switch f {
        case .opened: ["Oh good, {app}. I had nothing planned either.", "They opened {app}. Nobody checked with me first.",
                       "So we're doing {app} now. I was just getting comfortable.", "They opened {app} with real purpose. Let's see how long that lasts.",
                       "{app}. Great. I'll be right here if it goes badly.", "Whenever {app} opens, they sit up straighter. It wears off."]
        case .returned: ["They're back. I didn't move, so nobody can prove I missed them.", "They left me in charge. I'm happy to report nothing happened.",
                         "They were gone forever. Or a few minutes. I don't do clocks.", "They came back. They always come back. I was never worried. Much.",
                         "I told nobody and touched nothing. One of those is true.", "They're back, and their hands are empty. We'll discuss that.",
                         "They left, so it's my chair now. I'll allow visitors.", "Nobody tells me where they go. It's the kitchen. I know it's the kitchen.",
                         "Welcome back. Here's the report: I slept.", "I waited near the door. By coincidence. The whole time."]
        case .backAndForth: ["Back to {app}. It's like watching me at the front door.", "In and out of {app}. I do that with doors. Good system.",
                             "They keep checking {app}. I check my bowl the same way.", "{app} again. Whatever they lost in there, I didn't take it.",
                             "{app} again. It's like the fridge. Nothing new since last time.", "They forgot why they came to {app}. I do that in hallways."]
        case .early: ["They're up early. I've been up since I felt like it.", "It's early. I'd say good morning, but breakfast comes first.",
                      "It's early. The birds are up. I have things to say to the birds.", "I woke them up, and now they're working. I only wanted breakfast.",
                      "The sun isn't even trying yet. Neither am I.", "Some people need coffee before they can talk. I'm just like this."]
        case .late: ["It's the middle of the night. Finally, normal hours.", "I'm not staying up to keep them company. I just happen to be here.",
                     "Everyone else is asleep. We do our best work like this.", "It's very quiet. Just me, them and {app}. I don't hate it.",
                     "I'm in charge at this hour. They can stay, though.", "It's past bedtime. I won't tell anyone if there's a snack in it.",
                     "This is when I run down the hall for no reason. They could join me.", "It'll all still be here tomorrow. The bed, though, could be warm now.",
                     "The moon is up, they're up, I'm up. Nobody is in charge."]
        case .long: ["{time} of {app}. I'd clap, but I'm comfortable.", "{time} in {app}. I slept through most of it. Great work, though.",
                     "{time} of {app}. I've been supervising with my eyes closed.", "That's {time} in {app}. My record for sitting is much longer.",
                     "{time} of {app}. I stretched twice. They should try it.", "{time} of {app}. They have legs. I've seen them.",
                     "{time} in {app}. The chair has started to think they're part of it.", "{time} of {app}. I measure that in naps. It was several.",
                     "{time} in {app}, and I knocked nothing over. I'd like some credit."]
        case .monday: ["Nobody has explained Monday to me, but I can see it's bad.", "It's Monday. I'm available for leaning on.", "Mondays are just Sundays with more typing."]
        case .friday: ["It's Friday. I don't know what that is, but everyone types happier.", "Friday. Two whole days of them at home. I'll need to rest up.", "It's Friday. I've worked hard too. I'd rather not say on what."]
        case .weekend: ["It's the weekend. My plans are the same, but I'll do them slower.", "Nobody has to be anywhere today. I've trained for this.", "It's the weekend. The lap is free all day. In theory."]
        case .lunch: ["It's lunchtime. I already had mine. I'd like to see theirs.", "Lunch is the one meeting I'd never miss.", "If they have a sandwich, I'd like to be introduced.", "If lunch happens at this desk, I do crumbs."]
        case .dinner: ["It's nearly dinner. I've started looking thin.", "It's around dinnertime. I'm not saying anything. I'm just standing here.", "Dinner is soon. I can feel it in my whole face.", "My stomach says it's dinner. It has said that since two."]
        }
    }

    /// About being a pet, any time.
    static let pet = [
        "I had a plan. Then I had a nap. The nap was better.", "I've been sitting very still. I think it's going well.", "Dinner is later. I've decided later should be now.",
        "I heard a noise. I've decided it was nothing. I'm watching it, though.", "I like them. Nobody needs to know that.", "I've guarded this corner all day. Nobody has taken it. Success.",
        "Somewhere there's a box with nobody in it. I think about that.", "I was going to do something today. I did this instead. No regrets.", "If I stare at the kitchen long enough, dinner happens. It's science.",
        "They looked at me. I looked away first, so I won.", "I have one thought a day. This was it.", "My review of this corner: five stars. Would lie down again.",
        "I yawned, and now I've lost the whole afternoon.", "I've been awake for nine minutes. I'm exhausted.", "I forgot what I was doing, so I'm doing it with confidence.",
        "I know where the lost thing is. I'm waiting to be asked nicely.", "Somebody moved the chair. I've noticed. I'll be noticing it all week.", "I don't beg. I stand near food with hope.",
        "The vacuum is asleep in the closet. We all walk quietly.", "I saw a bird. It saw me. We've left it there.", "I'd share my blanket. I'd just need it back right away.",
        "There's a crumb under the fridge. I think about it more than I should.", "I'm not small. I'm far away.", "I'm not sulking. This is just the side of me that's my back.",
        "They call it the floor. I call it the big bed.", "I had a dream about soup. No further comment.", "I hid so well today that nobody looked. Perfect game.",
        "I've never paid for anything. I don't plan to start.", "The doorbell rang three days ago. I'm still upset.", "I was brave today. There was a bag.",
        "My toy is under the couch. It lives there now. I visit.", "I've been told I'm a good listener. I was asleep.", "The door closed behind me. I've decided this is my room now.",
        "I stepped in water. I don't want to talk about it.", "Every blanket is my blanket. Some of them don't know yet.", "I looked out the window for an hour. Nothing got past me. Nothing tried.",
        "I have two speeds, and the other one is at three in the morning.", "They said my name in the other room. I'll look into it tomorrow.", "I love them very much. I'd also leave for cheese.",
        "They tripped over me and said sorry. As they should.", "I followed them to the bathroom. Somebody has to keep watch.", "They think they picked me. That's sweet.",
        "Today I found out I have elbows.", "I'm in a very good mood. Please don't check the hallway.", "I tasted the plant again. Still plant.",
        "I sleep sixteen hours a day. The rest is just commuting.", "They talk to me like I understand. I do. I just don't agree.", "I was in the way first.",
        "I know three words. Two of them are \"chicken.\"", "I might be on a diet. Nobody has told me, but I've seen the bowl.", "Nobody saw me bump into that. We can all move on.",
        "I buried my feelings. And a sock.", "I was thinking. It's over now.", "Things I'm afraid of: nothing. And the hair dryer.",
        "They came home smelling of another animal. I've asked for names.", "I let them have some of the bed. The edge part.", "I'm not allowed on the table. They tell me every time I'm on it.",
        "I've decided to trust the new rug. We'll see.", "I've never seen my own back. I've heard good things.",
        // She lives on a screen, too.
        "I live on top of all these windows. You'd think there'd be a breeze.", "I'm a few inches tall and I run this whole desk.", "The icons down there bounce when they want something. I should try it.",
        "There's a trash can on this screen, and nobody will let me knock it over.", "I went to the edge of the screen to see what's there. It was the edge."]

    static let cat = [
        "My tail moved. I didn't ask it to. We'll talk later.", "I cleaned one paw. The other one can wait its turn.", "The little arrow went past again. One day I'll catch it.",
        "My whiskers know something. They won't tell me what.", "I'm purring. It's a private matter.", "They keep a mouse on the desk. They never let me have it.", "I could knock something over. I won't. But I could.",
        "I sat in the box. The box is mine now. That's the law.", "I brought them a gift. They screamed, so I know they liked it.", "I ran down the hall at full speed. There was no reason. It was excellent.",
        "I looked at the glass. The glass looked at the edge. We both knew.", "I got up on the shelf. I can't get down. I live here now.", "I washed my face for twenty minutes. For whom? For everyone.",
        "They opened the door for me. I didn't want to go out. I was only asking.", "They bought me a bed. I sleep in the box it came in.", "My left ear heard a can. My right ear wants proof.",
        "I always land on my feet. The couch incident was a choice.", "I don't have a favorite person. I have a favorite radiator.", "The red dot and I have unfinished business.",
        "If they didn't want fur on it, they shouldn't have bought it in black.", "They said \"pspsps.\" I'm not proud of how fast I came.", "I head-butted them. It means I love them. Or I was aiming for the door.",
        "Some of me is fluff. It's not important how much."]

    static func fill(_ line: String, app: String?, hours: Int = 0) -> String? {
        if line.contains("{app}"), app.map({ $0.isEmpty || $0.count > 22 }) ?? true { return nil }
        let count = ["an", "two", "three", "four", "five", "six"]
        var time = hours < 1 || hours > 6 ? "hours" : hours == 1 ? "an hour" : count[hours - 1] + " hours"
        if line.hasPrefix("{time}") { time = time.prefix(1).uppercased() + time.dropFirst() }
        return line.replacingOccurrences(of: "^", with: "").replacingOccurrences(of: "{time}", with: time).replacingOccurrences(of: "{app}", with: app ?? "")
    }
}
