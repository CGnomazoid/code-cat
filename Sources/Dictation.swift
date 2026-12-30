import AVFoundation
import Speech

/// On-device speech to text. All engines consume the microphone stream in memory.
@MainActor
final class Dictation {
    /// Everything heard so far, replaced as the engine refines it.
    var onText: (String) -> Void = { _ in }
    var onStop: (Error?) -> Void = { _ in }
    /// The microphone is on: what's said from now on counts.
    var onReady: () -> Void = {}
    private(set) var listening = false

    var onTranscribing: () -> Void = {}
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
        job = Task { [weak self] in
            var problem: Error?
            do {
                try Task.checkCancellation()
                if choice != .apple { try await self?.runLocal(choice, file: file, vocabulary: vocabulary) }
                else { try await self?.run(file: file) }
            } catch { problem = error }
            guard !Task.isCancelled else { return }
            self?.stop(problem)
        }
    }

    // A mic tap flushes the final words. Typing or closing cancels pending updates.
    func finish() {
        guard let recording else { return stop() }
        stopMicrophone()
        recording.finish()
        self.recording = nil
        onTranscribing()
    }

    private func stopMicrophone() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop(); engine = nil
    }

    func stop(_ problem: Error? = nil) {
        guard listening else { return }
        listening = false
        job?.cancel(); job = nil
        input?.finish(); input = nil
        recording?.finish(); recording = nil
        stopMicrophone()
        onStop(problem)
    }

    private func run(file: URL?) async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
            throw Problem(errorDescription: "Dictation doesn't support this language")
        }
        let ears = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        // First use only: macOS may need to fetch its own speech model.
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [ears]) { try await install.downloadAndInstall() }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [ears]) else {
            throw Problem(errorDescription: "No usable audio format")
        }
        try Task.checkCancellation()

        let analyzer = SpeechAnalyzer(modules: [ears])
        let (stream, feed) = AsyncStream<AnalyzerInput>.makeStream()
        input = feed
        let consume: @Sendable (AVAudioPCMBuffer) -> Void = { feed.yield(AnalyzerInput(buffer: $0)) }
        if let file {
            try Self.play(file, as: format, consume: consume)
            feed.finish()
        } else { try listen(as: format, consume: consume) }
        onReady()
        try await analyzer.start(inputSequence: stream)
        if file != nil { try await analyzer.finalizeAndFinishThroughEndOfInput() }

        do {
            var settled = ""
            for try await r in ears.results {
                try Task.checkCancellation()
                let words = String(r.text.characters)
                onText((settled + words).trimmingCharacters(in: .whitespacesAndNewlines))
                if r.isFinal { settled += words }
            }
            try Task.checkCancellation()
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    private func runLocal(_ choice: DictationEngine, file: URL?, vocabulary: String) async throws {
        guard choice.installed else { throw Problem(errorDescription: "Check \(choice.title) in Advanced settings") }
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
            onReady()
        }
        try await LocalSpeech.shared.transcribe(choice, stream: stream, vocabulary: vocabulary) { [weak self] words in
            guard !Task.isCancelled else { return }
            self?.onText(words)
        }
    }

    private func listen(as format: AVAudioFormat, consume: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let e = AVAudioEngine()
        let mic = e.inputNode.outputFormat(forBus: 0)
        guard mic.sampleRate > 0, let convert = Self.converter(from: mic, to: format) else {
            throw Problem(errorDescription: "No microphone found")
        }
        e.inputNode.installTap(onBus: 0, bufferSize: 4096, format: mic) { @Sendable buffer, _ in
            if let b = convert(buffer) { consume(b) }
        }
        engine = e
        try e.start()
    }

    private static func play(_ file: URL, as format: AVAudioFormat, consume: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let f = try AVAudioFile(forReading: file)
        guard let convert = converter(from: f.processingFormat, to: format) else { throw Problem(errorDescription: "Can't convert file") }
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
