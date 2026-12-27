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

    /// A little phone in a call, lying on the floor: four frames of someone talking.
    static let phone: [CGImage] = {
        guard let u = Bundle.main.url(forResource: "phone", withExtension: "png"),
              let src = CGImageSourceCreateWithURL(u as CFURL, nil), let all = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return [] }
        let w = all.width / 4
        return (0..<4).compactMap { all.cropping(to: CGRect(x: $0 * w, y: 0, width: w, height: all.height)) }
    }()
}

extension Pet {
    func updateCall(_ t: Double) {
        guard t >= nextCallCheck else { return }
        nextCallCheck = t + 2
        let on = store.bool(forKey: "calls") && onCall()
        if on != !phone.isHidden { showPhone(on) } else if on { placePhone() }
    }

    /// Pops up in front of her, and startles her a little when it does.
    func showPhone(_ on: Bool) {
        if phone.superlayer == nil {
            cat.layer?.addSublayer(phone)
            phone.isHidden = true
            phone.shadowColor = .black
            phone.shadowOpacity = 0.3
            phone.contents = Calls.phone.first
            phone.minificationFilter = .trilinear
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

    /// On the floor by her paws, to her right, or her left when there's no room.
    private func placePhone() {
        guard let art = Calls.phone.first else { return }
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
            talk.values = [0, 1, 2, 1, 3, 2, 3].map { Calls.phone[$0] }
            talk.calculationMode = .discrete
            talk.duration = 1.4
            talk.repeatCount = .infinity
            talk.isRemovedOnCompletion = false
            phone.add(talk, forKey: "talk")
        }
    }
}
