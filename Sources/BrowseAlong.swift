import AppKit
import CoreServices
import WebKit

/// Browse along with you: while you're on a web page, she pulls out her phone now and then and browses the same site.
/// On YouTube, Netflix and other streaming sites she turns the phone sideways and watches a string toy swing.
/// It's off until it's turned on in Settings > Advanced. Then the Mac asks once per browser whether Code Cat may
/// control it, which here only means asking for the address of the page in front. Nothing on the page is read.
/// Streaming apps like Apple's TV app need no permission (macOS says which app is in front), so those work either way.
enum Browsers {
    struct Browser: Sendable { let id: String; let name: String; let script: String }

    /// Safari has no way to tell a private window apart.
    private static func safari(_ id: String) -> String {
        """
        tell application id "\(id)"
            if (count of windows) is 0 then return ""
            try
                return URL of current tab of front window
            end try
            return ""
        end tell
        """
    }

    /// Chrome, Edge and Brave share one dictionary. Incognito, InPrivate and private windows say "incognito", and are left alone.
    private static func chromium(_ id: String) -> String {
        """
        tell application id "\(id)"
            if (count of windows) is 0 then return ""
            try
                if mode of front window is "incognito" then return ""
                return URL of active tab of front window
            end try
            return ""
        end tell
        """
    }

    /// Arc's windows don't say whether they're private.
    private static func arc(_ id: String) -> String {
        """
        tell application id "\(id)"
            if (count of windows) is 0 then return ""
            try
                return URL of active tab of front window
            end try
            return ""
        end tell
        """
    }

    /// Firefox isn't here: it only gives the address with Accessibility.
    static let all: [Browser] = [
        Browser(id: "com.apple.Safari", name: "Safari", script: safari("com.apple.Safari")),
        Browser(id: "com.apple.SafariTechnologyPreview", name: "Safari Technology Preview", script: safari("com.apple.SafariTechnologyPreview")),
        Browser(id: "com.google.Chrome", name: "Chrome", script: chromium("com.google.Chrome")),
        Browser(id: "company.thebrowser.Browser", name: "Arc", script: arc("company.thebrowser.Browser")),
        Browser(id: "com.microsoft.edgemac", name: "Edge", script: chromium("com.microsoft.edgemac")),
        Browser(id: "com.brave.Browser", name: "Brave", script: chromium("com.brave.Browser")),
    ]
    static func browser(_ id: String) -> Browser? { all.first { $0.id == id } }

    /// Apps you watch things in. Being in front is enough, and macOS says which app is in front without asking.
    static let videoApps: Set<String> = ["com.apple.TV", "com.netflix.Netflix", "com.disney.disneyplus", "com.amazon.aiv.AIVApp",
                                         "com.wbd.hbomax", "com.hbo.hbonow", "com.hulu.plus", "com.peacocktv.peacock"]

    enum Answer: Sendable { case allowed, denied, notAsked, notRunning }

    /// Whether the Mac lets Code Cat ask this browser for its address. With `ask`, the Mac shows its question
    /// if it never has, and this waits for the answer, so never call it on the main thread.
    static func permission(_ id: String, ask: Bool) -> Answer {
        let target = NSAppleEventDescriptor(bundleIdentifier: id)
        guard let desc = target.aeDesc else { return .notRunning }
        // "get URL" is the core suite's Get Data event, so that's the one asked about.
        let s = AEDeterminePermissionToAutomateTarget(desc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), ask)
        switch Int(s) {
        case Int(noErr): return .allowed
        case Int(errAEEventNotPermitted): return .denied
        case Int(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .notRunning // the browser isn't open, or something else went wrong
        }
    }

    /// The address of the page in front, or nil. Off the main thread: the browser can take a moment.
    static func address(in b: Browser) -> String? {
        var problem: NSDictionary?
        guard let s = NSAppleScript(source: b.script)?.executeAndReturnError(&problem).stringValue, !s.isEmpty else { return nil }
        return s
    }

