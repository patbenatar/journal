import SwiftUI
import UIKit

/// Settings, as a sheet over today's page.
struct SettingsView: View {
    @Environment(Session.self) private var session
    @Environment(SaveCenter.self) private var saves
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var model: SettingsModel?
    @State private var confirmingSignOut = false
    @State private var disconnecting: Connection?
    @State private var copied: String?
    @FocusState private var focusedTemplate: Int?
    @FocusState private var focusedRenewal: Int?
    /// The renewal whose ideas are open.
    @State private var ideasFor: Int?
    /// The renewal whose message is open.
    @State private var messageFor: Int?
    /// The everyday question whose message is being written.
    @State private var templateMessageFor: Int?

    static let scheduledTask = "Every morning, use my Journal app: call get_todays_questions, then write one fresh journaling question for each open slot, following that slot's instructions and drawing on what you know about me and what I've been working through lately. Don't repeat recent questions. Save them with submit_todays_questions, then reply with one word: Done."

    static let chatgptAsk = "For my journaling app: summarize what you know about what I've been dealing with lately — themes from therapy, stresses, goals, relationships, and what I'm working on. Write it as notes in the second person, under 300 words."

    var body: some View {
        NavigationStack {
            Group {
                if let model, let me = session.me {
                    form(model: model, me: me)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color.base.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        Task { await model?.flush() }
                        dismiss()
                    }
                    .accessibilityIdentifier("settings-done")
                }
            }
        }
        .task {
            if model == nil { model = SettingsModel(session: session) }
            await model?.load()
        }
        // Changes made offline have reached the server: show its Settings.
        .onChange(of: saves.syncedTick) { Task { await model?.load() } }
        .confirmationDialog("Sign out of your journal on this device?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await session.signOut() } }
        } message: {
            if !saves.ops.isEmpty {
                Text("Some changes on this device haven't reached your journal yet. Signing out while offline loses them.")
            }
        }
        .alert("Disconnect \(disconnecting?.name ?? "ChatGPT")?", isPresented: Binding(get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } })) {
            Button("Disconnect", role: .destructive) {
                if let c = disconnecting { Task { await model?.disconnect(c) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It won't be able to write your questions until you connect it again.")
        }
    }

    // MARK: The form

    private func form(model: SettingsModel, me: Me) -> some View {
        List {
            templateSection(model: model, kind: .fixed,
                            title: "Questions for every day",
                            hint: "These appear on every page, just as you write them.",
                            placeholder: "For example: What am I grateful for today?",
                            add: "Add a question")
            templateSection(model: model, kind: .random,
                            title: "Fresh questions",
                            hint: "Each morning, a new question is written for each of these. Describe what you'd like it to explore. Changes start with your next new page.",
                            placeholder: "For example: noticing how I'm handling stress at work",
                            add: "Add a fresh question")
            if !me.aiConfigured {
                Section {} footer: {
                    Text("Fresh questions are coming from a built-in list until AI is set up on the server.")
                }
            }

            renewalsSection(model: model)
            questionWriter(model: model, me: me)
            aboutYou(model: model, me: me)

            Section("Account") {
                LabeledContent("Signed in as", value: me.email)
                    .accessibilityIdentifier("settings-email")
                Button("Change email or password") { openURL(AppEnvironment.webURL("/users/edit")) }
                Button("Sign out", role: .destructive) { confirmingSignOut = true }
                    .accessibilityIdentifier("sign-out")
            }
            .listRowBackground(Color.surface)
        }
        .listStyle(.insetGrouped)
        .readableList()
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .navigationDestination(item: $ideasFor) { id in
            if let renewal = model.renewals?.first(where: { $0.id == id }) {
                RenewalIdeasView(model: model, renewal: renewal)
            }
        }
        .navigationDestination(item: $messageFor) { id in
            if let renewal = model.renewals?.first(where: { $0.id == id }) {
                MessageView(title: renewal.name, initial: renewal.message, placeholder: "Words to read when it comes up",
                            hint: "Opens from the renewal on your day page.") { model.setRenewalMessage(renewal.id, $0) }
            }
        }
        .navigationDestination(item: $templateMessageFor) { id in
            if let template = model.templates?.first(where: { $0.id == id }) {
                MessageView(title: template.body, initial: template.message ?? "", placeholder: "More to read with this question",
                            hint: "Opens from the question on your day page.") { model.setTemplateMessage(template.id, $0) }
            }
        }
        .onChange(of: model.focusTemplate) { _, id in
            guard let id else { return }
            model.focusTemplate = nil
            // A row made on the device appears at once; let it reach the
            // list before the cursor goes in.
            Task { try? await Task.sleep(for: .milliseconds(150)); focusedTemplate = id }
        }
        .onChange(of: model.focusRenewal) { _, id in
            guard let id else { return }
            model.focusRenewal = nil
            // A row made on the device appears at once; let it reach the
            // list before the cursor goes in.
            Task { try? await Task.sleep(for: .milliseconds(150)); focusedRenewal = id }
        }
        .overlay {
            if model.failed {
                EmptyPage(title: "Your settings didn't load.", message: "Check your connection, then try again.", action: "Try again") {
                    Task { await model.load() }
                }
                .padding(.horizontal, 24)
                .background(Color.base)
            }
        }
    }

    private func templateSection(model: SettingsModel, kind: PromptKind, title: String, hint: String, placeholder: String, add: String) -> some View {
        Section {
            ForEach(model.templates(kind)) { template in
                VStack(alignment: .leading, spacing: 8) {
                    TextField(placeholder, text: Binding(get: { template.body }, set: { model.setBody(template.id, $0) }), axis: .vertical)
                        .font(.serif(17))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1...)
                        .focused($focusedTemplate, equals: template.id)
                        .accessibilityLabel(kind == .fixed ? "Daily question" : "Fresh question instructions")
                        .accessibilityIdentifier("template-\(template.id)")
                    // Everyday questions can carry more to read; ChatGPT writes fresh ones' own.
                    if kind == .fixed {
                        // Borderless, so only the button opens it, not the whole row.
                        Button { templateMessageFor = template.id } label: {
                            HStack(spacing: 6) {
                                Text((template.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add a message" : "Message")
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                            }
                            .font(.system(size: 15))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("template-message-\(template.id)")
                    }
                    PauseControl(pausedUntil: template.pausedUntil, today: model.today, what: "question", id: "template-\(template.id)") {
                        model.pauseTemplate(template.id, days: $0)
                    }
                }
                .padding(.vertical, 4)
            }
            .onDelete { offsets in
                let doomed = offsets.map { model.templates(kind)[$0] }
                Task { for t in doomed { await model.remove(t) } }
            }
            .onMove { source, destination in
                Task { await model.move(kind, from: source, to: destination) }
            }
            Button(add, systemImage: "plus") { Task { await model.add(kind) } }
                .accessibilityIdentifier("add-\(kind.rawValue)")
        } header: {
            if kind == .random {
                Label(title, systemImage: "sparkle").labelStyle(TrailingIconLabelStyle(tint: .dusk))
            } else {
                Text(title)
            }
        } footer: {
            Text(hint)
        }
        .listRowBackground(Color.surface)
    }

    // MARK: Renewals

    private func renewalsSection(model: SettingsModel) -> some View {
        Section {
            ForEach(model.renewals ?? []) { renewal in
                renewalRow(model: model, renewal: renewal)
            }
            .onDelete { offsets in
                let doomed = offsets.map { (model.renewals ?? [])[$0] }
                Task { for r in doomed { await model.removeRenewal(r) } }
            }
            .onMove { source, destination in
                Task { await model.moveRenewals(from: source, to: destination) }
            }
            Button("Add a renewal", systemImage: "plus") { Task { await model.addRenewal() } }
                .accessibilityIdentifier("add-renewal")
        } header: {
            Text("Renewals")
        } footer: {
            Text("Small things that renew you, to tick off on today's page. Now-and-then ones come once every few days, on a day picked at random.")
        }
        .listRowBackground(Color.surface)
    }

    private func renewalRow(model: SettingsModel, renewal: Renewal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("For example: Walk outside", text: Binding(get: { renewal.name }, set: { model.setRenewalName(renewal.id, $0) }))
                .font(.system(size: 17))
                .foregroundStyle(Color.ink)
                .focused($focusedRenewal, equals: renewal.id)
                .accessibilityLabel("Renewal")
                .accessibilityIdentifier("renewal-name-\(renewal.id)")
            Picker("How often", selection: Binding(get: { renewal.everyNDays > 1 },
                                                   set: { occasional in Task { await model.setRenewalEvery(renewal.id, occasional ? 3 : 1) } })) {
                Text("Every day").tag(false)
                Text("Now and then").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("renewal-often-\(renewal.id)")
            if renewal.everyNDays > 1 {
                Stepper(value: Binding(get: { renewal.everyNDays }, set: { days in Task { await model.setRenewalEvery(renewal.id, days) } }),
                        in: 2...30) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Once every \(renewal.everyNDays) days").foregroundStyle(Color.ink)
                        if let next = renewal.upcoming.first.flatMap({ DayDate($0) }) {
                            Text("Next: \(nextLabel(next))").font(.system(size: 13)).foregroundStyle(Color.soft)
                        }
                    }
                }
                .accessibilityIdentifier("renewal-every-\(renewal.id)")
            }
            // Borderless, so only the button opens the ideas, not the whole row.
            Button { ideasFor = renewal.id } label: {
                HStack(spacing: 6) {
                    Text(ideasLabel(renewal.inspirations))
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                }
                .font(.system(size: 15))
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("renewal-ideas-\(renewal.id)")
            Button { messageFor = renewal.id } label: {
                HStack(spacing: 6) {
                    Text(renewal.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add a message" : "Message")
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                }
                .font(.system(size: 15))
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("renewal-message-\(renewal.id)")
            PauseControl(pausedUntil: renewal.pausedUntil, today: model.today, what: "renewal", id: "renewal-\(renewal.id)") {
                model.pauseRenewal(renewal.id, days: $0)
            }
        }
        .padding(.vertical, 6)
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
        let today = DayDate(Date())
        if day == today { return "today" }
        if day == today.adding(days: 1) { return "tomorrow" }
        return day.date.formatted(.dateTime.weekday(.wide))
    }

    private func questionWriter(model: SettingsModel, me: Me) -> some View {
        Section {
            ForEach(FreshQuestionSource.allCases, id: \.self) { source in
                Button {
                    Task { await model.setSource(source) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(source == .app ? "This app" : "Your ChatGPT").foregroundStyle(Color.ink)
                            Text(source == .app
                                 ? "Written as soon as your page opens."
                                 : "Written each morning by a ChatGPT scheduled task, using what it remembers about you. If nothing arrives by \(hourLabel(me.chatgptDeadlineHour)), this app writes them.")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.soft)
                        }
                        Spacer()
                        if me.freshQuestionSource == source {
                            Image(systemName: "checkmark").foregroundStyle(Color.sage).fontWeight(.semibold)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(me.freshQuestionSource == source ? .isSelected : [])
                .accessibilityIdentifier("source-\(source.rawValue)")
            }
            .listRowBackground(Color.surface)

            if me.freshQuestionSource == .chatgpt {
                if me.connections.isEmpty {
                    Text("ChatGPT isn't connected yet.")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.soft)
                        .listRowBackground(Color.surface)
                        .accessibilityIdentifier("not-connected")
                }
                ForEach(me.connections) { connection in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(connection.name).foregroundStyle(Color.ink)
                            Text(lastUsed(connection)).font(.system(size: 13)).foregroundStyle(Color.soft)
                        }
                        Spacer()
                        Button("Disconnect") { disconnecting = connection }
                            .buttonStyle(.borderless)
                            .tint(Color.rose)
                            .accessibilityIdentifier("disconnect-\(connection.id)")
                    }
                    .listRowBackground(Color.surface)
                }
                chatgptSetup(me: me)
            }
        } header: {
            Text("Who writes fresh questions")
        } footer: {
            Text("ChatGPT can write them using what it already knows about you.")
        }
    }

    private func chatgptSetup(me: Me) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set up ChatGPT").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.ink)
            step(1, "In ChatGPT on the web, open Settings › Apps › Advanced settings and turn on developer mode.")
            step(2, "Choose Create app, name it Journal, use this address, and pick OAuth for authentication.") {
                Text(me.mcpUrl).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.ink).textSelection(.enabled)
                    .accessibilityIdentifier("mcp-url")
                copyButton("Copy address", key: "url", text: me.mcpUrl)
            }
            step(3, "Sign in to your journal when ChatGPT asks, and choose Allow.")
            step(4, "Create a scheduled task that runs every morning before \(hourLabel(me.chatgptDeadlineHour)), with this message:") {
                Text("“\(Self.scheduledTask)”").font(.serif(15)).italic().foregroundStyle(Color.ink)
                copyButton("Copy message", key: "task", text: Self.scheduledTask)
            }
        }
        .padding(.vertical, 8)
        .listRowBackground(Color.duskWash)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chatgpt-setup")
    }

    private func step(_ n: Int, _ text: String, @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n).").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.dusk)
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.system(size: 14)).foregroundStyle(Color.soft)
                extra()
            }
        }
    }

    private func aboutYou(model: SettingsModel, me: Me) -> some View {
        Section {
            TextField("e.g. I'm working on boundaries with my manager, sleeping badly, and trying to be more present with my kids.",
                      text: Binding(get: { session.me?.personalContext ?? "" }, set: { model.setPersonalContext($0) }), axis: .vertical)
                .font(.serif(17))
                .foregroundStyle(Color.ink)
                .lineLimit(5...)
                .accessibilityLabel("About you")
                .accessibilityIdentifier("personal-context")
                .listRowBackground(Color.surface)

            VStack(alignment: .leading, spacing: 8) {
                Text("Bring over what ChatGPT knows").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.ink)
                Text("Ask ChatGPT this, then paste its answer above. Refresh it every week or two.").font(.system(size: 14)).foregroundStyle(Color.soft)
                Text("“\(Self.chatgptAsk)”").font(.serif(15)).italic().foregroundStyle(Color.ink)
                copyButton("Copy question", key: "ask", text: Self.chatgptAsk)
            }
            .padding(.vertical, 8)
            .listRowBackground(Color.duskWash)

            Toggle(isOn: Binding(get: { me.useRecentEntriesForPrompts }, set: { v in Task { await model.setUseRecent(v) } })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Use my recent pages too").foregroundStyle(Color.ink)
                    Text("Your last two weeks of writing helps shape new questions.").font(.system(size: 13)).foregroundStyle(Color.soft)
                }
            }
            .tint(Color.sage)
            .listRowBackground(Color.surface)
            .accessibilityIdentifier("use-recent")
        } header: {
            Text("About you")
        } footer: {
            Text("A private note about what you're working through. It shapes your fresh questions and is never shown anywhere else.")
        }
    }

    private func copyButton(_ title: String, key: String, text: String) -> some View {
        Button(copied == key ? "Copied" : title, systemImage: copied == key ? "checkmark" : "doc.on.doc") {
            UIPasteboard.general.string = text
            copied = key
            Task {
                try? await Task.sleep(for: .seconds(2))
                if copied == key { copied = nil }
            }
        }
        .font(.system(size: 14, weight: .medium))
        .buttonStyle(.borderless)
        .tint(Color.dusk)
        .accessibilityIdentifier("copy-\(key)")
    }

    private func hourLabel(_ hour: Int) -> String {
        "\(hour % 12 == 0 ? 12 : hour % 12)\(hour < 12 ? "am" : "pm")"
    }

    private func lastUsed(_ c: Connection) -> String {
        guard let used = c.lastUsedAt else { return "Connected, not used yet" }
        return "Last used \(used.formatted(.dateTime.weekday(.wide).hour().minute()))"
    }
}

/// Title first, then a small tinted icon (the sparkle that marks
/// questions written for you).
struct TrailingIconLabelStyle: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon.foregroundStyle(tint).imageScale(.small)
        }
    }
}
