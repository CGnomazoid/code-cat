import Foundation
import FluidAudio

@MainActor
final class CharacterVoices {
    private static let presets = [
        "Aster": "af_heart", "Maple": "af_bella", "Mochi": "af_nicole",
        "Pip": "af_sky", "Pinch": "am_fenrir", "Sprocket": "am_michael"
    ]

    static let choices = [
        "af_aoede", "af_bella", "af_heart", "af_kore", "af_nicole", "af_nova", "af_sarah", "af_sky",
        "am_echo", "am_fenrir", "am_liam", "am_michael", "am_onyx", "am_puck"
    ]

    static func name(_ voice: String) -> String { String(voice.dropFirst(3)).capitalized }

    static func voice(for pet: String?, in store: UserDefaults) -> String {
        let saved = store.dictionary(forKey: "petVoices")?[pet ?? ""] as? String
        if let saved, choices.contains(saved) { return saved }
        return defaultVoice(for: pet)
    }

    static func save(_ voice: String, for pet: String?, in store: UserDefaults) {
        var saved = store.dictionary(forKey: "petVoices") ?? [:]
        saved[pet ?? ""] = voice
        store.set(saved, forKey: "petVoices")
    }

    private static func defaultVoice(for pet: String?) -> String {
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
    private var loading: Task<Bool, Never>?
    private(set) var prepared: Set<String> = []

    func prepare(_ voice: String) async -> Bool {
        if prepared.contains(voice) { return true }
        if let loading {
            guard await loading.value else { return false }
            return await prepare(voice)
        }
        let task = Task {
            defer { loading = nil }
            do {
                try await engine.initialize(preloadVoices: [voice])
                prepared.insert(voice)
                return true
            } catch {
                NSLog("Kokoro initialization failed: %@", error.localizedDescription)
                return false
            }
        }
        loading = task
        return await task.value
    }

    func render(_ text: String, voice: String) async -> Data? {
        guard prepared.contains(voice), !Task.isCancelled else { return nil }
        do {
            return try await engine.synthesize(text: text, voice: voice)
        } catch {
            if !Task.isCancelled { NSLog("Kokoro playback failed: %@", error.localizedDescription) }
            return nil
        }
    }
}
