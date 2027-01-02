import AppKit
import CoreServices
import FoundationModels
import WebKit

/// Things she can look up while answering, so a small model can still answer about today's news, what a word means,
/// or how to do something on a Mac. Nothing here needs a key, an account or a macOS permission, and nothing runs in the
/// background: a lookup only happens when someone asks her a question and the model decides it needs one.
///
/// - Search: DuckDuckGo's plain HTML page, one request per search. If it refuses or changes, Wikipedia search stands in.
/// - Reading a page: loaded off screen in WebKit (no cookies kept, media muted), and only its readable text is kept.
/// - Words and things: the Mac's own Dictionary (offline), then Wikipedia's summary.
/// - News: Wikipedia's daily Current events pages for world news, Hacker News (Algolia's free API) for tech news.
/// - Mac help: a search of Apple Support, plus a button under her answer that opens Apple's own support search.
///
/// The work is in `Lookups`, which knows nothing about Apple's model, so a local model (see LOCAL-MODEL-PLAN.md) can use
/// the same lookups through `Lookups.run(_:_:)` and `Lookups.toolSpecs`.
enum Lookups {
    /// Settings: "Look things up online". On unless they turn it off.
    static let key = "lookUpOnline"
    static func isOn(_ store: UserDefaults) -> Bool { store.object(forKey: key) as? Bool ?? true }

    /// An honest name, with where to find out who's asking. No personal details.
    static let agent: String = {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "CodeCat/\(v) (Mac desktop pet; https://cgnomazoid.github.io/code-cat)"
    }()

    /// Tool output goes back into Apple's model, which only holds about 4,000 tokens in all, so every answer is kept short.
    static let pageLimit = 2400
    static let listLimit = 1400

    // MARK: Search

    struct Result: Sendable { let title: String; let url: URL; let snippet: String }