    enum Page: Equatable { case site(URL), video }

    /// What she shows for an address: a video, or the site's home page. Only the home page, never the page itself,
    /// so a one-time link (a password reset, a sign-in link) is never opened a second time. Nothing on your own
    /// network: that would make the Mac ask about Local Network.
    static func page(_ address: String) -> Page? {
        guard let u = URL(string: address), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let full = u.host?.lowercased(), u.user == nil, u.port == nil || u.port == 443 || u.port == 80 else { return nil }
        let host = full.hasPrefix("www.") ? String(full.dropFirst(4)) : full
        if isVideo(host: host, path: u.path.lowercased()) { return .video }
        guard isPublic(host) else { return nil }
        return URL(string: "https://\(full)/").map(Page.site)
    }

    /// Streaming sites, and the parts of their addresses that mean something is playing. No parts: any page but the first.
    static let streaming: [(host: String, paths: [String])] = [
        ("youtube.com", ["/watch", "/shorts/", "/live/", "/embed/"]), ("youtu.be", []),
        ("netflix.com", ["/watch/"]), ("hulu.com", ["/watch/"]), ("disneyplus.com", ["/video/", "/play/"]),
        ("max.com", ["/video/", "/play/"]), ("primevideo.com", ["/detail/", "/watch/"]), ("amazon.com", ["/gp/video/detail/", "/gp/video/watch/"]),
        ("tv.apple.com", ["/episode/", "/movie/", "/show/", "/sporting-event/"]), ("twitch.tv", []),
        ("peacocktv.com", ["/watch/"]), ("paramountplus.com", ["/watch/", "/live", "/video/"]),
    ]

    static func isVideo(host: String, path: String) -> Bool {
        streaming.contains { s in
            guard host == s.host || host.hasSuffix("." + s.host) else { return false }
            return s.paths.isEmpty ? path.count > 1 : s.paths.contains { path.contains($0) }
        }
    }

    static func isPublic(_ host: String) -> Bool {
        let local = ["localhost", ".local", ".localhost", ".internal", ".lan", ".home", ".arpa", ".test"]
        let ip = host.allSatisfy { $0.isNumber || $0 == "." } || host.contains(":")
        return host.contains(".") && !ip && !local.contains { host == $0 || ($0.hasPrefix(".") && host.hasSuffix($0)) }
    }
}

/// Takes a small picture of a page's mobile version, in a web view nobody sees. Signed out (nothing is kept between
/// pages), with sound and video held back until someone clicks, which nobody does.
@MainActor
final class PagePicture {
    private var web: WKWebView?
    private var window: NSWindow?
    private var job = UUID()
    private var waiting: ((CGImage?) -> Void)?
    static let size = CGSize(width: 390, height: 1100)
    static let mobile = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    /// `then` gets the picture, or nil. A newer request replaces one that hasn't finished, and that one gets nil.
    func take(_ url: URL, then: @escaping (CGImage?) -> Void) {
        let web = self.web ?? make()
        let id = UUID()
        job = id
        waiting?(nil)
        waiting = then
        web.load(URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 10))
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            var waited = 0.6
            while web.isLoading, waited < 12 { try? await Task.sleep(for: .seconds(0.5)); waited += 0.5 }
            try? await Task.sleep(for: .seconds(1.2)) // pictures and fonts that come in after the page says it's done
            guard self.job == id else { return }
            let c = WKSnapshotConfiguration()
            c.snapshotWidth = 160
            web.takeSnapshot(with: c) { image, _ in
                MainActor.assumeIsolated {
                    guard self.job == id else { return }
                    self.waiting = nil
                    web.loadHTMLString("", baseURL: nil) // stops the page, and anything it was doing
                    let picture = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    if picture == nil { record.notice("browse along: no picture of \(url.host ?? "", privacy: .public)") }
                    then(picture.flatMap { PhoneScreen.isBlank($0) ? nil : $0 })
                }
            }
        }
    }

    /// Lives in a window far off the screen, because a web view only draws inside a window.
    private func make() -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.mediaTypesRequiringUserActionForPlayback = .all
        c.allowsAirPlayForMediaPlayback = false
        let w = WKWebView(frame: CGRect(origin: .zero, size: Self.size), configuration: c)
        w.customUserAgent = Self.mobile
        let win = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: Self.size), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.ignoresMouseEvents = true
        win.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .stationary]
        win.title = "Code Cat phone"
        win.contentView = w
        win.orderFrontRegardless()
        web = w
        window = win
        return w
    }
}

