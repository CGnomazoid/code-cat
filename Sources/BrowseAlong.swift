import AppKit
import CoreServices
import Metal
import QuartzCore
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

/// Try the bundled renderer first. Only a public homepage goes on the command
/// line. PNG bytes stay in memory, and no browser process needs to stay up to scroll.
@MainActor
final class PagePicture {
    private let fallback = WebKitPicture()
    private var process: Process?
    private var waiting: ((CGImage?) -> Void)?
    private let executable: URL?
    private(set) var renderer = ""

    init(executable: URL? = Bundle.main.bundleURL.appending(path: "Contents/Helpers/blood-browser")) {
        self.executable = executable
    }

    func cancel() {
        if let process, process.isRunning { process.terminate() }
        process = nil
        let done = waiting
        waiting = nil
        fallback.cancel()
        done?(nil)
    }

    func take(_ url: URL, then: @escaping (CGImage?) -> Void) {
        cancel()
        guard Browsers.page(url.absoluteString) == .site(url) else { return then(nil) }
        guard let executable, FileManager.default.isExecutableFile(atPath: executable.path) else {
            return useWebKit(url, then: then)
        }
        let task = Process(), output = Pipe()
        task.executableURL = executable
        task.arguments = ["screenshot", "--viewport", "390x1100", "--scale", "0.52",
                          "--user-agent", WebKitPicture.mobile, "--no-js", "--block-private-networks", "--block", "media",
                          "--timeout-ms", "4000", "-o", "-", url.absoluteString]
        task.environment = ["HOME": URL.homeDirectory.path, "PATH": "/usr/bin:/bin", "BLOOD_BROWSER_NO_UPDATE_NOTIFIER": "1"]
        task.standardInput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.standardOutput = output
        do { try task.run() } catch { return useWebKit(url, then: then) }
        process = task
        waiting = then
        // Also bound a stalled helper that ignores its own timeout.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.process === task else { return }
            if task.isRunning { task.terminate() }
            self.process = nil
            self.waiting = nil
            self.useWebKit(url, then: then)
        }
        DispatchQueue.global(qos: .utility).async {
            // Drain the pipe before waiting: a screenshot can exceed the pipe buffer.
            let data = try? output.fileHandleForReading.readToEnd()
            task.waitUntilExit()
            let image = data.flatMap { CGDataProvider(data: $0 as CFData) }.flatMap {
                CGImage(pngDataProviderSource: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            }
            DispatchQueue.main.async {
                guard self.process === task else { return }
                self.process = nil
                self.waiting = nil
                guard task.terminationStatus == 0, let image, !PhoneScreen.isBlank(image) else {
                    return self.useWebKit(url, then: then)
                }
                self.renderer = "Blood Browser"
                then(image)
            }
        }
    }

    private func useWebKit(_ url: URL, then: @escaping (CGImage?) -> Void) {
        renderer = "WebKit"
        fallback.take(url, then: then)
    }
}

/// Takes a small picture of a page's mobile version, in a web view nobody sees. Signed out (nothing is kept between
/// pages), with sound and video held back until someone clicks, which nobody does.
@MainActor
final class WebKitPicture {
    private var web: WKWebView?
    private var window: NSWindow?
    private var job = UUID()
    private var waiting: ((CGImage?) -> Void)?
    static let size = CGSize(width: 390, height: 1100)
    static let mobile = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    func cancel() {
        guard let done = waiting else { return }
        job = UUID()
        waiting = nil
        web?.stopLoading()
        web?.loadHTMLString("", baseURL: nil)
        window?.orderOut(nil)
        done(nil)
    }

