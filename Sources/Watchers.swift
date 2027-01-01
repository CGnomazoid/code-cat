import AppKit

/// "Tell me when this download finishes", "when the build is done", "when this page changes".
/// No permission needed: she looks at the Downloads folder (the Mac may ask once about that folder), the list of running programs,
/// and the page itself, fetched every few minutes. When it happens she hops and says so. Watches last until they fire,
/// are stopped, or half a day passes (a day for pages), and they end when Code Cat quits.
@MainActor
final class Watchers {
    enum Ask { case download, build, app, page, timer, list, stop }
    struct Fired { let line: String; var offers: [BubbleText.Offer] = [] }

    final class Watch {
        let id = UUID()
        let says: String
        let every: Double
        let until: Date
        let started = Date()
        var next = 0.0
        var busy = false
        var isTimer = false
        let check: @MainActor () async -> Fired?
        init(says: String, every: Double, for seconds: Double = 43_200, check: @escaping @MainActor () async -> Fired?) {
            self.says = says; self.every = every; self.until = Date(timeIntervalSinceNow: seconds); self.check = check
        }
    }

    private weak var pet: Pet?
    private(set) var all: [Watch] = []
    private var waiting: [Fired] = []   // news that came while she was busy
    private var timer: Timer?

    init(pet: Pet) { self.pet = pet }

    /// From the watch tool.
    static func handle(_ ask: Ask, _ detail: String, said: String = "") async -> String {
        guard let w = Reach.pet?.watchers else { return "Couldn't start watching." }
        switch ask {
        case .download: return w.watchDownloads()
        case .build: return await w.watchBuild()
        case .app: return await w.watchApp(detail)
        case .page: return await w.watchPage(detail)
        case .timer:
            // Asked about a timer or to stop one, the small model sometimes sets another instead.
            let s = said.lowercased()
            if s.range(of: "how (long|much time)|time (is )?left", options: .regularExpression) != nil { return w.list() }
            if s.range(of: "^\\W*(please )?(cancel|stop|delete|clear|turn off)\\b", options: .regularExpression) != nil { return w.stop("timer") }
            return w.startTimer(said: said, detail: detail)
        case .list: return w.list()
        case .stop: return w.stop(detail)
        }
    }

    func list() -> String {
        guard !all.isEmpty else { return "You aren't watching anything." }
        let f = RelativeDateTimeFormatter()
        return "Watching: " + all.map { "\($0.says) (since \(f.localizedString(for: $0.started, relativeTo: .now)))" }.joined(separator: "; ")
    }

    func stop(_ which: String) -> String {
        guard !all.isEmpty else { return "You weren't watching anything." }
        if which.isEmpty || ["all", "everything"].contains(which.lowercased()) {
            let n = all.count; all = []
            return n == 1 ? "Stopped watching." : "Stopped all \(n) watches."
        }
        let lower = which.lowercased()
        if ["timer", "timers", "alarm", "alarms", "reminder", "reminders"].contains(where: { lower.hasSuffix($0) }) {
            let mine = all.filter(\.isTimer)
            guard !mine.isEmpty else { return "There's no timer or reminder set." }
            // One named, like "the laundry reminder", or else all of them.
            let named = mine.filter { w in lower.split(separator: " ").contains { $0.count > 3 && !["timer", "timers", "alarm", "alarms", "reminder", "reminders"].contains($0) && w.says.lowercased().contains($0) } }
            let gone = named.isEmpty ? mine : named
            all.removeAll { w in gone.contains { $0 === w } }
            return "Cancelled " + gone.map(\.says).joined(separator: " and ") + "."
        }
        guard let w = all.max(by: { AX.score($0.says, which) < AX.score($1.says, which) }), AX.score(w.says, which) > 0 else {
            return "You aren't watching anything like “\(which)”. " + list()
        }
        remove(w.id)
        return "Stopped watching \(w.says)."
    }

    func remove(_ id: UUID) { all.removeAll { $0.id == id } }

    // MARK: What she can watch

