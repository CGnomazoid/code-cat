import AppKit
import ApplicationServices

/// "Which one?": when several things fit what they asked for equally well, she uses what they said to tell them apart
/// ("the Reply next to Invoice 2211", "the second one"), and asks when that doesn't settle it. She never just takes the first.
enum Which {
    enum Pick { case one(AX.Found), ask([AX.Found], [String]), none }

    // MARK: Words

    private static let order = ["first": 0, "1st": 0, "top": 0, "second": 1, "2nd": 1, "third": 2, "3rd": 2, "fourth": 3, "4th": 3, "fifth": 4, "5th": 4, "last": -1, "bottom": -1]
    private static let numbers = ["1": 0, "one": 0, "2": 1, "two": 1, "3": 2, "three": 2, "4": 3, "four": 3, "5": 4, "five": 4]
    private static let small: Set<String> = ["the", "and", "for", "with", "that", "this", "one", "click", "press", "button", "link", "tab", "row", "please", "can", "you",
                                             "next", "beside", "near", "under", "from", "its", "mine", "into", "box", "field", "open", "choose", "type", "menu", "item"]

    /// Places rather than names: "the Share button in the toolbar" needs no “toolbar” written anywhere.
    private static let places: Set<String> = ["toolbar", "sidebar", "window", "page", "corner", "bar", "list", "left", "right", "top", "bottom", "middle", "dialog", "sheet", "app", "website", "site"]

    /// "second Reply" is the second one called Reply.
    static func ordinal(_ target: String) -> (rest: String, n: Int)? {
        let w = AX.norm(AX.tidy(target).words).split(separator: " ").map(String.init)
        guard w.count > 1, let n = order[w[0]] else { return nil }
        return (w.dropFirst().joined(separator: " "), n)
    }

    /// "Reply next to Invoice 2211" is Reply, by Invoice 2211.
    static func beside(_ target: String) -> (name: String, near: String)? {
        let t = target.lowercased()
        for p in [" next to ", " beside ", " in the row of ", " in the ", " under ", " near ", " for ", " from ", " by ", " in "] {
            guard let r = t.range(of: p) else { continue }
            let name = String(t[..<r.lowerBound]), near = String(t[r.upperBound...])
            if !AX.norm(name).isEmpty, !AX.norm(near).isEmpty { return (name, near) }
        }
        return nil
    }

    static func words(_ s: String) -> Set<String> {
        Set(AX.norm(s).split(separator: " ").map(String.init).filter { !small.contains($0) && ($0.count > 2 || Int($0) != nil) })
    }

    /// The one whose surroundings fit what was said, or nil. Words every one of them has tell nothing.
    /// `strict` is for a whole request, which can be about several things: then no other may fit at all.
    static func match(_ said: String, name: String, _ around: [String], strict: Bool) -> Int? {
        let sets = around.map(words)
        guard let first = sets.first else { return nil }
        let telling = words(said).subtracting(words(name)).subtracting(sets.dropFirst().reduce(first) { $0.intersection($1) })
        let hits = sets.map { $0.intersection(telling).count }
        guard let most = hits.max(), most > 0, hits.filter({ $0 == most }).count == 1 else { return nil }
        if strict, hits.filter({ $0 > 0 }).count > 1 { return nil }
        return hits.firstIndex(of: most)
    }

    /// Their answer to "which one?": "the second one", "2", "the last".
    static func position(_ answer: String, of count: Int) -> Int? {
        let w = AX.norm(answer).split(separator: " ").map(String.init)
        let named = w.compactMap { order[$0] }
        // "one" only counts alone: "the blue one" isn't number one.
        let n = named.count == 1 ? named[0] : named.isEmpty ? (w.count == 1 ? numbers[w[0]] : w.count == 2 && w[0] == "number" ? numbers[w[1]] : nil) : nil
        return n.flatMap { at($0, count) }
    }

    static func at(_ n: Int, _ count: Int) -> Int? { n < 0 ? count - 1 : n < count ? n : nil }

    // MARK: Asking

    /// What she asked about, until they answer.
    private struct Open { let names: Set<String>; let app: String; let said: String; let at: Double }
    @MainActor private static var open: Open?
    /// She asked which one a moment ago, and what they say now is likely the answer.
    @MainActor static var isWaiting: Bool { open.map { ProcessInfo.processInfo.systemUptime - $0.at < 300 } ?? false }

