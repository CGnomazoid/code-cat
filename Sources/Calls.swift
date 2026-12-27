import AppKit
import CoreAudio

/// Knows when a calling app is using the microphone. macOS says which app it is without asking for
/// permission; nothing is heard, and nothing about the call is known.
enum Calls {
    /// Apps where using the microphone means talking to someone. Helpers count too, such as a browser's.
    static let apps = ["com.apple.FaceTime", "com.apple.avconferenced", "com.apple.TelephonyUtilities", "com.apple.mobilephone",
                       "us.zoom.xos", "com.microsoft.teams", "com.tinyspeck.slackmacgap", "com.hnc.Discord", "net.whatsapp.WhatsApp",
                       "com.cisco.webex", "Cisco-Systems.Spark", "com.webex.meetingmanager", "com.skype.skype", "org.whispersystems.signal-desktop",
                       "ru.keepcoder.Telegram", "com.google.Chrome", "com.apple.WebKit", "com.apple.Safari", "org.mozilla.firefox",
                       "com.microsoft.edgemac", "company.thebrowser", "com.brave.Browser", "com.anthropic.claudefordesktop", "com.openai.codex", "com.openai.chat"]

    static func isCall(_ bundle: String) -> Bool {
        let b = bundle.lowercased()
        return apps.contains { let a = $0.lowercased(); return b == a || b.hasPrefix(a + ".") || (a == "com.microsoft.teams" && b.hasPrefix(a)) }
    }

    static func isOnCall() -> Bool { listeners().contains(where: isCall) }

    /// Bundle IDs of everything using a microphone right now.
    static func listeners() -> [String] {
        var where_ = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &where_, 0, nil, &size) == noErr, size > 0 else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &where_, 0, nil, &size, &all) == noErr else { return [] }
        return all.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).compactMap { p in
            var on: UInt32 = 0, n = UInt32(MemoryLayout<UInt32>.size), input = address(kAudioProcessPropertyIsRunningInput)
            guard AudioObjectGetPropertyData(p, &input, 0, nil, &n, &on) == noErr, on != 0 else { return nil }
            var name: Unmanaged<CFString>?, m = UInt32(MemoryLayout<CFString?>.size), id = address(kAudioProcessPropertyBundleID)
            guard AudioObjectGetPropertyData(p, &id, 0, nil, &m, &name) == noErr else { return nil }
            return name?.takeRetainedValue() as String?
        }
    }

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// A little phone in a call, drawn here so it stays sharp at any size.
    static let phone = NSImage(size: NSSize(width: 60, height: 104), flipped: false) { _ in
        func fill(_ r: NSRect, _ radius: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
        fill(NSRect(x: 1, y: 1, width: 58, height: 102), 13, NSColor(srgbRed: 0.20, green: 0.13, blue: 0.11, alpha: 1))
        fill(NSRect(x: 5, y: 5, width: 50, height: 94), 9, NSColor(srgbRed: 0.98, green: 0.92, blue: 0.84, alpha: 1))
        fill(NSRect(x: 21, y: 91, width: 18, height: 5), 2.5, NSColor(srgbRed: 0.20, green: 0.13, blue: 0.11, alpha: 1))
        for (i, h) in [12.0, 24, 34, 20, 28, 12].enumerated() { // a voice
            fill(NSRect(x: 11 + Double(i) * 7, y: 62 - h / 2, width: 3.6, height: h), 1.8, NSColor(srgbRed: 0.85, green: 0.46, blue: 0.34, alpha: 1))
        }
        NSColor(srgbRed: 0.24, green: 0.66, blue: 0.36, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 19, y: 12, width: 22, height: 22)).fill()
        let conf = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold).applying(.init(paletteColors: [.white]))
        if let s = NSImage(systemSymbolName: "phone.fill", accessibilityDescription: nil)?.withSymbolConfiguration(conf) {
            s.draw(in: NSRect(x: 30 - s.size.width / 2, y: 23 - s.size.height / 2, width: s.size.width, height: s.size.height))
        }
        return true
    }
}

extension Pet {
    func updateCall(_ t: Double) {
        guard t >= nextCallCheck else { return }
        nextCallCheck = t + 2
        let on = store.bool(forKey: "calls") && onCall()
        if on != !phone.isHidden { showPhone(on) } else if on { placePhone() }
    }

    /// Pops up beside her, and startles her a little when it does.
    func showPhone(_ on: Bool) {
        if phone.superlayer == nil {
            cat.layer?.addSublayer(phone)
            phone.isHidden = true
            phone.shadowColor = .black
            phone.shadowOpacity = 0.35
        }
        phone.removeAllAnimations()
        guard on else { phone.isHidden = true; return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        phone.isHidden = false
        placePhone()
        CATransaction.commit()
        guard !isCalm else { return }
        let pop = CASpringAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.1; pop.toValue = 1; pop.damping = 11; pop.stiffness = 190; pop.duration = pop.settlingDuration
        phone.add(pop, forKey: "pop")
        if bar.mode != .compose, pose == nil, run == nil, waiting.isEmpty, !dragging { play(.jump) }
    }

    /// On her right, or her left when there's no room.
    private func placePhone() {
        let h = catSize.height * 0.3, w = h * 60 / 104, right = feet.x + catSize.width * 0.36 + w < screenArea.maxX
        let r = CGRect(x: catSize.width * (right ? 0.8 : 0.2) - (right ? 0 : w), y: catSize.height * 0.04, width: w, height: h)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let sharp = panel.backingScaleFactor
        if phone.bounds.size != r.size || phone.contentsScale != sharp {
            phone.contentsScale = sharp
            phone.contents = Calls.phone.layerContents(forContentsScale: sharp * max(1, h / 104))
        }
        phone.bounds.size = r.size
        phone.position = CGPoint(x: r.midX, y: r.midY)
        phone.shadowRadius = 2 * scale
        phone.shadowOffset = CGSize(width: 0, height: -1.5 * scale)
        CATransaction.commit()
    }
}
