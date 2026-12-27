import AppKit
import CoreAudio

/// Knows when a calling app, or an AI someone is talking to, is using the microphone. macOS says which app it is without asking for
/// permission; nothing is heard, and nothing about the call is known.
enum Calls {
    /// Apps where using the microphone means talking to someone. Helpers count too, such as a browser's.
    static let apps = ["com.apple.FaceTime", "com.apple.avconferenced", "com.apple.TelephonyUtilities", "com.apple.mobilephone",
                       "us.zoom.xos", "com.microsoft.teams", "com.tinyspeck.slackmacgap", "com.hnc.Discord", "net.whatsapp.WhatsApp",
                       "com.cisco.webex", "Cisco-Systems.Spark", "com.webex.meetingmanager", "com.skype.skype", "org.whispersystems.signal-desktop",
                       "ru.keepcoder.Telegram"]
    /// Parts of macOS that listen all the time or for a moment, such as for "Siri", and this app's own dictation.
    static let ignored = ["com.apple.corespeech", "com.apple.siri", "com.apple.speech", "com.apple.assistant", "com.apple.dictation", "com.apple.inputmethod", "local.codecat"]
    /// Apps where it means talking to an AI.
    static let ais = ["com.anthropic.claudefordesktop", "com.openai.codex", "com.openai.chat"]

    /// `other` could be anything. `app` and `music` hold where the app is, so its own icon can go on the phone.
    enum Kind: Equatable { case call, ai(String), other, app(String), music(String)
        var isMusic: Bool { if case .music = self { true } else { false } }
    }

    static func kind(of bundle: String) -> Kind? {
        let b = bundle.lowercased()
        func matches(_ app: String) -> Bool { let a = app.lowercased(); return b == a || b.hasPrefix(a + ".") || (a == "com.microsoft.teams" && b.hasPrefix(a)) }
        if let ai = ais.first(where: matches) { return .ai(ai) }
        if apps.contains(where: matches) { return .call }
        return ignored.contains { b.hasPrefix($0) } ? nil : .other
    }

    /// A call with people comes first, then a chat with an AI.
    static func now() -> Kind? {
        let found = sounds().filter(\.isListening).compactMap { s in kind(of: s.bundle).map { (kind: $0, pid: s.pid) } }
        if let k = (found.first { $0.kind == .call } ?? found.first { $0.kind != .other })?.kind { return k }
        return found.lazy.compactMap { app(of: $0.pid) }.first.map(Kind.app) ?? found.first?.kind
    }

    /// Bundle IDs of everything using a microphone right now.
    static func listeners() -> [String] { sounds().filter(\.isListening).map(\.bundle) }

    /// Something that's using sound, in either direction.
    struct Sound {
        let id: AudioObjectID, bundle: String, pid: pid_t, isListening: Bool, isPlaying: Bool
        func belongs(to app: String) -> Bool { let a = app.lowercased(), b = bundle.lowercased(); return b == a || b.hasPrefix(a + ".") }
    }

