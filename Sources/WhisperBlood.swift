import Foundation

enum WhisperBlood {
    static let key = "useWhisperBlood"
    private static let home = URL.applicationSupportDirectory.appending(path: "Code Cat/whisper.blood")
    private static let binary = home.appending(path: "whisper_blood")
    private static let model = home.appending(path: "ggml-base.en.bin")

    static var installed: Bool {
        FileManager.default.isExecutableFile(atPath: binary.path) &&
        FileManager.default.isReadableFile(atPath: model.path)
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