    /// `then` gets the picture, or nil. A newer request replaces one that hasn't finished, and that one gets nil.
    func take(_ url: URL, then: @escaping (CGImage?) -> Void) {
        let web = self.web ?? make()
        show()
        let id = UUID()
        job = id
        waiting?(nil)
        waiting = then
        web.load(URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 10))
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            var waited = 0.6
            while self.job == id, web.isLoading, waited < 12 { try? await Task.sleep(for: .seconds(0.5)); waited += 0.5 }
            try? await Task.sleep(for: .seconds(1.2)) // pictures and fonts that come in after the page says it's done
            guard self.job == id else { return }
            let c = WKSnapshotConfiguration()
            c.snapshotWidth = 200
            web.takeSnapshot(with: c) { image, _ in
                MainActor.assumeIsolated {
                    guard self.job == id else { return }
                    self.waiting = nil
                    web.loadHTMLString("", baseURL: nil) // stops the page, and anything it was doing
                    self.window?.orderOut(nil)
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
        let win = OffScreenWindow(contentRect: CGRect(origin: Self.parking, size: Self.size), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.ignoresMouseEvents = true
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .stationary]
        win.title = "Code Cat phone"
        win.contentView = w
        // When a display comes or goes, macOS pulls windows that are off every screen back onto one. This one is 390 by 1100
        // and white with nothing loaded, so it showed as a tall white bar down the left of the screen. Send it back off.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.park() }
        }
        web = w
        window = win
        return w
    }

    /// Far past every screen there is now. Fixed numbers could one day land on a big arrangement of displays.
    private static var parking: CGPoint {
        let all = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        return all.isNull ? CGPoint(x: -20_000, y: -20_000) : CGPoint(x: all.minX - size.width - 10_000, y: all.minY - size.height - 10_000)
    }

    /// Off the screen, and out of the window list unless a picture is being taken, so even if macOS moves it, nobody sees it.
    private func park() {
        guard let window else { return }
        window.setFrameOrigin(Self.parking)
        if waiting == nil { window.orderOut(nil) }
    }

    private func show() {
        guard let window else { return }
        window.setFrameOrigin(Self.parking)
        window.orderFrontRegardless()
    }
}

/// Keeps the frame it's given. A normal window gets nudged back onto a screen.
private final class OffScreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// What goes on her phone: the phone itself (phone-blank.png), the shape of its glass, and the pages and the string toy shown on it.
enum PhoneScreen {
    // The glass in phone-blank.png, as shares of the picture from its bottom left: where its four straight edges would meet
    // without the rounded corners. The far end is narrower, so it isn't a parallelogram. The phone's top is at the upper right.
    static let topLeft = CGPoint(x: 0.6044, y: 0.9751), topRight = CGPoint(x: 0.9804, y: 0.8402)
    static let bottomLeft = CGPoint(x: 0.0150, y: 0.2309), bottomRight = CGPoint(x: 0.4344, y: 0.0706)
    /// How tall the glass is for its width.
    static let tallness: CGFloat = 2.2