    static func sounds() -> [Sound] {
        var where_ = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &where_, 0, nil, &size) == noErr, size > 0 else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &where_, 0, nil, &size, &all) == noErr else { return [] }
        return all.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).compactMap { p in
            func number(_ s: AudioObjectPropertySelector) -> UInt32 {
                var v: UInt32 = 0, n = UInt32(MemoryLayout<UInt32>.size), a = address(s)
                return AudioObjectGetPropertyData(p, &a, 0, nil, &n, &v) == noErr ? v : 0
            }
            var name: Unmanaged<CFString>?, m = UInt32(MemoryLayout<CFString?>.size), id = address(kAudioProcessPropertyBundleID)
            guard AudioObjectGetPropertyData(p, &id, 0, nil, &m, &name) == noErr else { return nil }
            guard let bundle = name?.takeRetainedValue() as String? else { return nil }
            return Sound(id: p, bundle: bundle, pid: pid_t(bitPattern: number(kAudioProcessPropertyPID)),
                         isListening: number(kAudioProcessPropertyIsRunningInput) != 0, isPlaying: number(kAudioProcessPropertyIsRunningOutput) != 0)
        }
    }

    /// Where the app behind a process is. Helpers live inside their app; Safari's don't, so for those macOS is asked who they work for.
    static func app(of pid: pid_t) -> String? {
        func outermost(_ pid: pid_t) -> String? {
            var path = [CChar](repeating: 0, count: 4096)
            guard pid > 0, proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
            return outerApp(String(cString: path))
        }
        if let a = outermost(pid) { return a }
        typealias Ask = @convention(c) (pid_t) -> pid_t
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return outermost(unsafeBitCast(f, to: Ask.self)(pid))
    }
    static func outerApp(_ path: String) -> String? { path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } }

    static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    // The phone's art, cut into layers so its colors can follow the Mac's. Four frames of someone talking, side by side.
    private static func frames(_ name: String, _ n: Int = 4) -> [CGImage] {
        guard let u = Bundle.main.url(forResource: name, withExtension: "png"),
              let src = CGImageSourceCreateWithURL(u as CFURL, nil), let all = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return [] }
        let w = all.width / n
        return (0..<n).compactMap { all.cropping(to: CGRect(x: $0 * w, y: 0, width: w, height: all.height)) }
    }

    /// What the phone's colors depend on, so it's only redrawn when they change.
    @MainActor static func look(_ k: Kind) -> String {
        switch k { case .call, .ai: "\(isDark)"; default: "\(isDark)\(accent)" }
    }
    @MainActor private static var isDark: Bool { NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    /// The accent color picked in System Settings.
    @MainActor private static var accent: NSColor {
        var c = NSColor.systemBlue
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance { c = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? c }
        return c
    }
    private static let coral = NSColor(srgbRed: 0.98, green: 0.42, blue: 0.345, alpha: 1)

    private static func microphone(_ color: NSColor) -> NSImage { NSImage(size: NSSize(width: 256, height: 256), flipped: false) { _ in
        let tile = NSBezierPath(roundedRect: NSRect(x: 24, y: 24, width: 208, height: 208), xRadius: 48, yRadius: 48)
        NSGradient(starting: color.blended(withFraction: 0.12, of: .white) ?? color, ending: color.blended(withFraction: 0.12, of: .black) ?? color)?.draw(in: tile, angle: -90)
        let look = NSImage.SymbolConfiguration(pointSize: 110, weight: .semibold).applying(.init(paletteColors: [.white]))
        if let m = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)?.withSymbolConfiguration(look) {
            m.draw(in: NSRect(x: 128 - m.size.width / 2, y: 128 - m.size.height / 2, width: m.size.width, height: m.size.height))
        }
        return true
    } }

    /// The color an icon is mostly made of, or nil if it's black, white or gray.
    static func mainColor(of icon: CGImage) -> NSColor? {
        let n = 32
        var px = [UInt8](repeating: 0, count: n * n * 4)
        px.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(icon, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var bins = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 200 {
            let c = NSColor(srgbRed: Double(px[i]) / 255, green: Double(px[i + 1]) / 255, blue: Double(px[i + 2]) / 255, alpha: 1)
            let w = c.saturationComponent * c.brightnessComponent
            guard w > 0.25 else { continue }
            let k = Int((c.hueComponent * 12).rounded()) % 12
            bins[k] = (bins[k].weight + w, bins[k].r + w * c.redComponent, bins[k].g + w * c.greenComponent, bins[k].b + w * c.blueComponent)
        }
        guard let top = bins.max(by: { $0.weight < $1.weight }), top.weight > Double(n * n) * 0.04 else { return nil }
        return NSColor(srgbRed: top.r / top.weight, green: top.g / top.weight, blue: top.b / top.weight, alpha: 1)
    }

    /// The phone for a call, or with an app's own icon or a microphone on its screen, lying at the same angle.
    @MainActor static func phone(for k: Kind) -> [CGImage] {
        let dark = isDark, tile: NSImage
        switch k {
        case .call: return frames(dark ? "phone-dark" : "phone")
        case .ai(let id): tile = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? microphone(accent)
        case .other: tile = microphone(accent)
        case .app(let path), .music(let path): tile = NSWorkspace.shared.icon(forFile: path)
        }
        var spot = CGRect(x: 0, y: 0, width: 256, height: 256)
        guard let icon = tile.cgImage(forProposedRect: &spot, context: nil, hints: nil), let f = frames(dark ? "phone-blank-dark" : "phone-blank", 1).first else { return [] }
        let ink: CGColor = switch k { case .ai: coral.cgColor; case .app, .music: (mainColor(of: icon) ?? accent).cgColor; default: accent.cgColor }
        return frames("phone-bars").compactMap { bars in
            let w = CGFloat(f.width), h = CGFloat(f.height)
            guard let c = CGContext(data: nil, width: f.width, height: f.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.interpolationQuality = .high
            c.draw(f, in: CGRect(x: 0, y: 0, width: w, height: h))
            c.saveGState()
            c.beginTransparencyLayer(auxiliaryInfo: nil) // the bars, in one color
            c.draw(bars, in: CGRect(x: 0, y: 0, width: w, height: h))
            c.setBlendMode(.sourceIn)
            c.setFillColor(ink)
            c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.endTransparencyLayer()
            c.restoreGState()
            // Which way "across" and "up" go on the glass, as shares of the picture, from its middle.
            let across = CGVector(dx: 0.335, dy: -0.127), up = CGVector(dx: 0.201, dy: 0.277), mid = CGPoint(x: 0.625, y: 0.655)
            c.concatenate(CGAffineTransform(a: across.dx * w, b: across.dy * h, c: up.dx * w, d: up.dy * h,
                                            tx: (mid.x - (across.dx + up.dx) / 2) * w, ty: (mid.y - (across.dy + up.dy) / 2) * h))
            c.draw(icon, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return c.makeImage()
        }
    }
}

extension Pet {
    func updateCall(_ t: Double) {
        guard t >= nextCallCheck else { return }
        nextCallCheck = t + 2
        var playing = store.bool(forKey: "music") ? onMusic() : nil
        if case .music? = pretendCall { playing = pretendCall }
        updateMusic(playing)
        let k = pretendCall ?? (store.bool(forKey: "calls") ? onCall() : nil) ?? playing // someone talking comes before music
        if k != phoneFor { return showPhone(k) }
        guard let k else { return }
        if Calls.look(k) != phoneLook { dressPhone(k) } // light or dark mode, or the accent color, changed
        placePhone()
    }

    /// Pops up in front of her, and startles her a little when it does.
    func showPhone(_ k: Calls.Kind?) {
        phoneFor = k
        if phone.superlayer == nil {
            cat.layer?.addSublayer(phone)
            phone.isHidden = true
            phone.shadowColor = .black
            phone.shadowOpacity = 0.3
            phone.minificationFilter = .trilinear
        }
        phone.removeAllAnimations()
        guard let k else { phone.isHidden = true; phoneArt = []; return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dressPhone(k)
        phone.isHidden = false
        placePhone()
        CATransaction.commit()
        guard !isCalm else { return }
        let pop = CASpringAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.1; pop.toValue = 1; pop.damping = 11; pop.stiffness = 190; pop.duration = pop.settlingDuration
        phone.add(pop, forKey: "pop")
        if bar.mode != .compose, pose == nil, run == nil, waiting.isEmpty, !dragging { play(.jump) }
    }

    private func dressPhone(_ k: Calls.Kind) {
        phoneLook = Calls.look(k)
        phoneArt = Calls.phone(for: k)
        phone.removeAnimation(forKey: "talk")
        phone.contents = phoneArt.first
    }

    /// On the floor by her paws, to her right, or her left when there's no room.
    private func placePhone() {
        guard let art = phoneArt.first else { return }
        let w = catSize.width * 0.4, h = w * CGFloat(art.height) / CGFloat(art.width), right = feet.x + catSize.width * 0.5 < screenArea.maxX
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        phone.bounds.size = CGSize(width: w, height: h)
        phone.position = CGPoint(x: catSize.width * (right ? 0.8 : 0.2), y: h / 2 - 3)
        phone.shadowRadius = 1.5 * scale
        phone.shadowOffset = CGSize(width: 0, height: -1.5 * scale)
        CATransaction.commit()
        if isCalm { phone.removeAnimation(forKey: "talk") }
        else if phone.animation(forKey: "talk") == nil {
            let talk = CAKeyframeAnimation(keyPath: "contents")
            talk.values = [0, 1, 2, 1, 3, 2, 3].compactMap { [phoneArt] i in i < phoneArt.count ? phoneArt[i] : nil }
            talk.calculationMode = .discrete
            talk.duration = 1.4
            talk.repeatCount = .infinity
            talk.isRemovedOnCompletion = false
            phone.add(talk, forKey: "talk")
        }
    }
}
