import Foundation
import Observation

/// Settings: the questions on every page, the daily renewals, who writes the
/// fresh questions, and the private note about you. Text autosaves; choices save as they're made.
@MainActor
@Observable
final class SettingsModel {
    private(set) var templates: [PromptTemplate]?
    private(set) var failed = false
    /// A template just added, so its row can take the cursor.
    var focusTemplate: Int?
    private(set) var renewals: [Renewal]?
    /// A renewal just added, so its row can take the cursor.
    var focusRenewal: Int?

    @ObservationIgnored private let session: Session
    @ObservationIgnored private let center: SaveCenter?
    @ObservationIgnored private var savers: [String: FieldSaver] = [:]

    init(session: Session, center: SaveCenter?) {
        self.session = session
        self.center = center
    }

    private var client: APIClient { session.client }
    var me: Me? { session.me }

    func templates(_ kind: PromptKind) -> [PromptTemplate] { (templates ?? []).filter { $0.kind == kind } }

    func load() async {
        do {
            let page: PromptTemplatesPage = try await client.get("/api/prompt_templates")
            templates = page.promptTemplates
            failed = false
        } catch {
            failed = templates == nil
        }
        if let page: RenewalsPage = try? await client.get("/api/renewals") { renewals = page.renewals }
    }

    func add(_ kind: PromptKind) async {
        guard let created: PromptTemplate = try? await client.send("POST", "/api/prompt_templates",
                                                                   body: ["prompt_template": ["kind": kind.rawValue, "body": ""]]) else { return }
        templates?.append(created)
        focusTemplate = created.id
    }

    func setBody(_ id: Int, _ value: String) {
        guard let i = templates?.firstIndex(where: { $0.id == id }) else { return }
        let saver = saverFor("template-\(id)", initial: templates![i].body) { [client] v in
            try await client.send("PATCH", "/api/prompt_templates/\(id)", body: ["prompt_template": ["body": v]])
        }
        templates![i].body = value
        saver.update(value)
    }

    /// An everyday question's message (Markdown); today's page shows it too.
    func setTemplateMessage(_ id: Int, _ value: String) {
        guard let i = templates?.firstIndex(where: { $0.id == id }) else { return }
        let saver = saverFor("template-\(id)-message", initial: templates![i].message ?? "") { [client] v in
            try await client.send("PATCH", "/api/prompt_templates/\(id)", body: ["prompt_template": ["message": v]])
        }
        templates![i].message = value
        saver.update(value)
    }

    func remove(_ template: PromptTemplate) async {
        templates?.removeAll { $0.id == template.id }
        try? await client.delete("/api/prompt_templates/\(template.id)")
    }

    func move(_ kind: PromptKind, from source: IndexSet, to destination: Int) async {
        var ofKind = templates(kind)
        ofKind.move(fromOffsets: source, toOffset: destination)
        templates = (templates ?? []).filter { $0.kind != kind } + ofKind
        struct Reorder: Encodable { let ids: [Int] }
        try? await client.send("POST", "/api/prompt_templates/reorder", body: Reorder(ids: ofKind.map(\.id)))
    }

    // MARK: Renewals

    private struct RenewalBody: Encodable {
        struct Fields: Encodable { var name: String?; var everyNDays: Int?; var inspirations: [String]?; var message: String? }
        let renewal: Fields
    }

    func addRenewal() async {
        guard let created: Renewal = try? await client.send("POST", "/api/renewals",
                                                            body: RenewalBody(renewal: .init(name: "", everyNDays: 1))) else { return }
        if renewals == nil { renewals = [] }
        renewals?.append(created)
        focusRenewal = created.id
    }

    func setRenewalName(_ id: Int, _ value: String) {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        let saver = saverFor("renewal-\(id)", initial: renewals![i].name) { [client] v in
            try await client.send("PATCH", "/api/renewals/\(id)", body: RenewalBody(renewal: .init(name: v)))
        }
        renewals![i].name = value
        saver.update(value)
    }