    /// A timer or a reminder. It lives only as long as Code Cat runs, and she says so.
    func startTimer(said: String, detail: String) -> String {
        // The model's own number only counts when they said one: it likes to make them up.
        let gave = said.isEmpty || said.range(of: "\\d|minute|hour|second|\\bmins?\\b|\\bsecs?\\b|noon|midnight|o'clock", options: [.regularExpression, .caseInsensitive]) != nil
        guard let t = Self.timer(said, now: .now) ?? (gave ? Self.timer(detail, now: .now) ?? Self.timer("in " + detail, now: .now) : nil) else {
            return "Ask how long, like 10 minutes, or what time today, like 5:30. Nothing was set."
        }
        let seconds = t.due.timeIntervalSinceNow
        guard seconds <= 43_200 else { return "You can only count up to 12 hours. Nothing was set; suggest the Reminders app for later than that." }
        let clock = DateFormatter(); clock.timeStyle = .short; clock.dateStyle = .none
        let at = clock.string(from: t.due)
        let says = t.what.map { "the reminder to \($0) at \(at)" } ?? "the timer for \(at)"
        let line = t.what.map { "Reminder: \($0)." } ?? "Time's up!"
        let w = Watch(says: says, every: 1, for: seconds + 86_400) {
            guard Date.now >= t.due else { return nil }
            if !Backstage.isOn { NSSound(named: "Glass")?.play() }   // the checks are silent
            return Fired(line: line)
        }
        w.isTimer = true
        add(w)
        return "Set. You'll say “\(line)” at \(at), as long as Code Cat stays open."
    }

