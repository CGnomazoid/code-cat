import AppKit
import AVFAudio
import CoreAudio

/// Knows when a music app is playing, without asking for permission. Finding the beat means hearing the music, so that part is off
/// until it's switched on in Settings.
@MainActor
final class Music {
    /// These say when they play and pause, even while the sound goes to another speaker.
    private static let players = ["com.apple.Music": "com.apple.Music.playerInfo", "com.spotify.client": "com.spotify.client.PlaybackStateChanged"]
    private var isPlaying: [String: Bool] = [:]
    private var kinds: [String: Bool] = [:]
    var onChange: () -> Void = {}

    init() {
        for (app, name) in Self.players {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] n in
                let state = n.userInfo?["Player State"] as? String
                MainActor.assumeIsolated {
                    guard let self, let state else { return }
                    self.isPlaying[app] = state == "Playing"
                    self.onChange()
                }
            }
        }
    }

    /// The music app that's playing, as the phone shows it.
    func now() -> Calls.Kind? {
        for app in Self.players.keys.sorted() {
            guard let path = NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.bundleURL?.path else { isPlaying[app] = nil; continue }
            if isPlaying[app] ?? Self.sounds(of: app).contains(where: \.isPlaying) { return .music(path) }
        }
        for s in Calls.sounds() where s.isPlaying && !Self.players.keys.contains(where: s.belongs) {
            if let path = Calls.app(of: s.pid), isPlayer(path) { return .music(path) }
        }
        return nil
    }

    /// Other apps count when they call themselves music apps, but not the ones for making music, which can hold the speakers all day.
    private func isPlayer(_ path: String) -> Bool {
        if let known = kinds[path] { return known }
        let info = Bundle(path: path)?.infoDictionary ?? [:]
        let ok = Self.isPlayer(info)
        kinds[path] = ok
        return ok
    }
    nonisolated static func isPlayer(_ info: [String: Any]) -> Bool {
        let edits = (info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []).contains { $0["CFBundleTypeRole"] as? String == "Editor" }
        return info["LSApplicationCategoryType"] as? String == "public.app-category.music" && !edits
    }

    static func sounds(of app: String) -> [Calls.Sound] { Calls.sounds().filter { $0.belongs(to: app) } }
}

/// A steady beat: how long each one lasts, and when one of them landed.
struct Beat: Equatable { var length: Double, at: Double }

/// Finds the beat in music as it goes by. It keeps only how much louder each hundredth of a second got, for the last six seconds.
final class BeatFinder {
    static let step = 0.01
    private let hop: Int, soften: Float
    private var low: Float = 0, sums: (Float, Float) = (0, 0), n = 0, last: (Float, Float) = (0, 0)
    private var rises: [Float] = [], loudness: [Float] = []
    private var end = 0.0                  // when the newest entry finished
    private(set) var beat: Beat?

    init(rate: Double) {
        hop = max(1, Int(rate * Self.step))
        soften = Float(1 - exp(-2 * .pi * 150 / rate))
    }

    /// `time` is when the first sample is heard.
    func add(_ samples: some Collection<Float>, at time: Double, rate: Double) {
        if abs(time - end) > 0.5 { rises = []; loudness = []; n = 0; sums = (0, 0) } // paused or skipped
        var i = 0
        for s in samples {
            low += (s - low) * soften          // the kick and bass
            let high = s - low
            sums.0 += low * low; sums.1 += high * high
            n += 1; i += 1
            guard n == hop else { continue }
            // Compared as loudness, so quiet music counts as much as loud music.
            let now = (log10(sums.0 / Float(hop) + 1e-7), log10(sums.1 / Float(hop) + 1e-7))
            rises.append(max(0, now.0 - last.0) + 0.5 * max(0, now.1 - last.1))
            loudness.append((sums.0 + sums.1) / Float(hop))
            last = now; n = 0; sums = (0, 0)
        }
        end = time + Double(i) / rate
        if rises.count > 600 { rises.removeFirst(rises.count - 600); loudness.removeFirst(loudness.count - 600) }
    }

    /// Looks again at the last six seconds. nil when there's silence, or nothing steady.
    @discardableResult func look() -> Beat? {
        beat = find()
        return beat
    }