/// Her phone with something on its glass: phone-blank.png, with a page or the string toy drawn in its screen.
enum PhoneScreen {
    // The glass in phone-blank.png, as shares of the picture from its bottom left. The phone's top is at the upper right.
    private static let bottomLeft = CGPoint(x: 0.0586, y: 0.280), bottomRight = CGPoint(x: 0.379, y: 0.0995), topLeft = CGPoint(x: 0.621, y: 0.957)
    private static let middle = CGPoint(x: 0.50, y: 0.528)
    /// How tall the glass is for its width.
    static let tallness: CGFloat = 2.2

    @MainActor static func blank() -> CGImage? {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard let u = Bundle.main.url(forResource: dark ? "phone-blank-dark" : "phone-blank", withExtension: "png"),
              let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// Maps a square of side 1 onto the glass, a little in from its edges so the rounded corners stay inside the frame.
    private static func glass(_ w: CGFloat, _ h: CGFloat) -> CGAffineTransform {
        let inset: CGFloat = 0.9
        let across = CGVector(dx: (bottomRight.x - bottomLeft.x) * inset, dy: (bottomRight.y - bottomLeft.y) * inset)
        let up = CGVector(dx: (topLeft.x - bottomLeft.x) * inset, dy: (topLeft.y - bottomLeft.y) * inset)
        let x = middle.x - (across.dx + up.dx) / 2, y = middle.y - (across.dy + up.dy) / 2
        return CGAffineTransform(a: across.dx * w, b: across.dy * h, c: up.dx * w, d: up.dy * h, tx: x * w, ty: y * h)
    }

    /// `content` fills the glass. Sideways, it's turned a quarter so its width runs the long way, like a video on a phone held sideways.
    static func phone(_ base: CGImage, showing content: CGImage, sideways: Bool) -> CGImage? {
        let w = CGFloat(base.width), h = CGFloat(base.height)
        guard let c = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        let upright = glass(w, h)
        c.saveGState()
        c.concatenate(sideways ? CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0).concatenating(upright) : upright)
        let r = CGRect(x: 0, y: 0, width: 1, height: 1)
        c.addPath(CGPath(roundedRect: r, cornerWidth: sideways ? 0.05 : 0.12, cornerHeight: sideways ? 0.12 : 0.05, transform: nil))
        c.clip()
        c.draw(content, in: r)
        c.restoreGState()
        // The camera's little pill, back on top.
        c.saveGState()
        c.concatenate(upright)
        c.addPath(CGPath(roundedRect: CGRect(x: 0.34, y: 0.925, width: 0.32, height: 0.036), cornerWidth: 0.15, cornerHeight: 0.017, transform: nil))
        c.setFillColor(CGColor(srgbRed: 0.12, green: 0.08, blue: 0.08, alpha: 1))
        c.fillPath()
        c.restoreGState()
        return c.makeImage()
    }

    /// True when a picture is all one color, as a page that didn't draw comes back.
    static func isBlank(_ i: CGImage) -> Bool {
        let n = 12
        var px = [UInt8](repeating: 0, count: n * n * 4)
        px.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var lo = 255, hi = 0
        for k in stride(from: 0, to: px.count, by: 4) { let v = (Int(px[k]) + Int(px[k + 1]) + Int(px[k + 2])) / 3; lo = min(lo, v); hi = max(hi, v) }
        return hi - lo < 10
    }

