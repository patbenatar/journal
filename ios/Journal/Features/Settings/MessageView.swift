import SwiftUI

/// A message to read from the day page (web: components/MessageField.tsx),
/// for a renewal or an everyday question: Markdown, autosaved as you type.
struct MessageView: View {
    let title: String
    let placeholder: String
    let hint: String
    let save: (String) -> Void

    @State private var text: String
    @FocusState private var focused: Bool

    init(title: String, initial: String, placeholder: String, hint: String, save: @escaping (String) -> Void) {
        self.title = title
        self.placeholder = placeholder
        self.hint = hint
        self.save = save
        _text = State(initialValue: initial)
    }

    var body: some View {
        List {
            Section {
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(8...)
                    .font(.serif(17))
                    .foregroundStyle(Color.ink)
                    .focused($focused)
                    .accessibilityLabel("Message")
                    .accessibilityIdentifier("message-field")
                    .onChange(of: text) { _, value in save(value) }
            } footer: {
                Text("\(hint) Markdown works: # headings, - lists, **bold**, > quotes.")
            }
            .listRowBackground(Color.surface)
        }
        .listStyle(.insetGrouped)
        .readableList()
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.base.ignoresSafeArea())
        .navigationTitle(title.trimmingCharacters(in: .whitespaces).isEmpty ? "Message" : title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if text.isEmpty { focused = true } }
    }
}