    private func find() -> Beat? {
        let c = rises.count
        guard c >= 400, loudness.suffix(200).max()! > 1e-6 else { return nil }
        // Only what stands out from the second around it.
        var total: [Float] = [0]
        for r in rises { total.append(total.last! + r) }
        let x = (0..<c).map { i in let a = max(0, i - 50), b = min(c, i + 50); return max(0, rises[i] - (total[b] - total[a]) / Float(b - a)) }
        func alike(_ lag: Int) -> Float { var s: Float = 0; for i in lag..<c { s += x[i] * (x[i - lag] + 0.5 * (x[max(0, i - lag - 1)] + x[min(c - 1, i - lag + 1)])) }; return s / Float(c - lag) }
        let whole = alike(0)
        guard whole > 0 else { return nil }
        var best = (lag: 0, score: Float(0))
        for lag in 33...100 {                  // 60 to 180 beats a minute
            let off = log2(60 / (Double(lag) * Self.step) / 115) / 0.8
            var s = (alike(lag) + 0.5 * alike(lag * 2)) * Float(exp(-0.5 * off * off))
            if let b = beat, abs(b.length / Self.step / Double(lag) - 1) < 0.04 { s *= 1.3 } // no jumping between twice and half as fast
            if s > best.score { best = (lag, s) }
        }
        guard best.lag > 0, alike(best.lag) / whole > 0.2 else { return nil }
        // The exact length, and where the beats land, by laying a row of beats over the last few seconds.
        func soft(_ p: Double) -> Float { let i = Int(p), f = Float(p - Double(i)); return i + 1 < c && i >= 0 ? x[i] * (1 - f) + x[i + 1] * f : 0 }
        var fit = (length: 0.0, back: 0.0, sum: Float(-1))
        for length in stride(from: Double(best.lag) - 1.5, through: Double(best.lag) + 1.5, by: 0.1) {
            let beats = Int((Double(c) - length - 2) / length)
            for back in stride(from: 0, to: length, by: 1) {
                var s: Float = 0
                for k in 0..<beats { let p = Double(c - 1) - back - Double(k) * length; s += soft(p) + 0.5 * (soft(p - 1) + soft(p + 1)) }
                s /= Float(max(beats, 1))
                if s > fit.sum { fit = (length, back, s) }
            }
        }
        // Plain hiss gets up to 6.6 by luck; made-up songs get 26 or more.
        guard fit.sum > 8 * x.reduce(0, +) / Float(c) else { return nil }
        // A sound is noticed one step after it starts, on average half of one.
        return Beat(length: fit.length * Self.step, at: end - (Double(n) / Double(hop) + fit.back + 0.5) * Self.step)
    }
}

/// Hears one app's sound, only to find the beat. Nothing is recorded. macOS asks first; if the answer is no, all it hears is silence.
final class MusicEar: @unchecked Sendable {
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown), proc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "local.codecat.beat", qos: .utility)

    init?(_ sounds: [AudioObjectID], heard: @escaping @MainActor @Sendable (Beat?) -> Void) {
        guard !sounds.isEmpty else { return nil }
        let d = CATapDescription(monoMixdownOfProcesses: sounds)
        d.isPrivate = true
        d.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(d, &tap) == noErr else { return nil }
        var f = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size), what = Calls.address(kAudioTapPropertyFormat)
        guard AudioObjectGetPropertyData(tap, &what, 0, nil, &size, &f) == noErr, f.mSampleRate > 0, f.mFormatFlags & kAudioFormatFlagIsFloat != 0, f.mBitsPerChannel == 32 else { stop(); return nil }
        let setup: [String: Any] = [kAudioAggregateDeviceNameKey: "Code Cat", kAudioAggregateDeviceUIDKey: "local.codecat.\(UUID().uuidString)",
                                    kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: true,
                                    kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString]]]
        guard AudioHardwareCreateAggregateDevice(setup as CFDictionary, &device) == noErr else { stop(); return nil }
        let rate = f.mSampleRate, wide = max(1, Int(f.mChannelsPerFrame)), finder = BeatFinder(rate: rate), late = Self.speakerDelay()
        var nextLook = 0.0
        let ok = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, when, _, _ in
            guard let b = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).first, let p = b.mData?.assumingMemoryBound(to: Float.self) else { return }
            let count = Int(b.mDataByteSize) / 4, t = AVAudioTime.seconds(forHostTime: when.pointee.mHostTime) + late
            let step = f.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0 ? 1 : wide
            finder.add(stride(from: 0, to: count, by: step).lazy.map { p[$0] }, at: t, rate: rate)
            guard t > nextLook || t < nextLook - 2 else { return }
            nextLook = t + 0.5
            let beat = finder.look()
            Task { @MainActor in heard(beat) }
        }
        guard ok == noErr, AudioDeviceStart(device, proc) == noErr else { stop(); return nil }
    }

    func stop() {
        if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc); self.proc = nil }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device); device = AudioObjectID(kAudioObjectUnknown) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = AudioObjectID(kAudioObjectUnknown) }
    }
    deinit { stop() }

    /// How long the speakers take to play what they're given. Wireless ones can be noticeably late.
    private static func speakerDelay() -> Double {
        var out = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size), a = Calls.address(kAudioHardwarePropertyDefaultOutputDevice)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &out) == noErr else { return 0 }
        var rate = 0.0; size = 8; a = Calls.address(kAudioDevicePropertyNominalSampleRate)
        guard AudioObjectGetPropertyData(out, &a, 0, nil, &size, &rate) == noErr, rate > 0 else { return 0 }
        let frames = [kAudioDevicePropertyLatency, kAudioDevicePropertySafetyOffset, kAudioDevicePropertyBufferFrameSize].reduce(0.0) { sum, s in
            var v: UInt32 = 0, n: UInt32 = 4, a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            return AudioObjectGetPropertyData(out, &a, 0, nil, &n, &v) == noErr ? sum + Double(v) : sum
        }
        return min(frames / rate, 0.5)
    }
}

