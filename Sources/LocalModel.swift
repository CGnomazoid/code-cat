import AppKit
import SwiftUI

/// Ollama's models for the pet: the one in use, "Change local model…", Unload Model, a "Think first" checkbox for
/// models that can reason before answering, and a recommended model to get. Asks Ollama on this Mac (localhost),
/// so it needs no permission. Settings > Assistant shows every model as a row; the welcome guide shows the menu.
struct LocalModelMenu: View {
    /// Every installed model on its own row, with its Think first checkbox. Off for the compact menu.
    var list = false
    @AppStorage("ollamaModel") private var chosen = ""
    @State private var models: [String] = []
    @State private var thinkers: Set<String> = []
    @State private var thinks: [String: Bool] = OllamaThinking.all()
    @State private var status: String?
    @State private var busy = false
    @State private var inMemory: [String] = []
    @State private var unloaded = false

    /// What answers: the one picked, or Ollama's first if that one is gone.
    private var current: String { models.contains(chosen) ? chosen : models.first ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Local model")
                    Text(status ?? current).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                if models.isEmpty {
                    Button(busy ? "Starting…" : "Start Ollama") { Task { await load(waking: true) } }.disabled(busy)
                } else {
                    if inMemory.contains(current) {
                        Button("Unload Model") { Task { try? await Ollama.unload(current); inMemory = await Ollama.loaded(); unloaded = true } }
                            .help("Frees the memory \(current) is using. It loads again the next time you ask.")
                    } else if unloaded { Text("Unloaded").font(.caption).foregroundStyle(.secondary) }
                    if !list {
                        Menu("Change local model…") {
                            ForEach(models, id: \.self) { m in
                                Button { chosen = m } label: { if m == current { Label(m, systemImage: "checkmark") } else { Text(m) } }
                            }
                        }
                        .fixedSize()
                    }
                }
            }
            if list {
                ForEach(models, id: \.self) { m in row(m) }
            } else if thinkers.contains(current) {
                thinkBox(current)
            }
            if !models.contains(where: { $0.hasPrefix(Recommended.name) }) {
                RecommendedModel(empty: models.isEmpty && status != "Ollama isn't running.")
            }
        }
        .task {
            if await Ollama.isAwake() { await load(waking: false) } else { status = "Ollama isn't running." }
            // Whether it's in memory changes as she answers, so look now and then.
            while !Task.isCancelled {
                let now = await Ollama.loaded()
                if now != inMemory { inMemory = now; if now.contains(current) { unloaded = false } }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// One installed model: pick it, and let it think first if it can.
    private func row(_ m: String) -> some View {
        HStack(spacing: 8) {
            Button { chosen = m } label: {
                HStack(spacing: 6) {
                    Image(systemName: m == current ? "checkmark.circle.fill" : "circle").foregroundStyle(m == current ? Color.accentColor : .secondary)
                    Text(m).lineLimit(1)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(m == current ? .isSelected : [])
            Spacer()
            if thinkers.contains(m) { thinkBox(m) }
        }
    }

    private func thinkBox(_ m: String) -> some View {
        Toggle("Think first", isOn: Binding(get: { thinks[m] ?? false }, set: { thinks[m] = $0; OllamaThinking.set($0, for: m) }))
            .toggleStyle(.checkbox)
            .help("The model reasons before it answers. Slower, but better on harder questions. She says \"Let me think about that…\" meanwhile.")
    }

    private func load(waking: Bool) async {
        busy = true; defer { busy = false }
        do {
            if waking { status = "Starting Ollama…"; try await Ollama.wake() }
            models = try await Ollama.models()
            thinkers = await Ollama.thinkers()
            status = models.isEmpty ? "No models yet. Get one in the Ollama app." : nil
            if !models.isEmpty, !models.contains(chosen) { chosen = models[0] }
        } catch { status = error.localizedDescription }
    }
}

/// Which models think before answering. Off unless they turned it on for that model.
enum OllamaThinking {
    private static let key = "ollamaThink"
    static func all(_ store: UserDefaults = DesktopApp.settings) -> [String: Bool] { store.dictionary(forKey: key) as? [String: Bool] ?? [:] }
    static func isOn(_ model: String, _ store: UserDefaults = DesktopApp.settings) -> Bool { all(store)[model] ?? false }
    static func set(_ on: Bool, for model: String, _ store: UserDefaults = DesktopApp.settings) {
        var a = all(store); a[model] = on; store.set(a, forKey: key)
    }
}

/// A small, quick model for simple questions that can also use tools (for people who set up web search in Ollama)
/// and look at screenshots. Qwen 3.5 4B: about a 4 GB download, fine on any Apple silicon Mac, and widely used.
enum Recommended {
    static let name = "qwen3.5:4b"
    static let page = URL(string: "https://ollama.com/library/qwen3.5:4b")!
}

struct RecommendedModel: View {
    /// Nothing installed yet, so this is the way to get started.
    var empty = false
    var name = Recommended.name
    var page = Recommended.page
    var about: String?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Recommended").font(.caption.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.primary.opacity(0.08), in: .capsule)
                Link(name, destination: page).font(.callout.weight(.medium))
            }
            Text(about ?? (empty ? "To start, paste this into Terminal. It's quick, can look at screenshots, and can use tools like web search if you set them up in Ollama."
                       : "Quick for simple questions, can look at screenshots, and can use tools like web search if you set them up in Ollama."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text("ollama pull \(name)").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Spacer(minLength: 4)
                Button(copied ? "Copied" : "Copy Pull Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("ollama pull \(name)", forType: .string)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                }
                .controlSize(.small)
            }
        }
        .padding(.top, 2)
    }
}
