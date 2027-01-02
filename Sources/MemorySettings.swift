import SwiftUI

/// Settings > Memory: everything your pet remembers about you, to read, change, add to and delete.
struct MemorySettings: View {
    let memories: Memories
    let name: String
    @AppStorage(Memories.key) private var on = true
    @State private var new = ""
    @State private var problem: String?
    @State private var askToClear = false
    @State private var undo: MemoryNote?

    var body: some View {
        let g = Gender.current
        Form {
            Section {
                Toggle(isOn: $on) {
                    Text("Remember things about me")
                    Text("Tell \(name) something like “remember that I'm vegetarian” and \(g.she) knows it next time. \(g.She) also picks up things you mention, and shows you each one.")
                }
            } footer: {
                Text("This list stays on your Mac. Only Apple's built-in model uses it, when you talk with \(name). It's never sent to Claude, ChatGPT, Ollama or a server, and \(g.she) keeps words from it out of web searches unless you've said them in that chat.")
            }
            Section {
                if memories.all.isEmpty {
                    Text("Nothing yet.").foregroundStyle(.secondary)
                }
                ForEach(memories.all.reversed()) { n in
                    MemoryRow(note: n, save: { memories.edit(n.id, $0) }, delete: { undo = n; memories.delete(n.id) })
                }
                HStack {
                    TextField("Add something", text: $new, prompt: Text("Add something, like “I live in Denver”")).labelsHidden().onSubmit(add)
                    Button("Add", action: add).disabled(new.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
            } header: {
                Text("What \(name) remembers")
            } footer: {
                Text("Click one to change it. Please don't keep passwords here. Deleting one doesn't change your past chats; those are under the clock in \(g.hers) bubble.")
            }
            if !memories.all.isEmpty || undo != nil {
                Section {
                    HStack {
                        if let u = undo { Button("Undo Delete") { memories.restore(u); undo = nil } }
                        Spacer()
                        if !memories.all.isEmpty { Button("Forget Everything…", role: .destructive) { askToClear = true } }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .alert("Forget everything?", isPresented: $askToClear) {
            Button("Forget Everything", role: .destructive) { memories.deleteAll(); undo = nil }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\(name) will forget all \(memories.all.count == 1 ? "of it" : "\(memories.all.count) things"). This can't be undone.") }
    }

    private func add() {
        switch memories.add(new) {
        case .new: new = ""; problem = nil
        case .known: problem = "That one's already in the list."
        case .full: problem = "The list is full. Delete one first."
        case .empty: break
        }
    }
}

/// One thing she remembers. Plain words until it's clicked, so opening the page never puts the keyboard in one.
/// It saves as you type; cleared and left empty, it goes back to what it was.
private struct MemoryRow: View {
    let note: MemoryNote
    let save: (String) -> Void
    let delete: () -> Void
    @State private var text = ""
    @State private var editing = false
    @FocusState private var typing: Bool

    var body: some View {
        HStack {
            if editing {
                TextField("Memory", text: $text, axis: .vertical)
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .focused($typing)
                    .onSubmit { typing = false }
                    .onAppear { typing = true }
                    .onChange(of: text) { save(text) }
                    .onChange(of: typing) { if !typing { editing = false } }
            } else {
                Button { text = note.text; editing = true } label: {
                    Text(note.text).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Click to change")
                .accessibilityHint("Changes this")
            }
            Button("Delete", systemImage: "trash", action: delete)
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("Forget this")
                .accessibilityLabel("Forget “\(note.text)”")
        }
    }
}