    /// A made-up phone page: the site's name on a colored bar, a picture, and lines of text. For the demo, and for
    /// a site whose own page didn't draw, so she always has something on her phone.
    @MainActor static func sketch(title: String) -> CGImage? {
        let W = 320, H = 900, w = CGFloat(W), h = CGFloat(H)
        guard let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let hue = CGFloat(abs(title.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 360 })) / 360
        let tint = NSColor(hue: hue, saturation: 0.55, brightness: 0.85, alpha: 1).cgColor
        let soft = NSColor(hue: hue, saturation: 0.25, brightness: 0.95, alpha: 1).cgColor
        c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.setFillColor(tint); c.fill(CGRect(x: 0, y: h - 110, width: w, height: 110))
        let g = NSGraphicsContext(cgContext: c, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 30, weight: .bold), .foregroundColor: NSColor.white])
            .draw(in: CGRect(x: 22, y: h - 92, width: w - 44, height: 40))
        NSGraphicsContext.restoreGraphicsState()
        c.setFillColor(soft); c.fill(CGRect(x: 18, y: h - 330, width: w - 36, height: 200))
        c.setFillColor(tint); c.fillEllipse(in: CGRect(x: w / 2 - 45, y: h - 275, width: 90, height: 90))
        c.setFillColor(CGColor(srgbRed: 0.78, green: 0.78, blue: 0.8, alpha: 1))
        var y = h - 380.0
        for i in 0..<28 {
            let long = i % 5 == 4 ? 0.55 : 0.9
            if i % 7 == 6 { y -= 22; continue }
            c.fill(CGRect(x: 18, y: y, width: (w - 36) * long, height: 12))
            y -= 26
        }
        return c.makeImage()
    }

    /// A screen's worth of a tall page picture, `scrolled` of the way down (0 to 1).
    static func screenful(of page: CGImage, scrolled: CGFloat) -> CGImage? {
        let w = CGFloat(page.width), see = min(CGFloat(page.height), (w * tallness).rounded())
        let top = ((CGFloat(page.height) - see) * max(0, min(1, scrolled))).rounded()
        return page.cropping(to: CGRect(x: 0, y: top, width: w, height: see))
    }

    /// A string toy swinging in front of a dark room, like a cat video. `n` frames that loop.
    static func stringToy(frames n: Int = 10) -> [CGImage] {
        let W = 440, H = 200
        return (0..<n).compactMap { i in
            guard let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let w = CGFloat(W), h = CGFloat(H), share = Double(i) / Double(n)
            // A dim room, lighter toward the middle.
            let room = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [CGColor(srgbRed: 0.24, green: 0.22, blue: 0.30, alpha: 1),
                                                                                              CGColor(srgbRed: 0.08, green: 0.07, blue: 0.11, alpha: 1)] as CFArray, locations: [0, 1])!
            c.drawRadialGradient(room, startCenter: CGPoint(x: w / 2, y: h * 0.55), startRadius: 0, endCenter: CGPoint(x: w / 2, y: h * 0.55), endRadius: w * 0.6, options: .drawsAfterEndLocation)
            // The floor.
            c.setFillColor(CGColor(srgbRed: 0.18, green: 0.14, blue: 0.13, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: w, height: h * 0.16))
            // The string, from a stick above the picture, swinging.
            let angle = 0.75 * sin(share * 2 * .pi)
            let pivot = CGPoint(x: w / 2, y: h + 4), length = h * 0.68
            let end = CGPoint(x: pivot.x + length * sin(angle), y: pivot.y - length * cos(angle))
            let bend = CGPoint(x: (pivot.x + end.x) / 2 - CGFloat(angle) * 18, y: (pivot.y + end.y) / 2)
            c.setStrokeColor(CGColor(srgbRed: 0.93, green: 0.90, blue: 0.84, alpha: 1))
            c.setLineWidth(2.5)
            c.setLineCap(.round)
            c.move(to: pivot)
            c.addQuadCurve(to: end, control: bend)
            c.strokePath()
            // Two feathers trailing behind, then the pompom.
            let behind = CGFloat(-cos(share * 2 * .pi)) // which way it's moving
            for (k, tint) in [(1.0, CGColor(srgbRed: 0.40, green: 0.78, blue: 0.86, alpha: 1)), (-1.0, CGColor(srgbRed: 0.98, green: 0.80, blue: 0.30, alpha: 1))] {
                c.saveGState()
                c.translateBy(x: end.x, y: end.y)
                c.rotate(by: CGFloat(angle) + .pi / 2 + CGFloat(k) * 0.35 + behind * 0.25)
                c.setFillColor(tint)
                c.fillEllipse(in: CGRect(x: 4, y: -5, width: 34, height: 10))
                c.restoreGState()
            }
            c.setFillColor(CGColor(srgbRed: 0.98, green: 0.42, blue: 0.345, alpha: 1))
            c.fillEllipse(in: CGRect(x: end.x - 15, y: end.y - 15, width: 30, height: 30))
            c.setFillColor(CGColor(srgbRed: 1, green: 0.66, blue: 0.58, alpha: 1))
            c.fillEllipse(in: CGRect(x: end.x - 9, y: end.y - 2, width: 10, height: 10))
            // A video's progress bar.
            c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.3))
            c.fill(CGRect(x: 14, y: 10, width: w - 28, height: 4))
            c.setFillColor(CGColor(srgbRed: 0.95, green: 0.25, blue: 0.25, alpha: 1))
            c.fill(CGRect(x: 14, y: 10, width: (w - 28) * CGFloat(0.35 + 0.04 * share), height: 4))
            return c.makeImage()
        }
    }
}

