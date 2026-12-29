import Foundation

/// One saved conversation with your pet.
struct PetChat: Codable, Identifiable, Equatable {
    struct Turn: Codable, Equatable {
        var asked: String
        var answer: String
        var picture = false // the words only; pictures aren't kept
    }
    var id = UUID()
    var pet: String
    var date: Date
    var turns: [Turn]

    var title: String {
        let s = (turns.first?.asked ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return s.count > 36 ? String(s.prefix(35)) + "…" : s
    }
}

/// Every conversation from "Talk to Aster", newest first. Kept in one file on this Mac and nowhere else.
@MainActor
final class PetChats {
    static let most = 30, longest = 100
    private struct Saved: Codable { var chats: [PetChat]; var current: UUID? }
    private var saved = Saved(chats: [])
    private let file: URL

    static let home = URL.applicationSupportDirectory.appending(path: "Code Cat/Chats.json")

    init(file: URL) {
        self.file = file
        guard let d = try? Data(contentsOf: file) else { return }
        if let s = try? JSONDecoder().decode(Saved.self, from: d) { saved = s; return }
        // Unreadable: set aside, so the next save doesn't write over it.
        try? FileManager.default.moveItem(at: file, to: file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json"))
    }

    var all: [PetChat] { saved.chats }

    /// The one that carries on with this pet, or nil when the next question starts a new one.
    func current(for pet: String) -> PetChat? { saved.chats.first { $0.id == saved.current && $0.pet == pet } }

    func add(_ turn: PetChat.Turn, to pet: String) {
        var c = current(for: pet) ?? PetChat(pet: pet, date: .now, turns: [])
        c.turns = Array((c.turns + [turn]).suffix(Self.longest))
        c.date = .now
        saved.chats = Array(([c] + saved.chats.filter { $0.id != c.id }).prefix(Self.most))
        saved.current = c.id
        save()
    }

    /// The next question starts a new conversation. The old one stays in the list.
    func startNew() { saved.current = nil; save() }

    /// Goes back to an earlier one, with whichever pet is out now.
    func open(_ id: UUID, with pet: String) {
        guard let i = saved.chats.firstIndex(where: { $0.id == id }) else { return }
        saved.chats[i].pet = pet
        saved.current = id
        save()
    }

    func delete(_ id: UUID) {
        saved.chats.removeAll { $0.id == id }
        if saved.current == id { saved.current = nil }
        save()
    }

    func deleteAll() { saved = Saved(chats: []); save() }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: file, options: .atomic)
        } catch { record.error("chats: \(error.localizedDescription, privacy: .public)") }
    }
}

/// What can be typed in the text box instead of a question, when the answer would show in her bubble.
enum SlashCommand {
    case new, exit

    init?(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard t.hasPrefix("/") else { return nil }
        switch t.dropFirst().trimmingCharacters(in: .whitespaces) {
        case "new", "clear": self = .new
        case "exit": self = .exit
        default: return nil
        }
    }
}
