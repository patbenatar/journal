import SwiftUI

/// A renewal's ideas (Settings → Renewals → Ideas; web:
/// components/RenewalIdeas.tsx). Each time the renewal comes up, one of them
/// comes with it, picked at random. One idea per field: Return starts the
/// next, and pasting several lines (a list from Notes) splits them into one
/// idea each, dropping list markers. Swipe one away to remove it.
struct RenewalIdeasView: View {
    let model: SettingsModel
    let renewal: Renewal

    struct Idea: Identifiable, Equatable {
        let id = UUID()
        var text: String
    }

    @State private var ideas: [Idea]
    @FocusState private var focused: UUID?
    /// The last line break handled: a multi-line field can hand over the same
    /// edit twice, which would split it twice.
    @State private var lastSplit: String?

    init(model: SettingsModel, renewal: Renewal) {
        self.model = model
        self.renewal = renewal
        _ideas = State(initialValue: renewal.inspirations.map { Idea(text: $0) })
    }

    var body: some View {
        List {
            Section {
                ForEach(Array(ideas.enumerated()), id: \.element.id) { index, idea in
                    TextField("An idea", text: Binding(get: { idea.text }, set: { edit(idea.id, $0) }), axis: .vertical)
                        .font(.serif(17))
                        .foregroundStyle(Color.ink)
                        .focused($focused, equals: idea.id)
                        .accessibilityLabel("Idea")
                        .accessibilityIdentifier("idea-\(index)")
                }
                .onDelete { offsets in
                    ideas.remove(atOffsets: offsets)
                    save()
                }
                Button("Add an idea", systemImage: "plus") { insert([""], after: ideas.last?.id) }
                    .accessibilityIdentifier("add-idea")
            } footer: {
                Text("One comes with it each time, picked at random. Paste a list into any idea to add them all at once.")
            }
            .listRowBackground(Color.surface)
        }
        .listStyle(.insetGrouped)
        .readableList()
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.base.ignoresSafeArea())
        .navigationTitle(renewal.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Ideas" : renewal.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Typing, or a paste or Return that brought line breaks: the first line
    /// stays here, the rest become ideas of their own after it.
    private func edit(_ id: UUID, _ value: String) {
        guard let i = ideas.firstIndex(where: { $0.id == id }) else { return }
        guard value.contains(where: \.isNewline) else {
            lastSplit = nil
            ideas[i].text = value
            save()
            return
        }
        let edit = "\(id)|\(value)"
        guard lastSplit != edit else { return }
        lastSplit = edit
        let lines = value.components(separatedBy: .newlines)
        ideas[i].text = Self.clean(lines[0])
        let rest = lines.dropFirst().map(Self.clean).filter { !$0.isEmpty }
        // Return at the end of an idea: a fresh one to type into.
        insert(rest.isEmpty ? [""] : rest, after: id)
    }

    private func insert(_ texts: [String], after id: UUID?) {
        let added = texts.map { Idea(text: $0) }
        let at = id.flatMap { id in ideas.firstIndex { $0.id == id } }.map { $0 + 1 } ?? ideas.count
        ideas.insert(contentsOf: added, at: at)
        save()
        let target = added.last?.id
        Task { @MainActor in
            // A field made in this update can't take focus until it exists.
            try? await Task.sleep(for: .milliseconds(50))
            focused = target
        }
    }

    private func save() {
        model.setRenewalIdeas(renewal.id, ideas.map(\.text))
    }

    /// One line of a pasted list, without its marker ("- ", "1. ", "[ ] ", and
    /// bullets like "*" or "•" even with no space after them).
    static func clean(_ line: String) -> String {
        let marker = /^\s*(?:(?:[-–—]|\d{1,3}[.)]|\[[ xX]?\])\s+|[*•‣◦▪☐☑✓✔]+\s*)/
        return line.replacing(marker, with: "").trimmingCharacters(in: .whitespaces)
    }
}