    /// What they mean by this name in this app, or the ones it could be.
    @MainActor static func pick(_ said: String, in a: NSRunningApplication, menusOnly: Bool = false, typing: Bool = false) -> Pick {
        func look(_ s: String) -> [AX.Found] {
            if menusOnly { return AX.findMenu(s, in: a) }
            let hits = AX.find(s, in: a, typing: typing, limit: 12)
            if typing { return hits }
            let menus = AX.findMenu(s, in: a)
            guard let m = menus.first else { return hits }
            guard let h = hits.first else { return menus }
            return m.score > h.score + 5 || (h.frame == nil && m.score >= 50) ? menus : hits
        }
        var found = look(said), n: Int?, near: String?
        // The whole thing may be a name ("Show in Finder", "First Name"), so it's only taken apart when nothing is called that.
        if (found.first?.score ?? 0) < 60 {
            if let o = ordinal(said), case let f = look(o.rest), (f.first?.score ?? 0) >= 60 { found = f; n = o.n }
            else if let b = beside(said), case let f = look(b.name), (f.first?.score ?? 0) >= 60 { found = f; near = b.near }
        }
        guard let top = found.first else { return .none }
        let all = rivals(found)
        guard all.count > 1 else {
            // "Delete next to Budget" with no Budget in sight: not the only Delete there is.
            if let near, top.path == nil, let w = AX.frontWindow(of: a) {
                let want = words(near).subtracting(places).subtracting(words(a.localizedName ?? ""))
                if !want.isEmpty, want.isDisjoint(with: words(AX.text(of: w))) { return .none }
            }
            if let n, n > 0 { return .none }
            return .one(top)
        }
        let around = all.map { f in f.path ?? surroundings(f, others: all) }
        let names = Set(all.map { AX.norm($0.label) }), id = a.bundleIdentifier ?? "", now = ProcessInfo.processInfo.systemUptime
        let asked = open.flatMap { $0.app == id && !$0.names.isDisjoint(with: names) && now - $0.at < 300 ? $0 : nil }
        // Asked and not answered yet: the model doesn't get to guess for them.
        if let asked, asked.said == Reach.said { return .ask(all, around) }
        var i: Int?
        if let n { i = at(n, all.count) }
        if i == nil, let near { i = match(near, name: top.label, around, strict: false) }
        if i == nil, asked != nil { i = position(Reach.said, of: all.count) ?? match(Reach.said, name: top.label, around, strict: false) }
        if i == nil, n == nil, near == nil { i = match(Reach.said, name: top.label, around, strict: true) }
        if let i { open = nil; return .one(all[i]) }
        open = Open(names: names, app: id, said: Reach.said, at: now)
        return .ask(all, around)
    }

    static func question(_ said: String, _ all: [AX.Found], _ around: [String]) -> String {
        let list = zip(all, around).prefix(6).enumerated().map { i, x in
            let (f, near) = x
            if let p = f.path { return "\(i + 1). \(p)" }
            let hint = near.split(separator: "\n").joined(separator: ", ")
            return "\(i + 1). \(f.kind) “\(f.label.prefix(40))”" + (hint.isEmpty ? "" : " by “\(hint.prefix(60))”")
        }
        return "Nothing was done: \(all.count) things fit “\(said)”, from top to bottom: " + list.joined(separator: "; ") + ". Ask them which one they mean, then wait for their answer. Don't pick for them."
    }

    // MARK: Telling them apart

    /// The ones that fit as well as the best does, top to bottom. The same thing twice counts once: a row and its cell,
    /// or two links to the same page.
    @MainActor static func rivals(_ found: [AX.Found]) -> [AX.Found] {
        guard let top = found.first else { return [] }
        var out: [AX.Found] = [], pages: Set<String> = []
        for f in found where f.score >= top.score - 2 && f.enabled == top.enabled && (f.path == nil) == (top.path == nil) {
            if let p = f.path {
                if !out.contains(where: { $0.path == p }) { out.append(f) }
                continue
            }
            guard let r = f.frame else { continue }
            if out.contains(where: { o in o.frame.map { $0.insetBy(dx: -2, dy: -2).contains(r) || r.insetBy(dx: -2, dy: -2).contains($0) } ?? false }) { continue }
            if f.role == "AXLink", let e = AX.element(f.id), let u = AX.value(e, "AXURL"), !pages.insert("\(AX.norm(f.label)) \(u)").inserted { continue }
            out.append(f)
        }
        guard top.path == nil else { return out }
        return out.sorted { a, b in
            guard let x = a.frame, let y = b.frame else { return false }
            return abs(x.midY - y.midY) > 8 ? x.midY > y.midY : x.minX < y.minX
        }
    }

    /// The words around it that aren't around the others: climbs until the next step up would take in another one.
    @MainActor private static func surroundings(_ f: AX.Found, others: [AX.Found]) -> String {
        guard var e = AX.element(f.id) else { return "" }
        let rest = others.filter { $0.id != f.id }.compactMap(\.frame)
        for _ in 0..<8 {
            guard let up = AX.element(e, "AXParent"), !["AXWindow", "AXApplication", "AXWebArea"].contains(AX.role(up)) else { break }
            if let r = AX.frame(up), rest.contains(where: { r.contains(CGPoint(x: $0.midX, y: $0.midY)) }) { break }
            e = up
        }
        return AX.text(of: e, limit: 300, nodes: 80).split(separator: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }
            .filter { AX.norm($0) != AX.norm(f.label) }.joined(separator: "\n")
    }
}
