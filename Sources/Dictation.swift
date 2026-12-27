import AVFoundation
import Speech

/// Speech to text with Apple's on-device engine. Nothing is recorded or uploaded.
@MainActor
final class Dictation {
    /// Everything heard so far, replaced as the engine refines it.
    var onText: (String) -> Void = { _ in }
    var onStop: (Error?) -> Void = { _ in }
    /// The microphone is on: what's said from now on counts.
    var onReady: () -> Void = {}
    private(set) var listening = false

    private var engine: AVAudioEngine?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var job: Task<Void, Never>?

    struct Problem: LocalizedError { let errorDescription: String? }

    static func microphoneAllowed() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    /// `file` stands in for the microphone in the self-check.
    func start(file: URL? = nil) {
        guard !listening else { return }
        listening = true
        job = Task { [weak self] in
            var problem: Error?
            do { try await self?.run(file: file) } catch { problem = error }
            guard !Task.isCancelled else { return }
            self?.stop(problem)
        }
    }

    func stop(_ problem: Error? = nil) {
        guard listening else { return }
        listening = false
        job?.cancel(); job = nil
        input?.finish(); input = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop(); engine = nil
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
        if let file { try Self.play(file, as: format, into: feed) } else { try listen(as: format, into: feed) }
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

    private func listen(as format: AVAudioFormat, into feed: AsyncStream<AnalyzerInput>.Continuation) throws {
        let e = AVAudioEngine()
        let mic = e.inputNode.outputFormat(forBus: 0)
        guard mic.sampleRate > 0, let convert = Self.converter(from: mic, to: format) else {
            throw Problem(errorDescription: "No microphone found")
        }
        e.inputNode.installTap(onBus: 0, bufferSize: 4096, format: mic) { @Sendable buffer, _ in
            if let b = convert(buffer) { feed.yield(AnalyzerInput(buffer: b)) }
        }
        engine = e
        try e.start()
    }

    private static func play(_ file: URL, as format: AVAudioFormat, into feed: AsyncStream<AnalyzerInput>.Continuation) throws {
        let f = try AVAudioFile(forReading: file)
        guard let convert = converter(from: f.processingFormat, to: format) else { throw Problem(errorDescription: "Can't convert file") }
        while f.framePosition < f.length, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4096) {
            try f.read(into: b)
            if let c = convert(b) { feed.yield(AnalyzerInput(buffer: c)) }
        }
        feed.finish()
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
