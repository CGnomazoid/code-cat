import Foundation

/// A single warm model for repeated taps. Each recognition takes exclusive
/// ownership while awaiting audio, so a cancelled stream cannot reset a new one.
actor LocalSpeech {
    static let shared = LocalSpeech()
    private var idle: Model?

    private static func check(_ status: transcribe_status) throws {
        guard status == TRANSCRIBE_OK else {
            throw Dictation.Problem(errorDescription: String(cString: transcribe_status_string(Int32(status.rawValue))))
        }
    }

    private final class Model {
        let choice: DictationEngine
        let handle: OpaquePointer

        init(_ choice: DictationEngine) throws {
            self.choice = choice
            if choice == .tiny {
                guard let dir = Bundle.main.resourceURL,
                      let loaded = tinyasr_load_file(dir.appending(path: "en-ru-uk.tzf").path,
                                                     dir.appending(path: "silero_vad.onnx").path, nil, 0)
                else { throw Dictation.Problem(errorDescription: "Couldn’t load TinyASR") }
                handle = loaded
                tinyasr_set_threads(loaded, 4)
            } else {
                guard let file = choice.download?.file else { throw URLError(.fileDoesNotExist) }
                var loaded: OpaquePointer?
                try LocalSpeech.check(transcribe_open(file.path, nil, nil, &loaded))
                guard let loaded else { throw Dictation.Problem(errorDescription: "Couldn’t load model") }
                handle = loaded
            }
        }

        deinit {
            if choice == .tiny { tinyasr_free(handle) }
            else { transcribe_session_free(handle) }
        }
    }

    func release() { idle = nil }

    func transcribe(_ choice: DictationEngine, stream: AsyncStream<[Float]>, vocabulary: String,
                    update: @MainActor @Sendable (String) -> Void) async throws {
        try Task.checkCancellation()
        if idle?.choice != choice { idle = nil }
        let model = try idle ?? Model(choice)
        idle = nil
        let handle = model.handle
        var tiny: OpaquePointer?
        var transcript = TinyTranscript()
        var audio = [Float]()
        var previous = ""
        defer {
            if let tiny { tinyasr_session_free(tiny) }
            else if choice.live && choice != .tiny { transcribe_stream_reset(handle) }
            if idle == nil { idle = model }
        }
        if choice == .tiny {
            tiny = tinyasr_session_new(handle, "en", nil, 4, 0, nil, 0)
            guard let tiny else { throw Dictation.Problem(errorDescription: "Couldn’t start TinyASR") }
            if !vocabulary.isEmpty { tinyasr_session_set_context(tiny, vocabulary, nil, nil, 0) }
        } else if choice.live {
            try Self.check(choice == .nemotron ? cat_nemotron_begin(handle) : cat_begin(handle))
        }

        for await samples in stream {
            try Task.checkCancellation()
            guard !samples.isEmpty else { continue }
            if !choice.live {
                audio.append(contentsOf: samples)
                continue
            }
            let words: String? = try samples.withUnsafeBufferPointer { buffer in
                if let tiny {
                    return try transcript.consume(tinyasr_session_push(tiny, buffer.baseAddress, buffer.count))
                }
                var snapshot: UnsafePointer<CChar>?
                try Self.check(cat_step(handle, buffer.baseAddress, Int32(buffer.count), &snapshot))
                return snapshot.map { String(cString: $0) }
            }
            if let words, !words.isEmpty, words != previous {
                previous = words
                await update(words)
            }
        }
        try Task.checkCancellation()
        let result: String
        if let tiny {
            _ = try transcript.consume(tinyasr_session_finish(tiny))
            result = transcript.committed
        } else {
            var final: UnsafePointer<CChar>?
            if choice.live {
                try Self.check(cat_step(handle, nil, 0, &final))
            } else {
                guard !audio.isEmpty, let count = Int32(exactly: audio.count) else {
                    throw Dictation.Problem(errorDescription: "Invalid recording length")
                }
                try Self.check(transcribe_run(handle, audio, count, nil))
                final = transcribe_full_text(handle)
            }
            result = final.map { String(cString: $0) } ?? ""
        }
        try Task.checkCancellation()
        let words = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { throw Dictation.Problem(errorDescription: "No speech detected") }
        await update(words)
    }
}

private struct TinyTranscript {
    struct Word: Decodable { let text: String; let join: Bool? }
    struct Event: Decodable {
        let type: String
        let words, open, tail: [Word]?
    }
    var committed = ""

    private func append(_ words: [Word], to text: String) -> String {
        words.reduce(into: text) { value, word in
            if !value.isEmpty && word.join != true { value += " " }
            value += word.text
        }
    }

    mutating func consume(_ pointer: UnsafePointer<CChar>?) throws -> String? {
        guard let pointer else { throw Dictation.Problem(errorDescription: "TinyASR failed") }
        let events = try JSONDecoder().decode([Event].self, from: Data(bytes: pointer, count: strlen(pointer)))
        var display: String?
        for event in events {
            switch event.type {
            case "commit", "replace":
                committed = append(event.words ?? [], to: event.type == "replace" ? "" : committed)
                display = committed
            case "partial":
                display = append((event.open ?? []) + (event.tail ?? []), to: committed)
            default: break
            }
        }
        return display
    }
}
