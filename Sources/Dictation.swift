import AVFoundation
import Speech

/// On-device speech to text. All engines consume the microphone stream in memory.
@MainActor
final class Dictation {
    /// Everything heard so far, replaced as the engine refines it.
    var onText: (String) -> Void = { _ in }
    var onStop: (Error?) -> Void = { _ in }
    /// The microphone is on: what's said from now on counts.
    var onLevel: ((CGFloat) -> Void)?
    var onReady: () -> Void = {}
    /// The engine thinks the speaker finished a turn (optional, used by voice mode).
    var onEndOfTurn: () -> Void = {}
    var onTranscribing: () -> Void = {}
    private(set) var listening = false

    private var activeSession: UUID?
    private var recording: AsyncStream<[Float]>.Continuation?
    private var engine: AVAudioEngine?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var job: Task<Void, Never>?

    struct Problem: LocalizedError { let errorDescription: String? }

    static func microphoneAllowed() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    /// `file` stands in for the microphone in the self-check.
    func start(file: URL? = nil, choice: DictationEngine = .apple, vocabulary: String = "") {
        guard !listening else { return }
        listening = true
        let session = UUID()
        activeSession = session
        job = Task { [weak self] in
            var problem: Error?
            do {
                try Task.checkCancellation()
                if choice == .tiny {
                    try await self?.runLocal(session: session, file: file, vocabulary: vocabulary)
                } else {
                    try await self?.run(session: session, file: file)
                }
            } catch { problem = error }
            guard !Task.isCancelled, self?.activeSession == session else { return }
            self?.stop(problem)
        }
    }

    // A mic tap flushes the final words. Typing, sending or closing cancels pending updates.
    func finish() {
        guard let recording else { return stop() }
        stopMicrophone()
        recording.finish()
        self.recording = nil
        onTranscribing()
    }

    private func stopMicrophone() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    func stop(_ problem: Error? = nil) {
        let wasListening = listening
        activeSession = nil
        listening = false
        job?.cancel()
        job = nil
        input?.finish()
        input = nil
        recording?.finish()
        recording = nil
        stopMicrophone()
        if wasListening { onStop(problem) }
    }

    private func isCurrent(_ session: UUID) -> Bool {
        !Task.isCancelled && activeSession == session
    }