/// What she's doing with her phone between ticks.
@MainActor
final class Browsing {
    let layer = CALayer()
    let picture = PagePicture()
    var startedAt = 0.0
    var nextLook = 0.0           // when to ask the browser again
    var restUntil = 0.0          // between times she picks up her phone
    var until = 0.0              // when she puts it down
    var demoUntil = 0.0
    var wasDemo = false
    var busy = false { didSet { if busy { busySince = ProcessInfo.processInfo.systemUptime } } } // a question to a browser, or a picture, is on its way
    var busySince = 0.0
    var address = "", addressSince = 0.0  // the page in front, and since when
    var shownAddresses: [String] = []     // pages she's already browsed along with
    var frontID = "", frontSince = 0.0
    var lastHost: String?, lastShown = -1000.0
    var pictures: [String: CGImage] = [:] // by site, so going back to one doesn't load it again
    var isUp: Bool { layer.superlayer != nil && !layer.isHidden }
    nonisolated static let queue = DispatchQueue(label: "local.codecat.browse")
}

enum PhoneShows { case site(CGImage), video }

extension Pet {
    /// Nothing she's busy with, and you're around.
    private var mayBrowse: Bool {
        !hidden && home == nil && !dozing && !carried && run == nil && bar.mode != .compose && !welcome.isOpen && secondsAway() < 120
            && (phoneFor == nil || phone.isHidden) // a call or music has the phone
    }