/// Where she is in the music. One turn is two beats: her head goes to one side, then the other.
struct Groove {
    static let steady = 0.62                   // seconds per beat when the real one isn't known
    static let steps = 32
    var beats = 0.0, last: Double?
    var beat: Beat?
    var shown: Int?
    var eyesClosed = false, nextEyes = 8.0

    mutating func move(to t: Double) {
        let dt = min(max(t - (last ?? t), 0), 0.2)
        last = t
        beats += dt / (beat?.length ?? Self.steady)
        if let b = beat {                      // drift onto the music's beat rather than jump
            let off = (t - b.at) / b.length - beats
            beats += (off - off.rounded()) * min(1, dt * 4)
        }
        if beats >= nextEyes { eyesClosed.toggle(); nextEyes = (beats + .random(in: eyesClosed ? 6...12 : 8...20)).rounded() }
    }
    var step: Int { Int((beats / 2 - (beats / 2).rounded(.down)) * Double(Self.steps)) % Self.steps }
}

extension Sprites {
    /// Sitting, with the head tipped and dipped for one step of the music. Made from the sitting picture, so it works for any pet.
    func bob(_ step: Int, eyesClosed shut: Bool) -> CGImage {
        let phase = Double(step) / Double(Groove.steps) * 2 // in beats
        let lean = cos(.pi * phase), land = pow((1 + cos(2 * .pi * phase)) / 2, 2)
        let from = shut ? eyesClosed : frame(.idle, 0), w = from.width, h = from.height
        func canvas() -> CGContext? { CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) }
        guard let a = canvas(), let b = canvas() else { return from }
        a.draw(from, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let src = a.data?.assumingMemoryBound(to: UInt8.self), let dst = b.data?.assumingMemoryBound(to: UInt8.self) else { return from }
        let head = head, neck = (1 - head.minY) * Double(h), x0 = head.midX * Double(w), soft = Double(h) * 0.16
        for y in 0..<h {
            let up = min(max((neck + soft * 0.6 - Double(y)) / soft, 0), 1), much = up * up * (3 - 2 * up) // 0 at her chest, 1 at her head
            let angle = lean * 0.1 * much, s = sin(angle), c = cos(angle), dip = land * 0.024 * Double(h) * much
            for x in 0..<w {
                let dx = Double(x) - x0, dy = Double(y) - dip - neck
                let sx = x0 + dx * c + dy * s, sy = neck - dx * s + dy * c
                let ix = Int(sx.rounded(.down)), iy = Int(sy.rounded(.down))
                guard ix >= 0, iy >= 0, ix + 1 < w, iy + 1 < h else { continue }
                let fx = sx - Double(ix), fy = sy - Double(iy), i = (iy * w + ix) * 4, o = (y * w + x) * 4
                for k in 0..<4 {
                    let top = Double(src[i + k]) * (1 - fx) + Double(src[i + 4 + k]) * fx
                    let low = Double(src[i + w * 4 + k]) * (1 - fx) + Double(src[i + w * 4 + 4 + k]) * fx
                    dst[o + k] = UInt8(top * (1 - fy) + low * fy + 0.5)
                }
            }
        }
        return b.makeImage() ?? from
    }
}

extension Pet {
    /// Bobbing along, unless something else needs her.
    var isDancing: Bool { musicOn && !isCalm && waiting.isEmpty && home == nil && secondsAway() < 300 }

    func updateMusic(_ playing: Calls.Kind?) {
        musicOn = playing != nil
        if !musicOn { groove = Groove(); bobs = [:] }
        // Only listens while she's really dancing.
        guard isDancing, !dozing, store.bool(forKey: "beat"), pretendCall == nil, testClock == nil, case .music(let path)? = playing else {
            ear = nil; earFor = nil; groove.beat = nil
            return
        }
        guard let app = Bundle(path: path)?.bundleIdentifier else { return }
        let sounds = Music.sounds(of: app).map(\.id).sorted()
        guard sounds != earFor else { return }
        earFor = sounds
        ear = MusicEar(sounds) { [weak self] in self?.groove.beat = $0 }
    }

    func dance(_ t: Double) {
        groove.move(to: t)
        let i = groove.step + (groove.eyesClosed ? Groove.steps : 0)
        guard i != groove.shown else { return }
        groove.shown = i
        let picture = bobs[i] ?? sprites.bob(groove.step, eyesClosed: groove.eyesClosed)
        bobs[i] = picture
        show(picture)
    }
}