    private func run(session: UUID, file: URL?) async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
            throw Problem(errorDescription: "Dictation doesn't support this language")
        }
        let ears = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        // First use only: macOS may need to fetch its own speech model.
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [ears]) {
            try await install.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [ears]) else {
            throw Problem(errorDescription: "No usable audio format")
        }
        guard isCurrent(session) else { return }

        let analyzer = SpeechAnalyzer(modules: [ears])
        let (stream, feed) = AsyncStream<AnalyzerInput>.makeStream()
        input = feed
        let consume: @Sendable (AVAudioPCMBuffer) -> Void = { feed.yield(AnalyzerInput(buffer: $0)) }
        if let file {
            try Self.play(file, as: format, consume: consume)
            feed.finish()
        } else {
            try listen(as: format, consume: consume)
        }
        guard isCurrent(session) else {
            stopMicrophone()
            feed.finish()
            return
        }
        onReady()
        try await analyzer.start(inputSequence: stream)
        if file != nil { try await analyzer.finalizeAndFinishThroughEndOfInput() }

        do {
            var settled = ""
            for try await r in ears.results {
                guard isCurrent(session) else {
                    await analyzer.cancelAndFinishNow()
                    return
                }
                let words = String(r.text.characters)
                let combined = (settled + words).trimmingCharacters(in: .whitespacesAndNewlines)
                onText(combined)
                if r.isFinal {
                    settled += words
                    if !combined.isEmpty { onEndOfTurn() }
                }
            }
            guard isCurrent(session) else { return }
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    private func runLocal(session: UUID, file: URL?, vocabulary: String) async throws {
        guard DictationEngine.tiny.installed else {
            throw Problem(errorDescription: "Download TinyASR in Advanced settings")
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let (stream, feed) = AsyncStream<[Float]>.makeStream()
        let consume: @Sendable (AVAudioPCMBuffer) -> Void = { buffer in
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            feed.yield(Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))))
        }
        if let file {
            try Self.play(file, as: format, consume: consume)
            feed.finish()
        } else {
            recording = feed
            try listen(as: format, consume: consume)
            guard isCurrent(session) else {
                stopMicrophone()
                feed.finish()
                return
            }
            onReady()
        }
        try await LocalSpeech.shared.transcribe(
            stream: stream,
            vocabulary: vocabulary,
            update: { [weak self] words in
                guard let self, self.isCurrent(session) else { return }
                self.onText(words)
            },
            endOfTurn: { [weak self] in
                guard let self, self.isCurrent(session) else { return }
                self.onEndOfTurn()
            }
        )
    }

    private func listen(as format: AVAudioFormat, consume: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let e = AVAudioEngine()
        let mic = e.inputNode.outputFormat(forBus: 0)
        guard mic.sampleRate > 0, let convert = Self.converter(from: mic, to: format) else {
            throw Problem(errorDescription: "No microphone found")
        }
        let session = activeSession
        let meter = onLevel != nil
        e.inputNode.installTap(onBus: 0, bufferSize: 4096, format: mic) { @Sendable [weak self] buffer, _ in
            if meter, let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                let count = Int(buffer.frameLength)
                var power: Float = 0
                for index in 0..<count { power += samples[index] * samples[index] }
                let level = CGFloat(min(1, sqrt(power / Float(count)) * 9))
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.activeSession == session else { return }
                    self.onLevel?(level)
                }
            }
            if let b = convert(buffer) { consume(b) }
        }
        engine = e
        try e.start()
    }

    private static func play(_ file: URL, as format: AVAudioFormat, consume: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let f = try AVAudioFile(forReading: file)
        guard let convert = converter(from: f.processingFormat, to: format) else {
            throw Problem(errorDescription: "Can't convert file")
        }
        while f.framePosition < f.length, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4096) {
            try f.read(into: b)
            if let c = convert(b) { consume(c) }
        }
    }

    nonisolated private static func converter(from: AVAudioFormat, to: AVAudioFormat) -> (@Sendable (AVAudioPCMBuffer) -> AVAudioPCMBuffer?)? {
        guard let c = AVAudioConverter(from: from, to: to) else { return nil }
        return { buffer in
            let room = AVAudioFrameCount(Double(buffer.frameLength) * to.sampleRate / from.sampleRate) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return nil }
            var used = false
            var err: NSError?
            c.convert(to: out, error: &err) { _, status in
                status.pointee = used ? .noDataNow : .haveData
                defer { used = true }
                return used ? nil : buffer
            }
            return err == nil && out.frameLength > 0 ? out : nil
        }
    }
}

/// Speaks replies aloud during hands-free voice mode.
@MainActor
final class VoiceSpeaker: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private let synth = AVSpeechSynthesizer()
    private let voices = CharacterVoices()
    private var rendering: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var activeUtterance: ObjectIdentifier?
    private var onDone: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    func prepare() {
        voices.prepare()
    }

    func speak(_ text: String, pet: String?, onDone: @escaping () -> Void) {
        stop()
        let cleaned = Self.plainSpeech(text)
        guard !cleaned.isEmpty else {
            onDone()
            return
        }
        self.onDone = onDone
        let voice = CharacterVoices.voice(for: pet)
        rendering = Task { [weak self, voices] in
            let audio = await voices.render(cleaned, voice: voice)
            guard !Task.isCancelled, let self else { return }
            self.rendering = nil
            if let audio, let player = try? AVAudioPlayer(data: audio) {
                player.delegate = self
                if player.play() {
                    self.player = player
                    return
                }
            }
            self.speakWithApple(cleaned)
        }
    }

    private func speakWithApple(_ cleaned: String) {
        let utterance = AVSpeechUtterance(string: cleaned)
        activeUtterance = ObjectIdentifier(utterance)
        synth.speak(utterance)
    }

    func stop() {
        rendering?.cancel()
        rendering = nil
        player?.stop()
        player = nil
        activeUtterance = nil
        onDone = nil
        if synth.isSpeaking || synth.isPaused {
            synth.stopSpeaking(at: .immediate)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == id else { return }
            self.finish()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }

    private func finish(_ utterance: AVSpeechUtterance) {
        guard activeUtterance == ObjectIdentifier(utterance) else { return }
        finish()
    }

    private func finish() {
        player = nil
        let callback = onDone
        activeUtterance = nil
        onDone = nil
        callback?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.finish(utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.finish(utterance) }
    }

    /// Strips basic Markdown so spoken replies sound natural.
    static func plainSpeech(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: #"```[\s\S]*?```"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^\s*#{1,6}\s*"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[*_`~]"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