    /// "Set a timer for 10 minutes", "remind me to call Sam in an hour and a half", "remind me at 5 to leave".
    /// Nil when there's no time in it, or it's for another day.
    nonisolated static func timer(_ said: String, now: Date) -> (due: Date, what: String?)? {
        var s = " " + said.replacingOccurrences(of: "’", with: "'") + " "
        func swap(_ pattern: String, _ with: String) { s = s.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive]) }
        guard s.range(of: "\\b(tomorrow|next week|(mon|tues|wednes|thurs|fri|satur|sun)day)\\b", options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        swap("\\bhalf an? hour\\b", "30 minutes")
        swap("\\ban? hour and a half\\b", "90 minutes")
        swap("\\b(\\d+) and a half (hours?)\\b", "$1.5 $2")
        swap("\\ba couple (of )?", "2 ")
        for (word, n) in [("forty[ -]five", 45), ("ninety", 90), ("sixty", 60), ("fifty", 50), ("forty", 40), ("thirty", 30), ("twenty[ -]five", 25), ("twenty", 20), ("fifteen", 15),
                          ("twelve", 12), ("eleven", 11), ("ten", 10), ("nine", 9), ("eight", 8), ("seven", 7), ("six", 6), ("five", 5), ("four", 4), ("three", 3), ("two", 2), ("one", 1), ("an?", 1)] {
            swap("\\b\(word)(?=[ -](hours?|hrs?|minutes?|mins?|seconds?|secs?)\\b)", "\(n)")
        }
        var due: Date?
        var times: [Range<String.Index>] = []
        let one = "(\\d+(?:\\.\\d+)?)[ -]?(hours?|hrs?|minutes?|mins?|seconds?|secs?)\\b"
        let lengths = (try? NSRegularExpression(pattern: one, options: .caseInsensitive))?.matches(in: s, range: NSRange(s.startIndex..., in: s)) ?? []
        if !lengths.isEmpty {
            var total = 0.0, end: String.Index?
            for m in lengths {
                guard let all = Range(m.range, in: s), let n = Range(m.range(at: 1), in: s), let u = Range(m.range(at: 2), in: s), let v = Double(s[n]) else { return nil }
                // Two separate lengths are two timers, and guessing which would set the wrong one.
                if let end, !["", "and", ","].contains(s[end..<all.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()) { return nil }
                end = all.upperBound
                total += v * (s[u].lowercased().hasPrefix("h") ? 3600 : s[u].lowercased().hasPrefix("m") ? 60 : 1)
                times.append(all)
            }
            if total > 0 { due = now.addingTimeInterval(total) }
        } else if let r = s.range(of: "\\b(?:at |for )?(noon|midnight)\\b|(?:\\b(?:at|for) )(\\d{1,2})(?::(\\d\\d))? ?(a\\.?m\\.?|p\\.?m\\.?|o'clock)?(?![a-z0-9])|\\b(\\d{1,2})(?::(\\d\\d))? ?(a\\.?m\\.?|p\\.?m\\.?)(?![a-z])", options: [.regularExpression, .caseInsensitive]) {
            let found = s[r].lowercased()
            let digits = found.split { !$0.isNumber }.compactMap { Int($0) }
            var hour = found.contains("noon") ? 12 : found.contains("midnight") ? 0 : digits.first ?? 99
            let minute = digits.count > 1 ? digits[1] : 0
            guard hour < 24, minute < 60 else { return nil }
            let named = found.contains("noon") || found.contains("midnight")
            let pm = found.contains("pm") || found.contains("p.m") || s.lowercased().contains("tonight")
            let am = found.contains("am") || found.contains("a.m")
            if pm, hour < 12 { hour += 12 }
            if am, hour == 12 { hour = 0 }
            // Without am or pm, whichever comes first.
            let hours = !named && !am && !pm && (1...12).contains(hour) ? [hour % 12, hour % 12 + 12] : [hour]
            due = hours.compactMap { Calendar.current.nextDate(after: now, matching: DateComponents(hour: $0, minute: minute, second: 0), matchingPolicy: .nextTime) }.min()
            times.append(r)
        }
        guard let due else { return nil }
        for r in times.reversed() { s.replaceSubrange(r, with: "\u{1}") }
        // What it's for is what follows "to" or "about", up to where the time was.
        var what: String?
        if let r = s.range(of: "\\b(?:remind me|reminder|timer|alarm|wake me)\\b[^\u{1}]*?(?:\u{1}\\s*)?\\b(?:to|about|that|for) (?=[^\u{1}\\s])", options: [.regularExpression, .caseInsensitive]) {
            var rest = String(s[r.upperBound...].prefix { $0 != "\u{1}" })
            rest = rest.replacingOccurrences(of: "\\s+(?:in|at|after|for)\\s*$|(?:\\s|,)*(?:please|tonight|today)?[.!?\\s]*$", with: "", options: [.regularExpression, .caseInsensitive])
            rest = rest.replacingOccurrences(of: "\\s+(?:in|at|after)$", with: "", options: [.regularExpression, .caseInsensitive])
            rest = rest.replacingOccurrences(of: "\\bmy\\b", with: "your", options: [.regularExpression, .caseInsensitive])
            if !rest.isEmpty { what = String(rest.prefix(120)) }
        }
        return (due, what)
    }

    static let partial: Set<String> = ["download", "crdownload", "part", "partial", "opdownload", "filepart"]

    func watchDownloads() -> String {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        func names() -> [String]? { try? FileManager.default.contentsOfDirectory(atPath: folder.path) }
        func isPartial(_ n: String) -> Bool { Self.partial.contains((n as NSString).pathExtension.lowercased()) }
        guard let start = names() else {
            return "Couldn't look in Downloads. If the Mac asked about the Downloads folder, they can allow it in System Settings > Privacy & Security > Files & Folders."
        }
        let before = Set(start)
        let going = start.filter(isPartial)
        add(Watch(says: "your download", every: 2) {
            guard let now = names() else { return nil }
            guard !now.contains(where: isPartial) else { return nil }
            let done = now.filter { !before.contains($0) && !$0.hasPrefix(".") && !isPartial($0) }
            guard !done.isEmpty else { return nil }
            let newest = done.max { a, b in
                let da = (try? folder.appending(path: a).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? folder.appending(path: b).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da < db
            }!
            let url = folder.appending(path: newest)
            return Fired(line: "Your download finished: \(newest).", offers: [.init(title: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }])
        })
        return going.isEmpty ? "Watching Downloads. Nothing is downloading yet, so you'll say when the next download finishes."
            : "Watching \(going.count == 1 ? "the download" : "\(going.count) downloads"). You'll say when it's done."
    }

    /// Programs that compile and build. When they've all been gone a few seconds, the build is done.
    static let builders: Set<String> = ["xcodebuild", "swift-build", "swift-frontend", "swiftc", "clang", "clang++", "ld", "ld64", "make", "gmake", "ninja",
                                        "cmake", "cargo", "rustc", "gradle", "tsc", "webpack", "esbuild", "go", "bazel", "javac", "ibtool", "actool", "dotnet", "msbuild"]

    nonisolated static func programs() async -> [String] {
        (await MacActions.run("/bin/ps", ["-Ac", "-o", "comm="]) ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    func watchBuild() async -> String {
        let now = Set(await Self.programs()).intersection(Self.builders)
        var seen = !now.isEmpty
        var quietSince: Double?
        add(Watch(says: "the build", every: 2) {
            let busy = !Set(await Self.programs()).intersection(Self.builders).isEmpty
            let t = ProcessInfo.processInfo.systemUptime
            if busy { seen = true; quietSince = nil; return nil }
            guard seen else { return nil }
            let since = quietSince ?? t
            quietSince = since
            return t - since >= 5 ? Fired(line: "The build looks done.") : nil
        })
        return now.isEmpty ? "Nothing is building right now, so you'll say when the next build finishes."
            : "Watching the build (\(now.sorted().joined(separator: ", "))). You'll say when it's done."
    }

    func watchApp(_ name: String) async -> String {
        guard !name.isEmpty else { return "Ask which app or program to watch." }
        if let app = Reach.running(named: name) {
            let label = app.localizedName ?? name
            add(Watch(says: label, every: 2) { app.isTerminated ? Fired(line: "\(label) quit.") : nil })
            return "Watching \(label). You'll say when it quits."
        }
        let want = name.lowercased(), running = await Self.programs()
        guard let match = running.first(where: { $0.lowercased() == want }) ?? running.first(where: { $0.lowercased().hasPrefix(want) }) else {
            return "Nothing called \(name) is running."
        }
        add(Watch(says: match, every: 2) { (await Self.programs()).contains(match) ? nil : Fired(line: "\(match) finished.") })
        return "Watching \(match). You'll say when it finishes."
    }

    func watchPage(_ address: String) async -> String {
        let found = address.isEmpty ? (Reach.canRead ? AX.frontPageURL() : nil) : MacActions.webAddress(address)
        guard let url = found, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return address.isEmpty ? "Couldn't tell which page they're on. Ask for its address." : "That doesn't look like a web address."
        }
        let host = (url.host() ?? "the page").replacingOccurrences(of: "www.", with: "")
        guard let first = await Self.pageLines(url) else { return "Couldn't load \(host), so you can't watch it." }
        var last = first
        add(Watch(says: host, every: 300, for: 86_400) {
            guard let now = await Self.pageLines(url) else { return nil }
            let old = Set(last), new = Set(now)
            guard new.symmetricDifference(old).count >= 2 else { return nil }
            let added = now.first { !old.contains($0) && $0.count > 12 }
            last = now
            return Fired(line: "\(host) changed." + (added.map { " New: “\(String($0.prefix(110)))”" } ?? ""),
                         offers: [.init(title: "Open Page") { NSWorkspace.shared.open(url) }])
        })
        return "Watching \(host). You'll look every 5 minutes for a day and say when it changes. Pages that need signing in or build themselves with scripts may not show changes."
    }

    /// The words on a page, a line each, without its scripts and styles. Signed out, nothing kept.
    nonisolated static func pageLines(_ url: URL) async -> [String]? {
        var r = URLRequest(url: url)
        r.timeoutInterval = 20
        r.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (d, response) = try? await Server.session.data(for: r), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        var s = String(decoding: d.prefix(3_000_000), as: UTF8.self)
        s = s.replacingOccurrences(of: "(?is)<(script|style|noscript|svg|template)[^>]*>.*?</\\1>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?is)<!--.*?-->", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<(br|/p|/div|/li|/h[1-6]|/tr|/td|/section|/article)[^>]*>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (e, c) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")] { s = s.replacingOccurrences(of: e, with: c) }
        return s.split(separator: "\n").map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { $0.count > 2 }
    }

    // MARK: Checking

    private func add(_ w: Watch) {
        all.append(w)
        if all.count > 12 { all.removeFirst() }
        guard timer == nil else { return }
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let t = ProcessInfo.processInfo.systemUptime
        for w in all where !w.busy && t >= w.next {
            if Date() > w.until { remove(w.id); continue }
            w.busy = true
            w.next = t + w.every
            Task { @MainActor [weak self] in
                let fired = await w.check()
                w.busy = false
                guard let self, let fired, self.all.contains(where: { $0 === w }) else { return }
                self.remove(w.id)
                self.waiting.append(fired)
            }
        }
        deliver()
        if all.isEmpty, waiting.isEmpty { timer?.invalidate(); timer = nil }
    }

    /// One at a time, and not while she's answering, typing for you, or you're typing to her.
    private func deliver() {
        guard let pet, !waiting.isEmpty, !Reach.busy, !pet.bubble.model.busy, pet.pendingAction == nil, pet.bar.mode != .compose, !pet.dragging else { return }
        let f = waiting.removeFirst()
        if pet.dozing { pet.wake() }
        pet.say(f.line, offers: f.offers)
        pet.play(.jump, times: 2)
    }
}

extension Pet {
    /// Right-click > Watching > one of them: stops it.
    @objc func stopWatch(_ i: NSMenuItem) {
        guard let s = i.representedObject as? String, let id = UUID(uuidString: s) else { return }
        watchers.remove(id)
    }

    @objc func stopAllWatches() { _ = watchers.stop("") }
}
