import SwiftUI

/// "Change local model…" for Ollama: the models it has installed, the one in use, and a way to pick another.
/// Asks Ollama on this Mac (localhost), so it needs no permission. Used in Settings > Assistant and the welcome guide.
struct LocalModelMenu: View {
    @AppStorage("ollamaModel") private var chosen = ""
    @State private var models: [String] = []
    @State private var status: String?
    @State private var busy = false

    /// What answers: the one picked, or Ollama's first if that one is gone.
    private var current: String { models.contains(chosen) ? chosen : models.first ?? "" }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Local model")
                Text(status ?? current).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if models.isEmpty {
                Button(busy ? "Starting…" : "Start Ollama") { Task { await load(waking: true) } }.disabled(busy)
            } else {
                Menu("Change local model…") {
                    ForEach(models, id: \.self) { m in
                        Button { chosen = m } label: {
                            if m == current { Label(m, systemImage: "checkmark") } else { Text(m) }
                        }
                    }
                }
                .fixedSize()
            }
        }
        .task {
            if await Ollama.isAwake() { await load(waking: false) } else { status = "Ollama isn't running." }
        }
    }

    private func load(waking: Bool) async {
        busy = true; defer { busy = false }
        do {
            if waking { status = "Starting Ollama…"; try await Ollama.wake() }
            models = try await Ollama.models()
            status = models.isEmpty ? "No models yet. Get one in the Ollama app." : nil
            if !models.isEmpty, !models.contains(chosen) { chosen = models[0] }
        } catch { status = error.localizedDescription }
    }
}