    /// The renewal's ideas, saved as one field (the whole list at a time).
    func setRenewalIdeas(_ id: Int, _ ideas: [String]) {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        let saver = saverFor("renewal-\(id)-ideas", initial: Self.encode(renewals![i].inspirations)) { [client] v in
            let list = (try? JSONDecoder().decode([String].self, from: Data(v.utf8))) ?? []
            try await client.send("PATCH", "/api/renewals/\(id)", body: RenewalBody(renewal: .init(inspirations: list)))
        }
        renewals![i].inspirations = ideas
        saver.update(Self.encode(ideas))
    }

    /// The renewal's message (Markdown), autosaved like any other field.
    func setRenewalMessage(_ id: Int, _ value: String) {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        let saver = saverFor("renewal-\(id)-message", initial: renewals![i].message) { [client] v in
            try await client.send("PATCH", "/api/renewals/\(id)", body: RenewalBody(renewal: .init(message: v)))
        }
        renewals![i].message = value
        saver.update(value)
    }

    private static func encode(_ ideas: [String]) -> String {
        (try? JSONEncoder().encode(ideas)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// Every day (1), or once in every `days`-day window (2–30).
    func setRenewalEvery(_ id: Int, _ days: Int) async {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        let days = min(max(days, 1), 30)
        renewals![i].everyNDays = days
        guard let saved: Renewal = try? await client.send("PATCH", "/api/renewals/\(id)",
                                                          body: RenewalBody(renewal: .init(everyNDays: days))) else { return }
        // Only if nothing changed meanwhile (a stepper can be tapped quickly).
        if let j = renewals?.firstIndex(where: { $0.id == id }), renewals![j].everyNDays == saved.everyNDays {
            renewals![j].upcoming = saved.upcoming
        }
    }

    func removeRenewal(_ renewal: Renewal) async {
        renewals?.removeAll { $0.id == renewal.id }
        try? await client.delete("/api/renewals/\(renewal.id)")
    }

    func moveRenewals(from source: IndexSet, to destination: Int) async {
        guard var list = renewals else { return }
        list.move(fromOffsets: source, toOffset: destination)
        renewals = list
        struct Reorder: Encodable { let ids: [Int] }
        try? await client.send("POST", "/api/renewals/reorder", body: Reorder(ids: list.map(\.id)))
    }

    // MARK: About you

    func setPersonalContext(_ value: String) {
        guard session.me != nil else { return }
        let saver = saverFor("personal-context", initial: session.me!.personalContext) { [client] v in
            try await client.send("PATCH", "/api/me", body: ["user": ["personal_context": v]])
        }
        session.me?.personalContext = value
        saver.update(value)
    }

    func setUseRecent(_ value: Bool) async {
        session.me?.useRecentEntriesForPrompts = value
        struct Body: Encodable { struct User: Encodable { let useRecentEntriesForPrompts: Bool }; let user: User }
        try? await client.send("PATCH", "/api/me", body: Body(user: .init(useRecentEntriesForPrompts: value)))
    }

    func setSource(_ source: FreshQuestionSource) async {
        guard session.me?.freshQuestionSource != source else { return }
        session.me?.freshQuestionSource = source
        if let updated: Me = try? await client.send("PATCH", "/api/me", body: ["user": ["fresh_question_source": source.rawValue]]) {
            // Keep the note as typed; it may be mid-save.
            let note = session.me?.personalContext ?? updated.personalContext
            session.me = updated
            session.me?.personalContext = note
        }
    }

    func disconnect(_ connection: Connection) async {
        session.me?.connections.removeAll { $0.id == connection.id }
        try? await client.delete("/api/connections/\(connection.id)")
    }

    func flush() async {
        for saver in savers.values { await saver.flush() }
    }

    private func saverFor(_ key: String, initial: String, save: @escaping @MainActor (String) async throws -> Void) -> FieldSaver {
        if let existing = savers[key] { return existing }
        let saver = FieldSaver(key: key, value: initial, center: center, save: save)
        savers[key] = saver
        return saver
    }
}