    @MainActor static func blank() -> CGImage? {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard let u = Bundle.main.url(forResource: dark ? "phone-blank-dark" : "phone-blank", withExtension: "png"),
              let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// White where the glass is, clear everywhere else, soft at the edge. Read off the drawing itself, so what's on the phone
    /// meets the frame exactly, rounded corners, camera pill and all. The dark phone has the same shape.
    @MainActor static let glass: CGImage? = {
        guard let u = Bundle.main.url(forResource: "phone-blank", withExtension: "png"), let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let art = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = art.width, h = art.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(art, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        func light(_ i: Int) -> Int { (Int(px[i * 4]) + Int(px[i * 4 + 1]) + Int(px[i * 4 + 2])) / 3 }
        // Spreads out from the middle and stops at the dark frame, so the light metal edge outside it isn't included.
        let frame = 60, full = 225
        var mask = [UInt8](repeating: 0, count: w * h), todo = [h / 2 * w + w / 2]
        while let i = todo.popLast() {
            guard mask[i] == 0 else { continue }
            let l = light(i)
            guard l > frame else { continue }
            mask[i] = UInt8(max(1, min(255, (l - frame) * 255 / (full - frame))))
            guard l > 140 else { continue } // the soft edge: part of the glass, but not a way through
            let x = i % w
            if x > 0 { todo.append(i - 1) }
            if x < w - 1 { todo.append(i + 1) }
            if i >= w { todo.append(i - w) }
            if i < w * (h - 1) { todo.append(i + w) }
        }
        for i in 0..<w * h { for k in 0..<4 { px[i * 4 + k] = mask[i] } } // a layer's mask goes by how see-through it is
        return px.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }()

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

    /// How much of a tall page picture fits on the glass at once, as a share of its height.
    static func screenful(of page: CGImage) -> CGFloat {
        min(1, CGFloat(page.width) * tallness / CGFloat(page.height))
    }

    /// A string toy swinging in front of a dark room, like a cat video. `n` frames that loop. Drawing them all takes a while, so
    /// not on the main thread. `first` is the one it starts on.
    static func stringToy(frames n: Int) -> [CGImage] { (0..<n).compactMap { toy(Double($0) / Double(n)) } }
    static let first = toy(0)

    private static func toy(_ share: Double) -> CGImage? {
        let W = 440, H = 200
        guard let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let w = CGFloat(W), h = CGFloat(H)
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

/// Her phone as layers: the phone, and over it what's on the glass, laid down at the phone's angle and cut to the glass's shape.
/// Scrolling and the video run on the graphics chip, so they stay smooth whatever she's doing, and nothing is drawn while they move.
@MainActor
final class Handset {
    let layer = CALayer()
    private let phone = CALayer(), glass = CALayer(), cutout = CALayer(), page = CALayer()
    private var sideways = false, shape: CGFloat = 1, fitted: (width: CGFloat, scale: CGFloat)?

    init() {
        phone.shadowColor = .black
        phone.shadowOpacity = 0.3
        phone.minificationFilter = .trilinear
        page.minificationFilter = .trilinear
        page.anchorPoint = .zero
        page.bounds.size = CGSize(width: 100, height: 100) // any size: `fit` stretches it over the glass
        glass.mask = cutout
        glass.addSublayer(page)
        layer.addSublayer(phone)
        layer.addSublayer(glass)
    }

    /// Puts a picture on the glass, standing still. A page shows its top; a video is turned a quarter so its width runs the long way.
    func show(_ content: CGImage, on base: CGImage, sideways: Bool) {
        page.removeAllAnimations()
        phone.contents = base
        cutout.contents = PhoneScreen.glass
        page.contents = content
        page.contentsRect = sideways ? CGRect(x: 0, y: 0, width: 1, height: 1) : Self.window(content, scrolled: 0)
        shape = CGFloat(base.height) / CGFloat(base.width)
        self.sideways = sideways
        fitted = nil
    }

    func clear() {
        layer.removeAllAnimations()
        page.removeAllAnimations()
        page.contents = nil
    }

    /// The part of a tall page that's on the glass, `scrolled` of the way down (0 to 1). Measured from the bottom.
    private static func window(_ content: CGImage, scrolled: CGFloat) -> CGRect {
        let see = PhoneScreen.screenful(of: content)
        return CGRect(x: 0, y: (1 - see) * (1 - scrolled), width: 1, height: see)
    }

    static let steps = 4, step = 2.4, glide = 0.7

    /// Down the page and back up like someone reading: a flick of the paw, a pause, another flick.
    func scroll(_ content: CGImage) {
        guard PhoneScreen.screenful(of: content) < 1 else { return }
        let stops = Array(0...Self.steps) + (0..<Self.steps).reversed(), total = Double(stops.count - 1) * Self.step
        var values: [CGRect] = [], times: [NSNumber] = []
        for (i, s) in stops.enumerated() {
            let at = Self.window(content, scrolled: CGFloat(s) / CGFloat(Self.steps))
            values.append(at); times.append(NSNumber(value: Double(i) * Self.step / total)) // gets there
            if i < stops.count - 1 { values.append(at); times.append(NSNumber(value: (Double(i + 1) * Self.step - Self.glide) / total)) } // stays a moment
        }
        let a = CAKeyframeAnimation(keyPath: "contentsRect")
        a.values = values
        a.keyTimes = times
        a.timingFunctions = (1..<values.count).map { _ in CAMediaTimingFunction(name: .easeInEaseOut) }
        a.duration = total
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        run(a)
    }

    nonisolated static let loop = 1.1, frames = 33 // thirty a second

    /// A video that loops, from its frames.
    func play(_ frames: [CGImage]) {
        let a = CAKeyframeAnimation(keyPath: "contents")
        a.values = frames
        a.calculationMode = .discrete
        a.duration = Self.loop
        run(a)
    }

    private func run(_ a: CAAnimation) {
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        page.add(a, forKey: "move")
    }

    /// How big she holds it. Only does something when that changes, so it can be called every tick.
    func fit(width w: CGFloat, scale: CGFloat) {
        guard fitted?.width != w || fitted?.scale != scale else { return }
        fitted = (w, scale)
        let size = CGSize(width: w, height: w * shape), all = CGRect(origin: .zero, size: size)
        layer.bounds.size = size
        for l in [phone, glass, cutout] { l.frame = all }
        phone.shadowRadius = 1.5 * scale
        phone.shadowOffset = CGSize(width: 0, height: -1.5 * scale)
        let s = [PhoneScreen.bottomLeft, PhoneScreen.bottomRight, PhoneScreen.topRight, PhoneScreen.topLeft].map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        // Where the picture's bottom left, bottom right, top right and top left go.
        page.position = .zero
        page.transform = Self.lay(page.bounds.size, onto: sideways ? [s[1], s[2], s[3], s[0]] : s)
    }

    /// The tilt that puts a flat picture's corners (bottom left, bottom right, top right, top left) on four points.
    static func lay(_ size: CGSize, onto q: [CGPoint]) -> CATransform3D {
        let ax = q[1].x - q[2].x, ay = q[1].y - q[2].y, bx = q[3].x - q[2].x, by = q[3].y - q[2].y
        let sx = q[0].x - q[1].x + q[2].x - q[3].x, sy = q[0].y - q[1].y + q[2].y - q[3].y, d = ax * by - bx * ay
        let g = (sx * by - bx * sy) / d, h = (ax * sy - sx * ay) / d
        var t = CATransform3DIdentity
        t.m11 = (q[1].x - q[0].x + g * q[1].x) / size.width; t.m12 = (q[1].y - q[0].y + g * q[1].y) / size.width; t.m14 = g / size.width
        t.m21 = (q[3].x - q[0].x + h * q[3].x) / size.height; t.m22 = (q[3].y - q[0].y + h * q[3].y) / size.height; t.m24 = h / size.height
        t.m41 = q[0].x; t.m42 = q[0].y
        return t
    }
}

/// What she's doing with her phone between ticks.
@MainActor
final class Browsing {
    let handset = Handset()
    var layer: CALayer { handset.layer }
    var showing = 0              // goes up each time something else goes on her phone
    let picture = PagePicture()
    var startedAt = 0.0
    var nextLook = 0.0           // when to ask the browser again
    var restUntil = 0.0          // a short break after she puts it down
    var until = 0.0              // when she puts it down
    var upSince = 0.0
    var demoUntil = 0.0
    var wasDemo = false
    var busy = false { didSet { if busy { busySince = ProcessInfo.processInfo.systemUptime } } } // a question to a browser is on its way
    var busySince = 0.0
    var inFront = "", inFrontSince = 0.0  // the site or video in front, and since when
    var shown = "", putDown = -1000.0     // what she last had on her phone, and when she put it down
    var frontID = "", frontSince = 0.0
    var pretend: (() -> String)?          // self-check only: the address, instead of asking a browser
    /// How long you stay before she joins in, how long she rests after, and how long before the same site again.
    static let settle = 4.0, rest = 20.0, again = 180.0
    var pictures: [String: CGImage] = [:] // by site, so going back to one doesn't load it again
    var isUp: Bool { layer.superlayer != nil && !layer.isHidden }
    nonisolated static let queue = DispatchQueue(label: "local.codecat.browse")
}

enum PhoneShows { case site(CGImage), video }

extension Pet {
    /// Nothing she's busy with, and you're around. Asleep is fine: she wakes up for it.
    private func mayBrowse(video: Bool = false) -> Bool {
        !hidden && home == nil && !carried && run == nil && bar.mode != .compose && !welcome.isOpen
            && secondsAway() < (video ? 300 : 120) // nobody touches the mouse during a video
            && (phoneFor == nil || phone.isHidden) // a call or music has the phone
    }

    /// Every tick. Cheap unless a browser or a streaming app is in front.
    func updateBrowsing(_ t: Double) {
        let b = browsing
        guard testClock == nil || b.pretend != nil else { return } // the self-check's pretend clock
        if b.startedAt == 0 { b.startedAt = t }
        let front = frontApp(), watching = Browsers.videoApps.contains(front)
        if front != b.frontID { b.frontID = front; b.frontSince = t; b.inFront = "" }
        if b.isUp {
            let demo = t < b.demoUntil
            if t > b.until || !mayBrowse(video: demo || b.shown.hasPrefix("video ")) || !(demo || watching || Browsers.browser(front) != nil) { return putPhoneAway() }
            placeBrowsePhone()
            lookAtPhone(t)
            if b.wasDemo { return } // otherwise she keeps up when you go to another site
        } else { offerBrowsing(front, t) }
        if b.busy, ProcessInfo.processInfo.systemUptime - b.busySince > 40 { b.busy = false } // an answer that never came
        guard t >= b.nextLook, t >= b.restUntil, !b.busy, mayBrowse(video: true) else { return }
        b.nextLook = t + 2 // asks the browser at most every couple of seconds, and only while it's in front
        if watching { return noticed(.video, "video \(front)") }
        guard Advanced.isOn(.browse, store), let browser = Browsers.browser(front) else { return }
        if let pretend = b.pretend { return browsed(browser, .allowed, pretend()) }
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
        // No window, a private one, or not a web page (a new tab, say): nothing to join in on.
        guard let address, let page = Browsers.page(address), frontApp() == browser.id else { b.inFront = ""; return }
        let host = URL(string: address)?.host?.lowercased() ?? ""
        noticed(page, page == .video ? "video \(host)" : host)
    }

    /// She joins in once you've stayed on a site for a few seconds. Going from page to page on it still counts as staying.
    /// Another site gets its turn right away or after a short rest, the same one again after a few minutes.
    private func noticed(_ page: Browsers.Page, _ what: String) {
        let b = browsing, t = now
        if what != b.inFront { b.inFront = what; b.inFrontSince = t }
        guard t - b.inFrontSince >= Browsing.settle, mayBrowse(video: page == .video) else { return }
        guard what != b.shown || (!b.isUp && t - b.putDown >= Browsing.again) else { return }
        if dozing { wake() }
        b.shown = what
        let seconds = Double.random(in: 20...40)
        guard case .site(let url) = page else { return showBrowsePhone(.video, for: seconds) }
        showSite(url, key: what, title: what.hasPrefix("www.") ? String(what.dropFirst(4)) : what, for: seconds)
    }

    /// A made-up page with the site's name right away, then the real one if it comes while she's still looking.
    private func showSite(_ url: URL, key: String, title: String, for seconds: Double, demo: Bool = false) {
        let b = browsing
        if let p = b.pictures[key] { return showBrowsePhone(.site(p), for: seconds, demo: demo) }
        guard let sketch = PhoneScreen.sketch(title: title) else { return }
        showBrowsePhone(.site(sketch), for: seconds, demo: demo)
        guard b.pretend == nil else { return }
        b.picture.take(url) { [weak self] p in
            guard let self, let p else { return }
            let b = self.browsing
            if b.pictures.count >= 20 { b.pictures.removeAll() }
            b.pictures[key] = p
            guard b.isUp, b.wasDemo == demo, demo || b.shown == key else { return }
            self.showBrowsePhone(.site(p), for: max(4, b.until - self.now), demo: demo)
        }
    }

    /// The phone at her feet, with the page scrolling slowly, or turned sideways for a video.
    func showBrowsePhone(_ s: PhoneShows, for seconds: Double, demo: Bool = false) {
        guard let base = PhoneScreen.blank() else { return }
        let b = browsing, wasUp = b.isUp
        b.picture.cancel()
        let sideways: Bool, content: CGImage
        switch s {
        case .video:
            guard let first = PhoneScreen.first else { return }
            (sideways, content) = (true, first)
        case .site(let p): (sideways, content) = (false, p)
        }
        if b.layer.superlayer == nil { cat.layer?.addSublayer(b.layer) }
        b.layer.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        b.handset.show(content, on: base, sideways: sideways)
        b.showing += 1
        b.layer.isHidden = false
        placeBrowsePhone()
        CATransaction.commit()
        if !wasUp { b.upSince = now }
        b.wasDemo = demo
        b.until = now + seconds
        guard !isCalm else { return } // Reduce Motion or Low Power Mode: it just lies there
        if !wasUp { // already out: only what's on it changes
            let pop = CASpringAnimation(keyPath: "transform.scale")
            pop.fromValue = 0.1; pop.toValue = 1; pop.damping = 11; pop.stiffness = 190; pop.duration = pop.settlingDuration
            b.layer.add(pop, forKey: "pop")
        }
        if sideways { // she turns it on its side
            let turn = CASpringAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = -1.2; turn.toValue = 0; turn.damping = 9; turn.stiffness = 120; turn.duration = turn.settlingDuration
            b.layer.add(turn, forKey: "turn")
        }
        guard sideways else { return b.handset.scroll(content) }
        let mine = b.showing
        Task { [weak self] in
            let frames = await Task.detached(priority: .userInitiated) { PhoneScreen.stringToy(frames: Handset.frames) }.value
            guard let b = self?.browsing, b.isUp, b.showing == mine else { return } // put away, or something else is on it now
            b.handset.play(frames)
        }
    }

    func putPhoneAway() {
        let b = browsing
        b.picture.cancel()
        b.handset.clear()
        b.layer.isHidden = true
        b.showing += 1
        b.demoUntil = 0
        if b.wasDemo { b.restUntil = now + 10 }
        else if now - b.upSince < 8 { b.shown = ""; b.restUntil = now + 3 } // cut short (she had to move, or you looked away): that one didn't count
        else { b.putDown = now; b.restUntil = now + Browsing.rest }
        b.wasDemo = false
    }

    /// Where the call phone goes: on the floor by her paws, to her right, or her left when there's no room.
    private func placeBrowsePhone() {
        let w = catSize.width * 0.4, right = feet.x + catSize.width * 0.5 < screenArea.maxX
        let l = browsing.layer
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        browsing.handset.fit(width: w, scale: scale)
        let p = CGPoint(x: catSize.width * (right ? 0.8 : 0.2), y: l.bounds.height / 2 - 3)
        if l.position != p { l.position = p }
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
              t - browsing.frontSince > 8, t - browsing.startedAt > 60, testClock == nil, mayBrowse(), !dozing, !bubble.isOpen, !thought.isOpen,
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
        if video { return showBrowsePhone(.video, for: 12, demo: true) }
        showSite(URL(string: "https://www.google.com/")!, key: "demo", title: "google.com", for: 12, demo: true)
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
        func pixels(_ i: CGImage?) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: base.width * base.height * 4)
            guard let i else { return px }
            px.withUnsafeMutableBytes { p in
                CGContext(data: p.baseAddress, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: base.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
            }
            return px
        }
        let toy = PhoneScreen.stringToy(frames: Handset.frames)
        let looks = Set(toy.compactMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) })
        expect("the string toy swings", toy.count == Handset.frames && looks.count > Handset.frames / 2)
        /// Her phone as the graphics chip draws it, `after` seconds into what it's playing.
        func drawn(_ content: CGImage, on base: CGImage, sideways: Bool, after: [Double] = [0], _ start: (Handset) -> Void = { _ in }) -> [CGImage] {
            let h = Handset()
            h.show(content, on: base, sideways: sideways)
            h.fit(width: CGFloat(base.width * 2), scale: 0)
            start(h)
            return Self.photograph(h.layer, after: after)
        }
        if let first = toy.first {
            let film = drawn(first, on: base, sideways: true, after: [0, 0.15, 0.3]) { $0.play(toy) }
            for (i, f) in film.enumerated() { save(f, "browse-video-\(i).png") }
            expect("the video plays on her phone", film.count == 3 && Set(film.map(pixels)).count == 3)
        }
        // A pretend page: colored bands, so scrolling shows.
        let page = CGContext(data: nil, width: 320, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue).flatMap { c -> CGImage? in
            for i in 0..<12 {
                c.setFillColor(CGColor(srgbRed: Double(i) / 12, green: 0.6, blue: 1 - Double(i) / 12, alpha: 1))
                c.fill(CGRect(x: 0, y: i * 100, width: 320, height: 100))
            }
            return c.makeImage()
        }
        if let page {
            // Down the page: still while she reads, moving in between, never jumping.
            let times = Array(stride(from: 0.0, through: Handset.step, by: 1.0 / 30)), film = drawn(page, on: base, sideways: false, after: times) { $0.scroll(page) }
            save(film.first, "browse-page.png"); save(film.last, "browse-page-scrolled.png")
            let moves = zip(film, film.dropFirst()).filter { pixels($0) != pixels($1) }.count
            print("     \(moves) different pictures in one flick")
            expect("a screenful of the page fits her phone's shape", abs(PhoneScreen.screenful(of: page) * 1200 - 704) < 1)
            expect("her phone keeps its shape", film.first?.width == base.width * 2 && film.first?.height == base.height * 2)
            expect("a page scrolls smoothly on her phone", film.count == times.count && moves >= 15)
            expect("and stays put while she reads", moves <= Int(Handset.glide * 30) + 2)
        }
        // One flat color fills the glass right up to the frame, and nothing else changes.
        let flat = CGContext(data: nil, width: 100, height: 220, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue).flatMap { c -> CGImage? in
            c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 100, height: 220)); return c.makeImage()
        }
        if let u = Bundle.main.url(forResource: "phone-blank", withExtension: "png"), let light = NSImage(contentsOf: u)?.cgImage(forProposedRect: nil, context: nil, hints: nil), let flat {
            for sideways in [false, true] {
                let before = pixels(light), after = pixels(drawn(flat, on: light, sideways: sideways).first)
                var glass = 0, bare = 0, spilled = 0
                for k in stride(from: 0, to: before.count, by: 4) {
                    let cream = before[k] > 240 && before[k + 1] > 225 && before[k + 2] > 205 && before[k] > before[k + 2] + 12
                    let blue = after[k + 2] > 200 && after[k] < 60
                    if cream { glass += 1; if !blue { bare += 1 } }
                    if before[k] < 90, blue { spilled += 1 }
                }
                print("     glass \(glass), bare \(bare), over the frame \(spilled)")
                expect(sideways ? "a video fills the glass, edge to edge" : "a page fills the glass, edge to edge", glass > 15_000 && bare < glass / 200 && spilled == 0)
            }
        }
        checkJoiningIn()
    }

    /// Pictures of a layer that isn't in a window, drawn by the graphics chip the way the screen is, tilts and all.
    private static func photograph(_ layer: CALayer, after times: [Double]) -> [CGImage] {
        let w = Int(layer.bounds.width), h = Int(layer.bounds.height)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        guard w > 0, h > 0, let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue(), let texture = gpu.makeTexture(descriptor: d) else { return [] }
        let r = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, kCARendererMetalCommandQueue: queue])
        let start = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.position = CGPoint(x: w / 2, y: h / 2)
        r.layer = layer
        r.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        CATransaction.commit()
        CATransaction.flush()
        return times.compactMap { t in
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            guard let b = queue.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: pass) else { return nil }
            e.endEncoding()
            b.commit()
            r.beginFrame(atTime: start + t, timeStamp: nil)
            r.addUpdate(r.bounds)
            r.render()
            r.endFrame()
            guard let done = queue.makeCommandBuffer() else { return nil }
            done.commit()
            done.waitUntilCompleted()
            var px = [UInt8](repeating: 0, count: w * h * 4)
            px.withUnsafeMutableBytes { p in // it draws from the bottom row up
                for y in 0..<h { texture.getBytes(p.baseAddress! + (h - 1 - y) * w * 4, bytesPerRow: w * 4, from: MTLRegionMake2D(0, y, w, 1), mipmapLevel: 0) }
            }
            return px.withUnsafeMutableBytes { p in
                CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
            }
        }
    }

    /// `--check-browse DIR`: the same, plus google.com loaded for real, saved as browse-google.png. Needs the internet.
    func checkBrowsingLive(into dir: String) async {
        checkBrowsing(into: dir)
        let homepage = URL(string: "https://www.google.com/")!
        let started = ContinuousClock.now
        let page = await withCheckedContinuation { done in browsing.picture.take(homepage) { done.resume(returning: $0) } }
        let elapsed = started.duration(to: .now)
        var shown: CGImage?
        if let page, let base = PhoneScreen.blank() {
            let h = Handset()
            h.show(page, on: base, sideways: false)
            h.fit(width: CGFloat(base.width * 2), scale: 0)
            shown = Self.photograph(h.layer, after: [0]).first
        }
        print(shown != nil ? "ok  " : "FAIL", "a real page lands on her phone (\(browsing.picture.renderer), \(elapsed))")
        if let shown { try? NSBitmapImageRep(cgImage: shown).representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "browse-google.png")) }

        print(browsing.picture.renderer == "Blood Browser" && page != nil ? "ok  " : "FAIL",
              "the bundled Blood Browser renders the homepage")
        // Force a failed helper to exercise the fallback independently.
        let retry = PagePicture(executable: URL(filePath: "/usr/bin/false"))
        var cancelled = 0
        retry.take(homepage) { if $0 == nil { cancelled += 1 } }
        let start = ContinuousClock.now
        let second = await withCheckedContinuation { done in retry.take(homepage) { done.resume(returning: $0) } }
        print(cancelled == 1 ? "ok  " : "FAIL", "a replaced screenshot finishes once with nil")
        print(second != nil && retry.renderer == "WebKit" ? "ok  " : "FAIL",
              "WebKit takes over after a failed helper (\(start.duration(to: .now)))")
    }

    /// When she pulls out her phone by herself, with a pretend browser and clock.
    private func checkJoiningIn() {
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
        let b = browsing, had = (frontApp, secondsAway, onCall, onMusic, store.object(forKey: Advanced.Feature.browse.rawValue), calm)
        var address = "https://example.com/", front = "com.apple.Safari", away = 0.0
        frontApp = { front }; secondsAway = { away }; onCall = { nil }; onMusic = { nil }; calm = { false }
        store.set(true, forKey: Advanced.Feature.browse.rawValue)
        b.pretend = { address }
        stopRunning(); phoneFor = nil; bar.apply(.handle); sit()
        testClock = now
        /// Lets `seconds` go by, and says whether her phone came out.
        func pass(_ seconds: Double) -> Bool {
            var out = false
            for _ in 0..<Int(seconds * 10) { testClock! += 0.1; updateBrowsing(testClock!); out = out || b.isUp }
            return out
        }
        func fresh() { b.layer.isHidden = true; b.shown = ""; b.inFront = ""; b.restUntil = 0; b.nextLook = 0; b.wasDemo = false; b.demoUntil = 0; b.putDown = -1000; dozing = false }
        fresh()
        expect("not the moment a page opens", !pass(2))
        expect("she joins in within seconds, with no demo", pass(6) && b.shown == "example.com")
        address = "https://apple.com/"
        expect("she keeps up when you go to another site", pass(8) && b.isUp && b.shown == "apple.com")
        _ = pass(45)
        expect("then puts her phone down", !b.isUp)
        expect("not the same site again right away", !pass(60))
        expect("but again after a few minutes", pass(150))
        fresh()
        expect("clicking around one site still counts as staying", { for i in 0..<8 { address = "https://example.com/\(i)"; if pass(1) { return true } }; return false }())
        fresh(); fallAsleep()
        expect("she wakes up for it", pass(8) && !dozing)
        fresh(); front = "com.apple.finder"
        expect("nothing outside a browser", !pass(20))
        front = "com.apple.Safari"; address = "favorites://"; fresh()
        expect("nothing on an empty tab", !pass(20))
        address = "https://www.youtube.com/watch?v=abc"; away = 200; fresh()
        expect("a video counts with nobody touching the mouse", pass(8) && b.shown.hasPrefix("video "))
        address = "https://example.com/"; fresh()
        expect("a page doesn't", !pass(20))
        away = 0; store.set(false, forKey: Advanced.Feature.browse.rawValue); fresh()
        expect("nothing with the switch off", !pass(20))
        fresh(); putPhoneAway(); b.pretend = nil; b.restUntil = 0; testClock = nil
        (frontApp, secondsAway, onCall, onMusic, calm) = (had.0, had.1, had.2, had.3, had.5)
        store.set(had.4, forKey: Advanced.Feature.browse.rawValue)
        sit()
    }
}
