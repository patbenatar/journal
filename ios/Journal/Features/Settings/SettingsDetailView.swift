import SwiftUI

/// A question's own page in Settings (web: screens/SettingsDetail.tsx):
/// its words, its pause, its message (everyday questions), and delete set
/// apart at the bottom. Everything autosaves.
struct TemplateSettingsView: View {
    @Bindable var model: SettingsModel
    let id: Int
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var confirmingDelete = false

    var body: some View {
        Group {
            if let template = model.templates?.first(where: { $0.id == id }) {
                form(template)
            } else {
                GoneView(what: "question")
            }
        }
        .background(Color.base.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func form(_ t: PromptTemplate) -> some View {
        let fixed = t.kind == .fixed
        return List { Group {
            Section {
                TextField(fixed ? "For example: What am I grateful for today?" : "For example: noticing how I'm handling stress at work",
                          text: Binding(get: { t.body }, set: { model.setBody(t.id, $0) }), axis: .vertical)
                    .font(.serif(20))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1...)
                    .focused($focused)
                    .accessibilityLabel(fixed ? "Daily question" : "Fresh question instructions")
                    .accessibilityIdentifier("template-body-\(t.id)")
            } header: {
                if fixed {
                    Text("Question for every day")
                } else {
                    Label("Fresh question", systemImage: "sparkle").labelStyle(TrailingIconLabelStyle(tint: .dusk))
                }
            } footer: {
                if !fixed { Text("Describe what you'd like it to explore. A new question is written from this each morning.") }
            }

            Section("Pause") {
                PauseControl(pausedUntil: t.pausedUntil, today: model.today, id: "template-\(t.id)") {
                    model.pauseTemplate(t.id, days: $0)
                }
            }

            // Everyday questions can carry more to read; ChatGPT writes fresh ones' own.
            if fixed {
                Section {
                    NavigationLink(value: SettingsRoute.templateMessage(t.id)) {
                        Text((t.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add a message" : "Message")
                    }
                    .accessibilityIdentifier("template-message-\(t.id)")
                } header: {
                    Text("Message")
                } footer: {
                    Text("Opens from the question on your day page.")
                }
            }

            Section {
                Button("Delete this question", role: .destructive) {
                    if t.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        delete(t)
                    } else {
                        confirmingDelete = true
                    }
                }
                .accessibilityIdentifier("delete-setting")
            }
        }
        .listRowBackground(Color.surface) }
        .settingsDetailStyle()
        .onAppear { if t.body.isEmpty { focused = true } }
        .confirmationDialog("Remove this question from your daily pages?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete this question", role: .destructive) { delete(t) }
        }
    }

    private func delete(_ t: PromptTemplate) {
        dismiss()
        Task { await model.remove(t) }
    }
}

/// A renewal's own page in Settings: its name, pause, how often, ideas and
/// message, and delete set apart at the bottom.
struct RenewalSettingsView: View {
    @Bindable var model: SettingsModel
    let id: Int
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var confirmingDelete = false

    var body: some View {
        Group {
            if let renewal = model.renewals?.first(where: { $0.id == id }) {
                form(renewal)
            } else {
                GoneView(what: "renewal")
            }
        }
        .background(Color.base.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func form(_ r: Renewal) -> some View {
        List { Group {
            Section("Renewal") {
                TextField("For example: Walk outside", text: Binding(get: { r.name }, set: { model.setRenewalName(r.id, $0) }))
                    .font(.serif(20))
                    .foregroundStyle(Color.ink)
                    .focused($focused)
                    .submitLabel(.done)
                    .accessibilityLabel("Renewal")
                    .accessibilityIdentifier("renewal-name-\(r.id)")
            }

            Section("Pause") {
                PauseControl(pausedUntil: r.pausedUntil, today: model.today, id: "renewal-\(r.id)") {
                    model.pauseRenewal(r.id, days: $0)
                }
            }

            Section("How often") {
                Picker("How often", selection: Binding(get: { r.everyNDays > 1 },
                                                       set: { occasional in Task { await model.setRenewalEvery(r.id, occasional ? 3 : 1) } })) {
                    Text("Every day").tag(false)
                    Text("Now and then").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("renewal-often-\(r.id)")
                if r.everyNDays > 1 {
                    Stepper(value: Binding(get: { r.everyNDays }, set: { days in Task { await model.setRenewalEvery(r.id, days) } }),
                            in: 2...30) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Once every \(r.everyNDays) days").foregroundStyle(Color.ink)
                            if let next = r.upcoming.first.flatMap({ DayDate($0) }) {
                                Text("Next: \(nextLabel(next))").font(.system(size: 13)).foregroundStyle(Color.soft)
                            }
                        }
                    }
                    .accessibilityIdentifier("renewal-every-\(r.id)")
                }
            }

            Section {
                NavigationLink(value: SettingsRoute.renewalIdeas(r.id)) { Text(ideasLabel(r.inspirations)) }
                    .accessibilityIdentifier("renewal-ideas-\(r.id)")
            } header: {
                Text("Ideas")
            } footer: {
                Text("One comes with it each time it lands on your page, picked at random.")
            }

            Section {
                NavigationLink(value: SettingsRoute.renewalMessage(r.id)) {
                    Text(r.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add a message" : "Message")
                }
                .accessibilityIdentifier("renewal-message-\(r.id)")
            } header: {
                Text("Message")
            } footer: {
                Text("Opens from the renewal on your day page.")
            }

            Section {
                Button("Delete this renewal", role: .destructive) {
                    if r.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        delete(r)
                    } else {
                        confirmingDelete = true
                    }
                }
                .accessibilityIdentifier("delete-setting")
            }
        }
        .listRowBackground(Color.surface) }
        .settingsDetailStyle()
        .onAppear { if r.name.isEmpty { focused = true } }
        .confirmationDialog("Remove “\(r.name.trimmingCharacters(in: .whitespacesAndNewlines))” from your renewals?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete this renewal", role: .destructive) { delete(r) }
        }
    }

    private func delete(_ r: Renewal) {
        dismiss()
        Task { await model.removeRenewal(r) }
    }

    private func ideasLabel(_ ideas: [String]) -> String {
        let count = ideas.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        switch count {
        case 0: return "Add ideas"
        case 1: return "1 idea"
        default: return "\(count) ideas"
        }
    }

    private func nextLabel(_ day: DayDate) -> String {
        let today = model.today
        if day == today { return "today" }
        if day == today.adding(days: 1) { return "tomorrow" }
        return day.date.formatted(.dateTime.weekday(.wide))
    }
}

private struct GoneView: View {
    let what: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This \(what) isn't here any more.").font(.serif(20)).foregroundStyle(Color.ink)
            Text("It may have been removed on another device.").font(.system(size: 15)).foregroundStyle(Color.soft)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private extension View {
    func settingsDetailStyle() -> some View {
        self
            .listStyle(.insetGrouped)
            .readableList()
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
    }
}