    /// Every tick. Cheap unless a browser or a streaming app is in front.
    func updateBrowsing(_ t: Double) {
        guard testClock == nil else { return } // the self-check's pretend clock
        let b = browsing
        if b.startedAt == 0 { b.startedAt = t }
        let front = frontApp()
        if front != b.frontID { b.frontID = front; b.frontSince = t }
        if b.isUp {
            let stillThere = t < b.demoUntil || Browsers.browser(front) != nil || Browsers.videoApps.contains(front)
            if t > b.until || !mayBrowse || !stillThere { putPhoneAway() } else { placeBrowsePhone(); lookAtPhone(t) }
            return
        }
        offerBrowsing(front, t)
        if b.busy, ProcessInfo.processInfo.systemUptime - b.busySince > 40 { b.busy = false } // an answer that never came
        guard t >= b.nextLook, t >= b.restUntil, !b.busy, mayBrowse else { return }
        b.nextLook = t + 5 // asks the browser at most every few seconds, and only while it's in front
        if Browsers.videoApps.contains(front) { if t - b.frontSince > 5 { showBrowsePhone(.video) }; return }
        guard Advanced.isOn(.browse, store), let browser = Browsers.browser(front) else { return }
        b.busy = true
        noteBrowserAsked(browser.id)
        Task { [weak self] in
            let (answer, address) = await withCheckedContinuation { (done: CheckedContinuation<(Browsers.Answer, String?), Never>) in
                Browsing.queue.async {
                    // Not asked yet: asking for the address is what makes the Mac show its question, once.
                    let answer = Browsers.permission(browser.id, ask: false)
                    done.resume(returning: (answer, answer == .allowed || answer == .notAsked ? Browsers.address(in: browser) : nil))
                }
            }
            self?.browsed(browser, answer, address)
        }
    }

    private func noteBrowserAsked(_ id: String) {
        store.set(Array(Set((store.stringArray(forKey: "browseAsked") ?? []) + [id])), forKey: "browseAsked")
    }

    private func browsed(_ browser: Browsers.Browser, _ answer: Browsers.Answer, _ address: String?) {
        let b = browsing
        b.busy = false
        if answer == .denied {
            record.notice("browse along: \(browser.name, privacy: .public) said no in Privacy & Security > Automation")
            b.nextLook = now + 60
            return
        }
        guard let address, !address.isEmpty else { return } // no window, a private one, or a page that isn't a web page
        // She waits until you've stayed on a page for a little while, then browses along once for that page.
        if address != b.address { b.address = address; b.addressSince = now }
        guard now - b.addressSince >= 20, !b.shownAddresses.contains(address) else { return }
        guard let page = Browsers.page(address), frontApp() == browser.id, mayBrowse else { return }
        b.shownAddresses = Array((b.shownAddresses + [address]).suffix(50))
        switch page {
        case .video: showBrowsePhone(.video)
        case .site(let url):
            let host = url.host ?? ""
            if let p = b.pictures[host] { return showBrowsePhone(.site(p), host: host) }
            b.busy = true
            b.picture.take(url) { [weak self] p in
                guard let self else { return }
                let b = self.browsing
                b.busy = false
                // A site that didn't draw still gets a page on her phone, with its name.
                guard let shown = p ?? PhoneScreen.sketch(title: host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) else { return }
                if let p { // only real pictures are kept, so a site that didn't draw gets another try next time
                    if b.pictures.count >= 20 { b.pictures.removeAll() }
                    b.pictures[host] = p
                }
                guard self.mayBrowse, self.frontApp() == browser.id else { return }
                self.showBrowsePhone(.site(shown), host: host)
            }
        }
    }

