import Foundation
import CryptoKit
import Observation

enum DictationEngine: String, CaseIterable {
    case apple, tiny, parakeet, nemotron, ultra, whisper
    static let key = "dictationEngine"

    static func selected(_ store: UserDefaults) -> Self {
        if let id = store.string(forKey: key), let choice = Self(rawValue: id) { return choice }
        return store.bool(forKey: "useParakeet") ? .parakeet : .apple
    }

    var title: String {
        switch self {
        case .apple: "Apple Speech"
        case .tiny: "TinyASR"
        case .parakeet: "Parakeet Unified"
        case .nemotron: "Nemotron Speech"
        case .ultra: "Parakeet Ultra"
        case .whisper: "Whisper base.en"
        }
    }
    var live: Bool { self != .ultra && self != .whisper }

    struct Download {
        let name, revision, hash: String
        let size: Int
        var filename: String { name + (name.contains("unified") ? "-Q4_K_M" : "-Q8_0") + ".gguf" }
        var url: URL {
            URL(string: "https://huggingface.co/handy-computer/\(name)-gguf/resolve/\(revision)/\(filename)")!
        }
        // Retain the previously downloaded Unified model.
        var file: URL { URL.applicationSupportDirectory.appending(path: "Code Cat/Parakeet/\(filename)") }
    }

    var download: Download? {
        switch self {
        case .apple, .tiny: nil
        case .parakeet:
            Download(name: "parakeet-unified-en-0.6b", revision: "843b1b175ace04f5a89d379c79e2518c0d065b25",
                     hash: "a8bf3de2b393bd14ead5a858c3748d5e3b07a20fdeabdd3b498fba4f463fa929", size: 477274496)
        case .nemotron:
            Download(name: "nemotron-speech-streaming-en-0.6b", revision: "7df420cc3fb915a3b334560dac712af44fc41ef5",
                     hash: "90d8c89714cd31efc88be62a40c6b2bea57e0cc2063af1ffe2c28f1a228ca110", size: 729650176)
        case .ultra:
            Download(name: "parakeet-ultra", revision: "a1539be1b849ea7463b88343e5277b373d0c4ea9",
                     hash: "007a59761e9258779f189df396b50d12b83bb5b79e66df4b955c230d2f2a0a59", size: 740363168)
        case .whisper:
            Download(name: "whisper-base.en", revision: "0dd374130837de419035c77d76440aad61ca135c",
                     hash: "3b46ca40bccbf7609c68d88a36d96077a04ca7c87f2060ede06f129fac3e7652", size: 84886208)
        }
    }

    var installed: Bool {
        guard let download else { return true }
        return (try? download.file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == download.size
    }

    func prepare() async throws {
        guard let download, !installed else { return }
        let (file, response) = try await URLSession.shared.download(from: download.url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == download.hash else { throw Dictation.Problem(errorDescription: "Model verification failed") }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: download.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: download.file, options: .atomic)
    }
}

@MainActor @Observable
final class DictationSetup {
    static let shared = DictationSetup()
    private(set) var loading = Set<DictationEngine>()
    private(set) var errors: [DictationEngine: String] = [:]

    func start(_ choice: DictationEngine) {
        guard !choice.installed, loading.insert(choice).inserted else { return }
        errors[choice] = nil
        Task {
            defer { loading.remove(choice) }
            do { try await choice.prepare() }
            catch { errors[choice] = error.localizedDescription }
        }
    }
}
