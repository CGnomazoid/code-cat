import Foundation
import CryptoKit
import Observation

enum DictationEngine: String, CaseIterable {
    case apple, tiny
    static let key = "dictationEngine"
    static let tinyRevision = "c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
    static let modelDirectory = URL.applicationSupportDirectory.appending(path: "Code Cat/TinyASR")
    static let tinyModelFile = modelDirectory.appending(path: "en-ru-uk.tzf")
    static let tinyVADFile = modelDirectory.appending(path: "silero_vad.onnx")

    static func selected(_ store: UserDefaults) -> Self {
        if let id = store.string(forKey: key), let choice = Self(rawValue: id) { return choice }
        return .apple
    }

    var title: String {
        switch self {
        case .apple: "Apple Speech"
        case .tiny: "TinyASR"
        }
    }

    struct Asset {
        let remoteName: String
        let localName: String
        let sha256: String
        let compressedSize: Int
        let uncompressedSize: Int
        var url: URL {
            URL(string: "https://raw.githubusercontent.com/dkaraush/tinyasr/\(DictationEngine.tinyRevision)/models/\(remoteName)")!
        }
        var destination: URL { DictationEngine.modelDirectory.appending(path: localName) }
    }

    static let tinyAssets: [Asset] = [
        Asset(
            remoteName: "en-ru-uk.tzf.gz",
            localName: "en-ru-uk.tzf",
            sha256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53",
            compressedSize: 33_400_935,
            uncompressedSize: 38_257_705
        ),
        Asset(
            remoteName: "silero_vad.onnx.gz",
            localName: "silero_vad.onnx",
            sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13",
            compressedSize: 1_936_861,
            uncompressedSize: 2_204_103
        )
    ]

    static var tinyDownloadBytes: Int { tinyAssets.reduce(0) { $0 + $1.compressedSize } }

    var installed: Bool {
        switch self {
        case .apple: return true
        case .tiny:
            return Self.tinyAssets.allSatisfy { asset in
                (try? asset.destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) == asset.uncompressedSize
            }
        }
    }

    func prepare(progress: (@MainActor @Sendable (String) -> Void)? = nil) async throws {
        guard self == .tiny, !installed else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: Self.modelDirectory, withIntermediateDirectories: true)
        for (index, asset) in Self.tinyAssets.enumerated() {
            if (try? asset.destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) == asset.uncompressedSize {
                continue
            }
            try Task.checkCancellation()
            await progress?("Downloading TinyASR (\(index + 1)/\(Self.tinyAssets.count))…")
            let (archive, response) = try await URLSession.shared.download(from: asset.url)
            defer { try? fm.removeItem(at: archive) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            try Task.checkCancellation()
            await progress?("Verifying TinyASR (\(index + 1)/\(Self.tinyAssets.count))…")
            let digest = try Self.sha256(of: archive)
            guard digest == asset.sha256 else {
                throw Dictation.Problem(errorDescription: "TinyASR model verification failed")
            }
            try Task.checkCancellation()
            let tempOut = Self.modelDirectory.appending(path: ".\(asset.localName).\(UUID().uuidString).tmp")
            defer { try? fm.removeItem(at: tempOut) }
            try Self.gunzip(archive, to: tempOut)
            guard (try? tempOut.resourceValues(forKeys: [.fileSizeKey]).fileSize) == asset.uncompressedSize else {
                throw Dictation.Problem(errorDescription: "TinyASR model extraction failed")
            }
            try Task.checkCancellation()
            if fm.fileExists(atPath: asset.destination.path) {
                _ = try fm.replaceItemAt(asset.destination, withItemAt: tempOut)
            } else {
                try fm.moveItem(at: tempOut, to: asset.destination)
            }
        }
    }

    static func removeTinyModel() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: modelDirectory.path) {
            try fm.removeItem(at: modelDirectory)
        }
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            let chunk: Data? = try autoreleasepool {
                let data = try handle.read(upToCount: 1_048_576)
                return data?.isEmpty == false ? data : nil
            }
            guard let chunk else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func gunzip(_ archive: URL, to destination: URL) throws {
        let fm = FileManager.default
        guard fm.createFile(atPath: destination.path, contents: nil) else {
            throw Dictation.Problem(errorDescription: "Couldn’t write TinyASR model")
        }
        let outHandle = try FileHandle(forWritingTo: destination)
        defer { try? outHandle.close() }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        proc.arguments = ["-dc", archive.path]
        proc.standardOutput = outHandle
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw Dictation.Problem(errorDescription: "Couldn’t unpack TinyASR model")
        }
    }
}

@MainActor @Observable
final class DictationSetup {
    static let shared = DictationSetup()
    private(set) var loading = false
    private(set) var status = "Downloading TinyASR…"
    private(set) var error: String?
    private(set) var version = 0
    private var task: Task<Void, Never>?

    func start(_ choice: DictationEngine) {
        guard choice == .tiny, !choice.installed, task == nil else { return }
        error = nil
        loading = true
        status = "Downloading TinyASR…"
        task = Task {
            defer {
                loading = false
                task = nil
                version += 1
            }
            do {
                try await choice.prepare { text in
                    self.status = text
                }
            } catch is CancellationError {
                // User switched back or cancelled.
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        loading = false
    }

    func removeTinyModel() {
        cancel()
        error = nil
        Task { await LocalSpeech.shared.release() }
        do {
            try DictationEngine.removeTinyModel()
        } catch {
            self.error = error.localizedDescription
        }
        version += 1
    }
}