    /// The phone at her feet, with the page scrolling slowly, or turned sideways for a video. `seconds` is for demos.
    func showBrowsePhone(_ s: PhoneShows, host: String? = nil, for seconds: Double? = nil) {
        guard let base = PhoneScreen.blank() else { return }
        let b = browsing
        let sideways: Bool, art: [CGImage]
        switch s {
        case .video:
            sideways = true
            art = PhoneScreen.stringToy().compactMap { PhoneScreen.phone(base, showing: $0, sideways: true) }
        case .site(let p):
            sideways = false
            art = stride(from: 0.0, through: 1.0, by: 0.25).compactMap { PhoneScreen.screenful(of: p, scrolled: $0) }.compactMap { PhoneScreen.phone(base, showing: $0, sideways: false) }
        }
        guard let first = art.first else { return }
        if let host { b.lastHost = host; b.lastShown = now }
        if b.layer.superlayer == nil {
            cat.layer?.addSublayer(b.layer)
            b.layer.shadowColor = .black
            b.layer.shadowOpacity = 0.3
            b.layer.minificationFilter = .trilinear
        }
        b.layer.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        b.layer.contents = first
        b.layer.isHidden = false
        placeBrowsePhone()
        CATransaction.commit()
        b.wasDemo = seconds != nil
        b.until = now + (seconds ?? Double.random(in: 20...40))
        guard !isCalm else { return } // Reduce Motion or Low Power Mode: it just lies there
        let pop = CASpringAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.1; pop.toValue = 1; pop.damping = 11; pop.stiffness = 190; pop.duration = pop.settlingDuration
        b.layer.add(pop, forKey: "pop")
        if sideways { // she turns it on its side
            let turn = CASpringAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = -1.2; turn.toValue = 0; turn.damping = 9; turn.stiffness = 120; turn.duration = turn.settlingDuration
            b.layer.add(turn, forKey: "turn")
        }
        guard art.count > 1 else { return }
        let move = CAKeyframeAnimation(keyPath: "contents")
        move.values = art
        move.calculationMode = .discrete
        move.duration = sideways ? 1.1 : Double(art.count) * 2.4 // a video swings, a page scrolls slowly
        move.autoreverses = !sideways
        move.repeatCount = .infinity
        move.isRemovedOnCompletion = false
        b.layer.add(move, forKey: "move")
    }

    func putPhoneAway() {
        let b = browsing
        b.layer.removeAllAnimations()
        b.layer.isHidden = true
        b.layer.contents = nil
        b.demoUntil = 0
        b.restUntil = now + (b.wasDemo ? 10 : 180) // a few minutes between times
        b.wasDemo = false
    }

    /// Where the call phone goes: on the floor by her paws, to her right, or her left when there's no room.
    private func placeBrowsePhone() {
        guard let art = browsing.layer.contents else { return }
        let image = art as! CGImage // only ever set to one
        let w = catSize.width * 0.4, h = w * CGFloat(image.height) / CGFloat(image.width), right = feet.x + catSize.width * 0.5 < screenArea.maxX
        let l = browsing.layer
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.bounds.size = CGSize(width: w, height: h)
        l.position = CGPoint(x: catSize.width * (right ? 0.8 : 0.2), y: h / 2 - 3)
        l.shadowRadius = 1.5 * scale
        l.shadowOffset = CGSize(width: 0, height: -1.5 * scale)
        CATransaction.commit()
    }

    /// Mostly looking down at it, now and then up at you.
    private func lookAtPhone(_ t: Double) {
        guard sprites.hasGaze, Int(t / 3) % 4 != 3 else { return }
        let p = browsing.layer.position, f = cat.frame
        watch = (CGPoint(x: panel.frame.minX + f.minX + p.x, y: panel.frame.minY + f.minY + p.y), t + 0.5)
    }

    /// Once, when a browser she can work with comes to the front and the switch is off: she offers. Either answer is final,
    /// and the switch stays in Settings > Advanced.
    private func offerBrowsing(_ front: String, _ t: Double) {
        guard !Advanced.isOn(.browse, store), !store.bool(forKey: "browseOffered"), let browser = Browsers.browser(front),
              t - browsing.frontSince > 8, t - browsing.startedAt > 60, testClock == nil, mayBrowse, !bubble.isOpen, !thought.isOpen,
              phoneFor == nil, secondsAway() < 30 else { return }
        store.set(true, forKey: "browseOffered")
        say("Ooh, \(browser.name)! If you let me see which site you're on, I'll browse it on my phone too, and watch videos with you. Your Mac will ask you once.",
            offers: [.init(title: "Sure!") { [weak self] in self?.turnOn(.browse) }, .init(title: "Not now") {}])
    }

