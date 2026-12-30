import Foundation
import CryptoKit
import Observation

enum WhisperBlood {
    static let key = "useWhisperBlood"
    private static let home = URL.applicationSupportDirectory.appending(path: "Code Cat/whisper.blood")
    private static let binary = Bundle.main.bundleURL.appending(path: "Contents/Helpers/whisper_blood")
    private static let model = home.appending(path: "ggml-base.en.bin")

    static var installed: Bool {
        FileManager.default.isExecutableFile(atPath: binary.path) &&
        FileManager.default.isReadableFile(atPath: model.path)
    }

    static func prepare() async throws {
        guard !installed else { return }
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw Dictation.Problem(errorDescription: "This build is missing the Whisper engine.")
        }
        let url = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin")!
        let (file, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Dictation.Problem(errorDescription: "Couldn't download the Whisper model.")
        }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002" else {
            throw Dictation.Problem(errorDescription: "The Whisper model failed verification.")
        }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: model)
    }

    // Keep diagnostics separate from the transcript. A file avoids blocking on a full stdout pipe.
    @MainActor static func transcribe(_ wav: URL, using child: Process) async throws -> String {
        let transcript = wav.deletingLastPathComponent().appending(path: "text.txt")
        try Data().write(to: transcript)
        let output = try FileHandle(forWritingTo: transcript)
        defer { try? output.close() }
        child.executableURL = binary
        child.arguments = ["transcribe", model.path, wav.path]
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            child.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try child.run() }
            catch { continuation.resume(throwing: error) }
        }
        try Task.checkCancellation()
        guard status == 0 else { throw Dictation.Problem(errorDescription: "Whisper failed (exit \(status))") }
        let words = try String(contentsOf: transcript, encoding: .utf8)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !words.isEmpty else { throw Dictation.Problem(errorDescription: "No speech detected") }
        return words
    }
}

/// Keep the download alive when the user closes Settings.
@MainActor @Observable
final class WhisperSetup {
    static let shared = WhisperSetup()
    private(set) var downloading = false
    private(set) var problem: String?

    func start() {
        guard !downloading else { return }
        problem = nil
        guard !WhisperBlood.installed else { return }
        downloading = true
        Task {
            defer { downloading = false }
            do { try await WhisperBlood.prepare() }
            catch { problem = error.localizedDescription }
        }
    }
}
