import Foundation

/// A single warm TinyASR model for repeated taps. Each recognition takes exclusive
/// ownership while awaiting audio, so a cancelled stream cannot touch a new one.
actor LocalSpeech {
    static let shared = LocalSpeech()
    private var idle: Model?

    private final class Model {
        let handle: OpaquePointer

        init() throws {
            guard DictationEngine.tiny.installed else {
                throw Dictation.Problem(errorDescription: "Download TinyASR in Settings > Voice Mode")
            }
            let modelPath = DictationEngine.tinyModelFile.path
            let vadPath = DictationEngine.tinyVADFile.path
            var err = [CChar](repeating: 0, count: 512)
            guard let loaded = tinyasr_load_file(modelPath, vadPath, &err, err.count) else {
                let reason = String(cString: err).trimmingCharacters(in: .whitespacesAndNewlines)
                throw Dictation.Problem(errorDescription: reason.isEmpty ? "Couldn’t load TinyASR" : reason)
            }
            handle = loaded
            tinyasr_set_threads(loaded, 4)
        }

        deinit {
            tinyasr_free(handle)
        }
    }

    func release() { idle = nil }

    func transcribe(
        stream: AsyncStream<[Float]>,
        vocabulary: String,
        update: @MainActor @Sendable (String) -> Void,
        endOfTurn: (@MainActor @Sendable () -> Void)? = nil
    ) async throws {
        try Task.checkCancellation()
        let model = try idle ?? Model()
        idle = nil
        let handle = model.handle
        var err = [CChar](repeating: 0, count: 512)
        guard let session = tinyasr_session_new(handle, "en", nil, 4, 0, &err, err.count) else {
            idle = model
            let reason = String(cString: err).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Dictation.Problem(errorDescription: reason.isEmpty ? "Couldn’t start TinyASR" : reason)
        }
        defer {
            tinyasr_session_free(session)
            if idle == nil { idle = model }
        }
        let trimmedVocab = vocabulary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedVocab.isEmpty {
            tinyasr_session_set_context(session, trimmedVocab, nil, nil, 0)
        }

        var transcript = TinyTranscript()
        var previous = ""
        for await samples in stream {
            try Task.checkCancellation()
            guard !samples.isEmpty else { continue }
            let event: TinyTranscript.Output = try samples.withUnsafeBufferPointer { buffer in
                try transcript.consume(tinyasr_session_push(session, buffer.baseAddress, buffer.count))
            }
            if let words = event.display, !words.isEmpty, words != previous {
                previous = words
                await update(words)
            }
            if event.endOfTurn, !previous.isEmpty {
                await endOfTurn?()
            }
        }
        try Task.checkCancellation()
        _ = try transcript.consume(tinyasr_session_finish(session))
        try Task.checkCancellation()
        let words = transcript.committed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { throw Dictation.Problem(errorDescription: "No speech detected") }
        await update(words)
    }
}

private struct TinyTranscript {
    struct Word: Decodable { let text: String; let join: Bool? }
    struct Event: Decodable {
        let type: String
        let words, open, tail: [Word]?
        let p: Double?
    }
    struct Output {
        var display: String?
        var endOfTurn = false
    }
    var committed = ""

    private func append(_ words: [Word], to text: String) -> String {
        words.reduce(into: text) { value, word in
            if !value.isEmpty && word.join != true { value += " " }
            value += word.text
        }
    }

    mutating func consume(_ pointer: UnsafePointer<CChar>?) throws -> Output {
        guard let pointer else { throw Dictation.Problem(errorDescription: "TinyASR failed") }
        let events = try JSONDecoder().decode([Event].self, from: Data(bytes: pointer, count: strlen(pointer)))
        var output = Output()
        for event in events {
            switch event.type {
            case "commit", "replace":
                committed = append(event.words ?? [], to: event.type == "replace" ? "" : committed)
                output.display = committed
            case "partial":
                output.display = append((event.open ?? []) + (event.tail ?? []), to: committed)
            case "eou":
                if (event.p ?? 0) > 0.5 { output.endOfTurn = true }
            default: break
            }
        }
        return output
    }
}
