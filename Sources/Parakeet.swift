import Foundation
import CryptoKit
import Observation

enum Parakeet {
    static let key = "useParakeet"
    private static let home = URL.applicationSupportDirectory.appending(path: "Code Cat/Parakeet")
    private static let model = home.appending(path: "parakeet-unified-en-0.6b-Q4_K_M.gguf")

    static var installed: Bool {
        (try? model.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 477274496
    }

    static func prepare() async throws {
        guard !installed else { return }
        let url = URL(string: "https://huggingface.co/handy-computer/parakeet-unified-en-0.6b-gguf/resolve/843b1b175ace04f5a89d379c79e2518c0d065b25/parakeet-unified-en-0.6b-Q4_K_M.gguf")!
        let (file, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Dictation.Problem(errorDescription: "Couldn't download the Parakeet model.")
        }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == "a8bf3de2b393bd14ead5a858c3748d5e3b07a20fdeabdd3b498fba4f463fa929" else {
            throw Dictation.Problem(errorDescription: "The Parakeet model failed verification.")
        }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try data.write(to: model, options: .atomic)
    }

    // One session per utterance. Inference runs off the main actor and only
    // copied text crosses back to the UI. The native snapshot expires on feed.
    static func transcribe(_ stream: AsyncStream<[Float]>,
                           update: @MainActor @Sendable (String) -> Void) async throws {
        func check(_ status: transcribe_status) throws {
            guard status == TRANSCRIBE_OK else {
                throw Dictation.Problem(errorDescription: "Parakeet: " + String(cString: transcribe_status_string(Int32(status.rawValue))))
            }
        }
        var handle: OpaquePointer?
        try check(transcribe_open(model.path, nil, nil, &handle))
        guard let session = handle else { throw Dictation.Problem(errorDescription: "Couldn’t open Parakeet") }
        defer { transcribe_session_free(session) }
        try Task.checkCancellation()
        try check(cat_begin(session))
        var previous = ""
        for await samples in stream {
            try Task.checkCancellation()
            var snapshot: UnsafePointer<CChar>?
            try samples.withUnsafeBufferPointer {
                try check(cat_step(session, $0.baseAddress, Int32($0.count), &snapshot))
            }
            if let snapshot {
                let words = String(cString: snapshot).trimmingCharacters(in: .whitespacesAndNewlines)
                if !words.isEmpty && words != previous {
                    previous = words
                    await update(words)
                }
            }
        }
        try Task.checkCancellation()
        var final: UnsafePointer<CChar>?
        try check(cat_step(session, nil, 0, &final))
        guard let final else { throw Dictation.Problem(errorDescription: "No speech detected") }
        let words = String(cString: final).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { throw Dictation.Problem(errorDescription: "No speech detected") }
        await update(words)
    }
}

/// Keep the download alive when the user closes Settings.
@MainActor @Observable
final class ParakeetSetup {
    static let shared = ParakeetSetup()
    private(set) var downloading = false
    private(set) var problem: String?

    func start() {
        guard !downloading else { return }
        problem = nil
        guard !Parakeet.installed else { return }
        downloading = true
        Task {
            defer { downloading = false }
            do { try await Parakeet.prepare() }
            catch { problem = error.localizedDescription }
        }
    }
}