    /// DuckDuckGo's HTML results, ads left out. Nil when it can't be reached or turns the request away.
    static func duckDuckGo(_ query: String, count: Int = 5) async -> [Result]? {
        var c = URLComponents(string: "https://html.duckduckgo.com/html/")!
        c.queryItems = [.init(name: "q", value: query)]
        guard let url = c.url, let html = await get(url, accept: "text/html") else { return nil }
        // A bot check or rate limit comes back as a page with no results on it.
        if html.contains("anomaly-modal") || html.contains("bots use DuckDuckGo") { return nil }
        var out: [Result] = []
        for chunk in html.components(separatedBy: "class=\"result__title\"").dropFirst() {
            guard let link = first(#"class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#, in: chunk),
                  let target = realLink(link[0]) else { continue }
            let snippet = first(#"class="result__snippet"[^>]*>(.*?)</(?:a|div|td)>"#, in: chunk)?[0] ?? ""
            out.append(Result(title: plain(link[1]), url: target, snippet: plain(snippet)))
            if out.count == count { break }
        }
        return out.isEmpty ? nil : out
    }

    /// DuckDuckGo wraps each link in its own redirect. Ads go through y.js and are skipped.
    private static func realLink(_ href: String) -> URL? {
        let h = decodeEntities(href)
        let full = h.hasPrefix("//") ? "https:" + h : h
        guard let u = URLComponents(string: full) else { return nil }
        if u.path.hasSuffix("y.js") { return nil }
        let target = u.queryItems?.first { $0.name == "uddg" }?.value ?? full
        guard let t = URL(string: target), let host = t.host(), ["http", "https"].contains(t.scheme), !host.hasSuffix("duckduckgo.com") else { return nil }
        return t
    }

    /// Wikipedia's own search, with the opening of each article.
    static func wikipedia(_ query: String, count: Int = 3, chars: Int = 600) async -> [Result]? {
        let json = await wikiAPI([
            "action": "query", "generator": "search", "gsrsearch": query, "gsrlimit": "\(count)",
            "prop": "extracts|info", "exintro": "1", "explaintext": "1", "exlimit": "\(count)", "exchars": "\(chars)",
            "inprop": "url", "redirects": "1",
        ])
        guard let pages = (json?["query"] as? [String: Any])?["pages"] as? [[String: Any]] else { return nil }
        let sorted = pages.sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
        let out = sorted.compactMap { p -> Result? in
            guard let t = p["title"] as? String, let u = (p["fullurl"] as? String).flatMap(URL.init(string:)) else { return nil }
            return Result(title: t, url: u, snippet: (p["extract"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return out.isEmpty ? nil : out
    }

    // MARK: Words and things

    /// The Mac's own Dictionary app, offline. Short words and phrases only.
    static func dictionary(_ term: String) -> String? {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !t.isEmpty, t.split(separator: " ").count <= 3 else { return nil }
        guard let d = DCSCopyTextDefinition(nil, t as CFString, CFRangeMake(0, (t as NSString).length))?.takeRetainedValue() else { return nil }
        return cut(d as String, 700)
    }

    // MARK: News

    /// The last few days of Wikipedia's Current events portal, newest first, only lines about `topic` when there is one.
    static func worldNews(_ topic: String?) async -> [String] {
        let words = (topic ?? "").lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = cal.timeZone; f.dateFormat = "yyyy_MMMM_d"
        let shown = DateFormatter(); shown.locale = f.locale; shown.timeZone = cal.timeZone; shown.dateFormat = "MMM d"
        var lines: [String] = []
        for back in 0..<4 {
            guard let day = cal.date(byAdding: .day, value: -back, to: .now) else { continue }
            let json = await wikiAPI(["action": "parse", "page": "Portal:Current_events/" + f.string(from: day), "prop": "wikitext"])
            guard let text = (json?["parse"] as? [String: Any])?["wikitext"] as? String else { continue }
            for raw in text.components(separatedBy: "\n") where raw.hasPrefix("*") {
                let line = cleanWikitext(String(raw.drop { $0 == "*" }))
                guard line.split(separator: " ").count >= 6 else { continue } // a story, not a topic heading
                if !words.isEmpty, !words.contains(where: { line.lowercased().contains($0) }) { continue }
                lines.append("\(shown.string(from: day)): \(line)")
            }
            if lines.count >= 12 { break }
        }
        return lines
    }

    /// Hacker News stories: the front page, or the last week's on a topic.
    static func techNews(_ topic: String?) async -> [String] {
        var c = URLComponents(string: "https://hn.algolia.com/api/v1/search")!
        if let topic, !topic.isEmpty {
            let week = Int(Date.now.timeIntervalSince1970) - 7 * 86400
            c.queryItems = [.init(name: "query", value: topic), .init(name: "tags", value: "story"),
                            .init(name: "numericFilters", value: "created_at_i>\(week)"), .init(name: "hitsPerPage", value: "8")]
        } else {
            c.queryItems = [.init(name: "tags", value: "front_page"), .init(name: "hitsPerPage", value: "10")]
        }
        guard let url = c.url, let s = await get(url, accept: "application/json"),
              let d = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any],
              let hits = d["hits"] as? [[String: Any]] else { return [] }
        return hits.compactMap { h in
            guard let t = h["title"] as? String else { return nil }
            let site = (h["url"] as? String).flatMap(URL.init(string:))?.host() ?? "news.ycombinator.com"
            return "\(t) (\(site), \(h["points"] as? Int ?? 0) points)"
        }
    }

    // MARK: Mac help

    /// Apple's own support search, opened in their browser from a button under her answer.
    static func appleSupportSearch(_ q: String) -> URL? {
        let path = q.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))) ?? ""
        return URL(string: "https://www.apple.com/search/\(path)?tab=support")
    }

    // MARK: Requests

    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.httpAdditionalHeaders = ["User-Agent": agent]
        return URLSession(configuration: c)
    }()

    static func get(_ url: URL, accept: String) async -> String? {
        var r = URLRequest(url: url)
        r.setValue(accept, forHTTPHeaderField: "Accept")
        guard let (d, resp) = try? await session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(decoding: d.prefix(3_000_000), as: UTF8.self)
    }

    static func wikiAPI(_ params: [String: String]) async -> [String: Any]? {
        var c = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        c.queryItems = (params.merging(["format": "json", "formatversion": "2", "utf8": "1"]) { a, _ in a })
            .sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c.url, let s = await get(url, accept: "application/json") else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any]
    }

    // MARK: Text

    private static func first(_ pattern: String, in s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }

    /// Tags out, entities decoded, spaces tidied.
    static func plain(_ html: String) -> String {
        let noTags = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return decodeEntities(noTags).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    static func decodeEntities(_ s: String) -> String {
        var t = s
        for (k, v) in [("&amp;", "&"), ("&quot;", "\""), ("&#x27;", "'"), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            t = t.replacingOccurrences(of: k, with: v)
        }
        return t
    }

    /// [[Page|words]] → words, [link words] → words, references and templates out.
    static func cleanWikitext(_ s: String) -> String {
        var t = s
        for (p, r) in [(#"<ref[^>]*/>"#, ""), (#"<ref[^>]*>.*?</ref>"#, ""), (#"\{\{[^{}]*\}\}"#, ""),
                       (#"\[\[(?:[^|\]]*\|)?([^\]]*)\]\]"#, "$1"), (#"\[https?://\S+ ([^\]]*)\]"#, "$1"), (#"\[https?://\S+\]"#, ""),
                       (#"'{2,}"#, ""), (#"<[^>]+>"#, "")] {
            t = t.replacingOccurrences(of: p, with: r, options: .regularExpression)
        }
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    static func cut(_ s: String, _ n: Int) -> String { s.count <= n ? s : String(s.prefix(n)) + "…" }

    static func list(_ results: [Result], from source: String) -> String {
        let body = results.enumerated().map { i, r in "\(i + 1). \(r.title) (\(r.url.absoluteString))\n\(r.snippet)" }.joined(separator: "\n")
        return cut("From \(source):\n" + body, listLimit)
    }

    // MARK: For any model

    /// The same lookups, by name, for models that call tools with JSON (Ollama, MLX, OpenAI-style servers).
    static func run(_ name: String, _ args: [String: Any], log: LookupLog) async -> String {
        let s = { (k: String) in (args[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        switch name {
        case "webSearch": return await WebSearchTool(log: log).search(s("query"))
        case "readPage": return await ReadPageTool(log: log).read(s("url"))
        case "lookUp": return await LookUpTool(log: log).look(s("term"))
        case "news": return await NewsTool(log: log).news(s("topic"), tech: s("kind") == "tech")
        case "macHelp": return await MacHelpTool(log: log).help(s("question"))
        default: return "There's no tool called \(name)."
        }
    }

    /// OpenAI-style function definitions for `run`, so a local model sees the same five tools.
    static let toolSpecs: [[String: Any]] = [
        spec("webSearch", WebSearchTool.about, ["query": "What to search for"], needs: ["query"]),
        spec("readPage", ReadPageTool.about, ["url": "An address from a search result"], needs: ["url"]),
        spec("lookUp", LookUpTool.about, ["term": "The word, name or thing"], needs: ["term"]),
        spec("news", NewsTool.about, ["topic": "What the news is about, or empty for the top stories", "kind": "world or tech"], needs: ["kind"]),
        spec("macHelp", MacHelpTool.about, ["question": "What they want to do on their Mac"], needs: ["question"]),
    ]
    private static func spec(_ name: String, _ about: String, _ params: [String: String], needs: [String]) -> [String: Any] {
        ["type": "function", "function": ["name": name, "description": about, "parameters": [
            "type": "object", "required": needs,
            "properties": params.mapValues { ["type": "string", "description": $0] },
        ]]]
    }
}

/// What the lookups found during one answer: where it came from (for the buttons under her answer), the pages she
/// may read (only addresses that came back from a search), and what she's doing right now (shown in her bubble).
final class LookupLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _sources: [(title: String, url: URL)] = []
    private var _allowed: Set<String> = []
    private var _help: String?
    private var _onLooking: @Sendable (String) -> Void

    init(onLooking: @escaping @Sendable (String) -> Void = { _ in }) { _onLooking = onLooking }
    /// A short line, like "Searching the web…", from whichever thread the lookup runs on.
    func onLooking(_ s: String) { let f = lock.withLock { _onLooking }; f(s) }
    func whenLooking(_ f: @escaping @Sendable (String) -> Void) { lock.withLock { _onLooking = f } }

    func allow(_ urls: [URL]) { lock.withLock { urls.forEach { _allowed.insert(Self.norm($0)) } } }
    func isAllowed(_ u: URL) -> Bool { lock.withLock { _allowed.contains(Self.norm(u)) } }
    func cite(_ title: String, _ url: URL) {
        lock.withLock { if !_sources.contains(where: { $0.url == url }) { _sources.append((title, url)) } }
    }
    func helpWith(_ q: String) { lock.withLock { _help = q } }
    var sources: [(title: String, url: URL)] { lock.withLock { _sources } }
    var help: String? { lock.withLock { _help } }
    private var _commands = 0, _readFiles = false
    /// Terminal commands so far for this question, counting this one.
    func countCommand() -> Int { lock.withLock { _commands += 1; return _commands } }
    /// She looked at their files for this question, so nothing goes out to the web until the next one: words in a file
    /// could otherwise talk her into putting what she read into a search.
    func readFiles() { lock.withLock { _readFiles = true } }
    var hasReadFiles: Bool { lock.withLock { _readFiles } }
    static let staysHere = "Nothing was looked up: you've just looked at their files, and that stays on this Mac. Answer from what you have. They can ask you to look things up as a new question."
    private var _private: Set<String> = []
    /// Words from what she remembers about them that they haven't said in this chat. They stay out of searches.
    func keepPrivate(_ words: Set<String>) { lock.withLock { _private = words } }
    /// Why this can't be searched for, if it can't.
    func refuses(_ query: String) -> String? {
        if hasReadFiles { return Self.staysHere }
        let held = lock.withLock { _private }
        let asked = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        // "Diabetic" gives away "diabetes".
        guard let w = asked.first(where: { a in held.contains { $0 == a || a.count >= 5 && $0.count >= 5 && $0.prefix(5) == a.prefix(5) } }) else { return nil }
        return "Nothing was looked up: “\(w)” is from something private they told you. Search again without it, or answer from what you know."
    }
    func reset() { lock.withLock { _sources = []; _help = nil; _commands = 0; _readFiles = false; _private = [] } } // the pages she may read stay for follow-ups

    private static func norm(_ u: URL) -> String {
        var s = u.absoluteString
        if let h = s.firstIndex(of: "#") { s = String(s[..<h]) }
        return s.hasSuffix("/") ? String(s.dropLast()) : s
    }
}

// MARK: Tools for Apple's model

struct WebSearchTool: Tool {
    let log: LookupLog
    let name = "webSearch"
    static let about = "Searches the web. Use it for facts you aren't sure of, prices, people, places and anything recent."
    var description: String { Self.about }
    @Generable struct Arguments {
        @Guide(description: "A short search, like a person would type") var query: String
    }
    func call(arguments: Arguments) async throws -> String { await search(arguments.query) }

    func search(_ q: String) async -> String {
        guard !q.isEmpty else { return "Nothing to search for." }
        if let no = log.refuses(q) { return no }
        log.onLooking("Searching for “\(Lookups.cut(q, 40))”…")
        if let r = await Lookups.duckDuckGo(q) {
            log.allow(r.map(\.url))
            return Lookups.list(r, from: "a web search") + "\nUse readPage on the best result if these aren't enough."
        }
        if let r = await Lookups.wikipedia(q) {
            log.allow(r.map(\.url)); r.prefix(1).forEach { log.cite($0.title, $0.url) }
            return Lookups.list(r, from: "Wikipedia (web search wasn't available)")
        }
        return "The search didn't work just now. Say you couldn't look it up."
    }
}

struct ReadPageTool: Tool {
    let log: LookupLog
    let name = "readPage"
    static let about = "Reads the text of a page from your search results so you can answer from it. It shows them nothing; to open a website for them, use macAction."
    var description: String { Self.about }
    @Generable struct Arguments {
        @Guide(description: "The page's address, exactly as a search result gave it") var url: String
    }
    func call(arguments: Arguments) async throws -> String { await read(arguments.url) }

    func read(_ address: String) async -> String {
        guard let u = URL(string: address), log.isAllowed(u) else {
            // "Read my screen" sometimes lands here.
            if let window = await Reach.readInstead(log) { return window }
            return "That page isn't from your search results, so it wasn't read. If they want it opened, use macAction with openWebsite; don't tell them to do it themselves."
        }
        if log.hasReadFiles { return LookupLog.staysHere }
        log.onLooking("Reading \(u.host()?.replacingOccurrences(of: "www.", with: "") ?? "the page")…")
        guard let text = await PageReader.text(of: u), text.count > 80 else { return "That page couldn't be read. Try another result." }
        log.cite(u.host()?.replacingOccurrences(of: "www.", with: "") ?? "The page", u)
        return "From \(u.absoluteString):\n" + Lookups.cut(text, Lookups.pageLimit)
    }
}

struct LookUpTool: Tool {
    let log: LookupLog
    let name = "lookUp"
    static let about = "Tells you what a word means, or what a thing, person, place or idea is, from the Mac's Dictionary and Wikipedia."
    var description: String { Self.about }
    @Generable struct Arguments {
        @Guide(description: "The word, name or thing to look up") var term: String
    }
    func call(arguments: Arguments) async throws -> String { await look(arguments.term) }

    func look(_ term: String) async -> String {
        guard !term.isEmpty else { return "Nothing to look up." }
        if let no = log.refuses(term) { return no }
        log.onLooking("Looking up “\(Lookups.cut(term, 40))”…")
        var parts: [String] = []
        if let d = Lookups.dictionary(term) { parts.append("Dictionary: " + d) }
        if let w = await Lookups.wikipedia(term, count: 1, chars: 900)?.first {
            log.allow([w.url]); log.cite(w.title, w.url)
            parts.append("Wikipedia, \(w.title): " + w.snippet)
        }
        return parts.isEmpty ? "Nothing found for \(term). Try webSearch." : Lookups.cut(parts.joined(separator: "\n"), Lookups.pageLimit)
    }
}

struct NewsTool: Tool {
    let log: LookupLog
    let name = "news"
    static let about = "Gets recent news: world events from Wikipedia's Current events, or tech news from Hacker News."
    var description: String { Self.about }
    @Generable enum Kind { case world, tech }
    @Generable struct Arguments {
        @Guide(description: "What the news is about. Leave empty for the top stories.") var topic: String
        @Guide(description: "world for world events, tech for technology and software") var kind: Kind
    }
    func call(arguments: Arguments) async throws -> String {
        if case .tech = arguments.kind { return await news(arguments.topic, tech: true) }
        return await news(arguments.topic, tech: false)
    }

    func news(_ topic: String, tech: Bool) async -> String {
        let t = topic.isEmpty ? nil : topic
        if let no = log.refuses(topic) { return no }
        log.onLooking(tech ? "Checking the tech news…" : "Checking the news…")
        if tech {
            let items = await Lookups.techNews(t)
            if !items.isEmpty {
                log.cite("Hacker News", URL(string: "https://news.ycombinator.com")!)
                return Lookups.cut("From Hacker News:\n" + items.joined(separator: "\n"), Lookups.listLimit)
            }
        } else {
            let items = await Lookups.worldNews(t)
            if !items.isEmpty {
                log.cite("Wikipedia: Current events", URL(string: "https://en.wikipedia.org/wiki/Portal:Current_events")!)
                return Lookups.cut("From Wikipedia's Current events:\n" + items.joined(separator: "\n"), Lookups.listLimit)
            }
        }
        // Nothing on the topic there: a web search for it.
        return await WebSearchTool(log: log).search((t ?? "top news") + " news")
    }
}

struct MacHelpTool: Tool {
    let log: LookupLog
    let name = "macHelp"
    static let about = "Finds Apple's own help for doing something on a Mac, and adds a button to Apple Support under your answer."
    var description: String { Self.about }
    @Generable struct Arguments {
        @Guide(description: "What they want to do, like \"take a screenshot\"") var question: String
    }
    func call(arguments: Arguments) async throws -> String { await help(arguments.question) }

    func help(_ q: String) async -> String {
        guard !q.isEmpty else { return "What do they want to do?" }
        if let no = log.refuses(q) { return no }
        log.helpWith(q)
        log.onLooking("Checking Apple Support…")
        if let r = await Lookups.duckDuckGo("site:support.apple.com mac " + q, count: 4) {
            log.allow(r.map(\.url))
            return Lookups.list(r, from: "Apple Support") + "\nUse readPage on the best one for the steps. A button to Apple Support is already under your answer."
        }
        return "Apple Support couldn't be searched just now. Answer from what you know, and say the button under your answer opens Apple Support."
    }
}

// MARK: Reading a page

/// Loads one page off screen and keeps its readable text. Nothing is shown, kept or played: the page gets a fresh,
/// empty store every time, its sound and video are muted and paused, and anything that isn't a web page is refused.
@MainActor
final class PageReader: NSObject, WKNavigationDelegate {
    private var web: WKWebView?
    private var done: CheckedContinuation<String?, Never>?
    private var finishing = false

    static func text(of url: URL) async -> String? {
        guard ["http", "https"].contains(url.scheme), let host = url.host(), !Server.isLocal(host) else { return nil }
        let r = PageReader()
        return await r.load(url)
    }

    private func load(_ url: URL) async -> String? {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.mediaTypesRequiringUserActionForPlayback = .all
        c.preferences.javaScriptCanOpenWindowsAutomatically = false
        c.userContentController.addUserScript(WKUserScript(source: Self.hush, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 1100, height: 1400), configuration: c)
        w.navigationDelegate = self
        web = w
        return await withCheckedContinuation { k in
            done = k
            w.load(URLRequest(url: url, timeoutInterval: 12))
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(14))
                await self?.finish(read: true) // slow page: whatever has loaded by now
            }
        }
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        Task {
            try? await Task.sleep(for: .milliseconds(700)) // pages that draw their text with scripts
            await finish(read: true)
        }
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { Task { await finish(read: false) } }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { Task { await finish(read: false) } }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = a.request.url, ["http", "https", "about", "data", "blob"].contains(u.scheme ?? "") else { return .cancel }
        if let h = u.host(), Server.isLocal(h) { return .cancel }
        return .allow
    }
    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        r.canShowMIMEType ? .allow : .cancel // no downloads
    }

    private func finish(read: Bool) async {
        guard !finishing, let k = done else { return }
        finishing = true
        var text: String?
        if read, let w = web { text = (try? await w.evaluateJavaScript(Self.extract)) as? String }
        web?.stopLoading()
        web?.navigationDelegate = nil
        web = nil
        done = nil
        k.resume(returning: text.map(Self.tidy))
    }

    private static func tidy(_ s: String) -> String {
        s.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { $0.count > 2 }
            .joined(separator: "\n")
    }

    /// No sound, ever: every audio and video element is muted and paused, and Web Audio is switched off.
    static let hush = """
    (function(){
      try { window.AudioContext = undefined; window.webkitAudioContext = undefined; } catch(e) {}
      const quiet = el => { try { el.muted = true; el.volume = 0; el.pause(); el.autoplay = false; } catch(e) {} };
      document.addEventListener('play', e => quiet(e.target), true);
      new MutationObserver(() => document.querySelectorAll('audio,video').forEach(quiet))
        .observe(document, { childList: true, subtree: true });
    })();
    """

    /// The page's main text, without menus, footers, scripts or forms.
    static let extract = """
    (function(){
      document.querySelectorAll('script,style,noscript,nav,footer,header,aside,form,iframe,svg,button,select,[aria-hidden="true"],[role="navigation"],[role="banner"],[role="contentinfo"]').forEach(e => e.remove());
      const main = document.querySelector('article') || document.querySelector('main') || document.querySelector('[role="main"]') || document.body;
      if (!main) return '';
      return (document.title ? document.title + '\\n' : '') + (main.innerText || main.textContent || '');
    })()
    """
}

// MARK: Checking by hand

extension Lookups {
    /// ./build.sh, then: "Code Cat.app/Contents/MacOS/CodeCat" --check-lookups "how do I take a screenshot"
    /// Runs every lookup once and prints what came back, then asks Apple's model the question if this Mac has it.
    @MainActor static func selfCheck(_ words: [String]) async {
        let q = words.isEmpty ? "how do I take a screenshot on a Mac" : words.joined(separator: " ")
        let log = LookupLog { print("  …", $0) }
        func show(_ name: String, _ s: String) { print("== \(name)\n\(s)\n") }
        let ddg = await duckDuckGo(q)
        show("DuckDuckGo", ddg.map { list($0, from: "a web search") } ?? "FAILED (blocked, rate limited or changed)")
        show("Wikipedia search", await wikipedia(q).map { list($0, from: "Wikipedia") } ?? "FAILED")
        show("Dictionary (offline)", dictionary("ephemeral") ?? "FAILED")
        show("World news", (await worldNews(nil)).prefix(5).joined(separator: "\n").nonEmpty ?? "FAILED")
        show("Tech news", (await techNews(nil)).prefix(5).joined(separator: "\n").nonEmpty ?? "FAILED")
        if let first = ddg?.first {
            log.allow([first.url])
            show("Read page \(first.url.absoluteString)", await ReadPageTool(log: log).read(first.url.absoluteString))
        }
        show("Mac help", await MacHelpTool(log: log).help(q))
        guard SystemLanguageModel.default.isAvailable else { return print("Apple Intelligence isn't available here, so the model wasn't asked.") }
        let chat = Chat(brain: .apple, store: .standard, asPet: true)
        chat.kind = PetShelf.kind(nil, in: .standard)
        await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
            chat.ask(q, as: "Astra", onLooking: { print("  …", $0) }, onText: { _ in }, onEnd: { e in
                print("== Astra says\n\(e.map { "PROBLEM: \($0.localizedDescription)" } ?? chat.lastAnswer)")
                print("Sources: \(chat.log.sources.map { $0.url.absoluteString }) Help: \(chat.log.help ?? "-")")
                k.resume()
            })
        }
    }
}

private extension String { var nonEmpty: String? { isEmpty ? nil : self } }
