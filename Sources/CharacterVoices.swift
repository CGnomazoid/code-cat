import Foundation
import FluidAudio

@MainActor
final class CharacterVoices {
    private static let presets = [
        "Aster": "af_heart", "Maple": "af_bella", "Mochi": "af_nicole",
        "Pip": "af_sky", "Pinch": "am_fenrir", "Sprocket": "am_michael"
    ]

    static func voice(for pet: String?) -> String {
        guard let pet else { return presets["Aster"]! }
        let folder = URL(fileURLWithPath: pet).deletingLastPathComponent()
        if folder.deletingLastPathComponent().path == PetShelf.builtInFolder?.path,
           let preset = presets[folder.lastPathComponent] {
            return preset
        }
        // Swift's hashValue changes between launches. Use the saved sheet path instead.
        let choices = ["af_aoede", "af_kore", "af_nova", "af_sarah", "am_echo", "am_liam", "am_onyx", "am_puck"]
        let index = pet.utf8.reduce(0) { ($0 * 31 + Int($1)) % 65521 }
        return choices[index % choices.count]
    }

    private let engine = KokoroAneManager(version: .v3, foldedGenerator: false)
    private var loading = false
    private var ready = false

    func prepare() {
        guard !ready, !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                try await engine.initialize()
                ready = true
            } catch {
                NSLog("Kokoro initialization failed: %@", error.localizedDescription)
            }
        }
    }

    func render(_ text: String, voice: String) async -> Data? {
        guard ready, !Task.isCancelled else { return nil }
        do {
            return try await engine.synthesize(text: text, voice: voice)
        } catch {
            if !Task.isCancelled { NSLog("Kokoro playback failed: %@", error.localizedDescription) }
            return nil
        }
    }
}