    /// Right after the switch goes on: the Mac's question for the browser in front, or else one that's open.
    /// Others are asked about the first time they come to the front.
    func askBrowser() {
        let open = Browsers.all.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.id).isEmpty }
        guard let b = Browsers.browser(frontApp()) ?? open.first else { return }
        noteBrowserAsked(b.id)
        browsing.nextLook = 0
        Browsing.queue.async { _ = Browsers.permission(b.id, ask: true) }
    }

    /// The Demo buttons in Settings > Advanced: google.com on her phone, or the string toy. No permission needed, and no open browser.
    func demoBrowse(video: Bool) {
        let b = browsing
        b.demoUntil = now + 12
        if video { return showBrowsePhone(.video, for: 12) }
        let page = URL(string: "https://www.google.com/")!, key = "demo"
        if let p = b.pictures[key] { return showBrowsePhone(.site(p), for: 12) }
        // A made-up page right away, then the real one if it comes while she's still looking.
        if let s = PhoneScreen.sketch(title: "google.com") { showBrowsePhone(.site(s), for: 12) }
        b.picture.take(page) { [weak self] p in
            guard let self, let p else { return }
            self.browsing.pictures[key] = p
            guard self.browsing.isUp, self.now < self.browsing.demoUntil else { return }
            self.showBrowsePhone(.site(p), for: max(4, self.browsing.demoUntil - self.now))
        }
    }
}

extension Pet {
    /// Part of `--check`: which addresses count as what, and her phone's art, saved as browse-*.png in `dir` to look at.
    func checkBrowsing(into dir: String) {
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
        func save(_ i: CGImage?, _ name: String) {
            guard let i, let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { return }
            try? d.write(to: URL(filePath: dir).appending(path: name))
        }
        expect("a YouTube video is a video", Browsers.page("https://www.youtube.com/watch?v=abc") == .video)
        expect("so are Netflix, Twitch and Apple TV", ["https://www.netflix.com/watch/123", "https://www.twitch.tv/somebody", "https://tv.apple.com/us/episode/x/umc.1"]
            .allSatisfy { Browsers.page($0) == .video })
        expect("YouTube's front page is a page", Browsers.page("https://www.youtube.com/") == .site(URL(string: "https://www.youtube.com/")!))
        expect("a page shows its site's home page, never the page itself", Browsers.page("https://example.com/reset?token=abc#x") == .site(URL(string: "https://example.com/")!))
        expect("nothing on your own network or off the web", ["http://localhost:3000/", "http://192.168.1.4/", "http://printer.local/", "file:///Users/x/a.html",
                                                            "about:blank", "https://user@example.com/"].allSatisfy { Browsers.page($0) == nil })
        expect("Firefox is never asked", Browsers.browser("org.mozilla.firefox") == nil)
        guard let base = PhoneScreen.blank() else { return expect("her phone's art loads", false) }
        let toy = PhoneScreen.stringToy()
        let looks = Set(toy.compactMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) })
        expect("the string toy swings", toy.count == 10 && looks.count > 5)
        for (i, f) in toy.prefix(3).enumerated() { save(PhoneScreen.phone(base, showing: f, sideways: true), "browse-video-\(i).png") }
        // A pretend page: colored bands, so scrolling shows.
        let page = CGContext(data: nil, width: 320, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue).flatMap { c -> CGImage? in
            for i in 0..<12 {
                c.setFillColor(CGColor(srgbRed: Double(i) / 12, green: 0.6, blue: 1 - Double(i) / 12, alpha: 1))
                c.fill(CGRect(x: 0, y: i * 100, width: 320, height: 100))
            }
            return c.makeImage()
        }
        let top = page.flatMap { PhoneScreen.screenful(of: $0, scrolled: 0) }, bottom = page.flatMap { PhoneScreen.screenful(of: $0, scrolled: 1) }
        expect("a page scrolls on her phone", top != nil && bottom != nil && top?.height == bottom?.height && top?.height == 704)
        let shown = top.flatMap { PhoneScreen.phone(base, showing: $0, sideways: false) }
        save(shown, "browse-page.png")
        expect("her phone keeps its size", shown?.width == base.width && shown?.height == base.height)
    }
}
