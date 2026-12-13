import SwiftUI

/// A renewal's message (Settings → Renewals → Message; web: RenewalMessage in
/// screens/RenewalsSettings.tsx): longer words to read, in Markdown, opened
/// from the renewal on the day page. Autosaved as you type.
struct RenewalMessageView: View {
    let model: SettingsModel
    let renewal: Renewal

    @State private var text: String
    @FocusState private var focused: Bool

    init(model: SettingsModel, renewal: Renewal) {
        self.model = model
        self.renewal = renewal
        _text = State(initialValue: renewal.message)
    }

    var body: some View {
        List {
            Section {
                TextField("Words to read when it comes up", text: $text, axis: .vertical)
                    .lineLimit(8...)
                    .font(.serif(17))
                    .foregroundStyle(Color.ink)
                    .focused($focused)
                    .accessibilityLabel("Message")
                    .accessibilityIdentifier("message-field")
                    .onChange(of: text) { _, value in model.setRenewalMessage(renewal.id, value) }
            } footer: {
                Text("Opens from the renewal on your day page. Markdown works: # headings, - lists, **bold**, > quotes.")
            }
            .listRowBackground(Color.surface)
        }
        .listStyle(.insetGrouped)
        .readableList()
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.base.ignoresSafeArea())
        .navigationTitle(renewal.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Message" : renewal.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if text.isEmpty { focused = true } }
    }
}
