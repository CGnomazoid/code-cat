import AppKit

/// Timers, reminders and focus sessions. They're saved as they change, so quitting Code Cat doesn't lose them:
/// what's still to come carries on, and what came due while it was closed is said when it opens again.
extension Watchers {
    struct Kept: Codable, Equatable {
        var id = UUID()
        let due: Date
        var what: String?   // a reminder's words
        var focus: Int?     // a focus session's minutes
    }

    static let key = "keptReminders"

    var isFocusing: Bool { all.contains(where: \.isFocus) }

    static func clock(_ d: Date, now: Date) -> String {
        let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none
        if !Calendar.current.isDate(d, inSameDayAs: now) { f.dateStyle = .medium; f.doesRelativeDateFormatting = true }
        return f.string(from: d)
    }

    static func left(_ due: Date, now: Date) -> String {
        let s = max(0, due.timeIntervalSince(now))
        if s < 60 { return "under a minute" }
        let m = Int((s / 60).rounded(.up))
        return m < 60 ? "\(m) minute\(m == 1 ? "" : "s")" : "\(m / 60) h \(m % 60) min"
    }

    private static func says(_ k: Kept, now: Date) -> String {
        let at = clock(k.due, now: now)
        if k.focus != nil { return "the focus time until \(at)" }
        return k.what.map { "the reminder to \($0) at \(at)" } ?? "the timer for \(at)"
    }

    private static func line(_ k: Kept) -> String {
        if let m = k.focus { return "That's your \(m) minute\(m == 1 ? "" : "s") of focus. Nice work! Time for a stretch?" }
        return k.what.map { "Reminder: \($0)." } ?? "Time's up!"
    }

    private func keep(_ k: Kept) {
        let w = Watch(says: Self.says(k, now: .now), every: 1, for: k.due.timeIntervalSinceNow + 30 * 86_400) {
            guard Date.now >= k.due else { return nil }
            if !Backstage.isOn { NSSound(named: "Glass")?.play() }   // the checks are silent
            return Fired(line: Self.line(k))
        }
        w.kept = k
        add(w)
    }

    func startTimer(said: String, detail: String) -> String {
        // The model's own number only counts when they said one: it likes to make them up.
        let gave = said.isEmpty || said.range(of: "\\d|minute|hour|second|\\bmins?\\b|\\bsecs?\\b|noon|midnight|o'clock", options: [.regularExpression, .caseInsensitive]) != nil
        guard let t = Self.timer(said, now: .now) ?? (gave ? Self.timer(detail, now: .now) ?? Self.timer("in " + detail, now: .now) : nil) else {
            return "Ask how long, like 10 minutes, or what time today, like 5:30. Nothing was set."
        }
        guard t.due.timeIntervalSinceNow <= 43_200 else { return "You can only count up to 12 hours. Nothing was set; suggest the Reminders app for later than that." }
        let k = Kept(due: t.due, what: t.what)
        keep(k)
        return "Set. You'll say “\(Self.line(k))” at \(Self.clock(t.due, now: .now)). If Code Cat is closed then, you'll say it when it opens."
    }

    /// A stretch of time to work in. She stays put and keeps her thoughts to herself until it's over. One at a time.
    func startFocus(said: String, detail: String) -> String {
        let t = Self.timer(said, now: .now) ?? Self.timer(detail, now: .now) ?? Self.timer("in " + detail, now: .now)
        let due = t?.due ?? Date(timeIntervalSinceNow: 25 * 60)
        guard due.timeIntervalSinceNow <= 43_200 else { return "A focus session can be up to 12 hours. Nothing was started." }
        all.removeAll(where: \.isFocus)
        keep(Kept(due: due, focus: max(1, Int((due.timeIntervalSinceNow / 60).rounded()))))
        return "Focus time started, until \(Self.clock(due, now: .now)). Say you'll keep them company and stay quiet until then."
    }

    /// What was saved before she quit: the rest carries on, and what's overdue is said in one go.
    func restore(from store: UserDefaults, now: Date = .now) {
        guard let d = store.data(forKey: Self.key), let saved = try? JSONDecoder().decode([Kept].self, from: d) else { return }
        // A day later a bare timer or a focus session is no news to anyone, and after a month nor is a reminder.
        let overdue = saved.filter { $0.due <= now && now.timeIntervalSince($0.due) < ($0.what == nil ? 86_400 : 30 * 86_400) }.sorted { $0.due < $1.due }
        for k in saved where k.due > now && !all.contains(where: { $0.kept == k }) { keep(k) }
        guard !overdue.isEmpty else {
            if all.allSatisfy({ $0.kept == nil }) { store.removeObject(forKey: Self.key) }
            return
        }
        let lines = overdue.map { k in
            let at = Self.clock(k.due, now: now)
            if k.focus != nil { return "your focus time ended at \(at)" }
            return k.what.map { "reminder to \($0) (\(at))" } ?? "your timer finished at \(at)"
        }
        // Still saved until she has said it.
        var news = Fired(line: "While I was closed: " + lines.joined(separator: "; ") + ".")
        news.kept = overdue
        tell(news)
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
}
