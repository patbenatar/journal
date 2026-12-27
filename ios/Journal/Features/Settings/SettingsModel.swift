import Foundation
import Observation

/// Settings: the questions on every page, the daily renewals, who writes the
/// fresh questions, and the private note about you. Text autosaves; choices
/// save as they're made. Everything goes through the outbox (SaveCenter) and
/// is kept on the device, so Settings open and can be changed offline; a
/// question or renewal added offline is there at once and reaches the server
/// in turn.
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

    /// The files Settings are kept in on the device (also read to lay out a
    /// new day offline, DayModel).
    static let templatesName = "templates"
    static let renewalsName = "renewals"
    static let personalContextKey = "personal-context"

    @ObservationIgnored private let session: Session

    init(session: Session) {
        self.session = session
    }

    private var saves: SaveCenter { session.saves }
    var me: Me? { session.me }

    func templates(_ kind: PromptKind) -> [PromptTemplate] { (templates ?? []).filter { $0.kind == kind } }

    /// Shows what's kept on the device at once, then the server's Settings,
    /// keeping every change still on its way.
    func load() async {
        if templates == nil { templates = saves.store.load(Self.templatesName) }
        if renewals == nil { renewals = saves.store.load(Self.renewalsName) }
        do {
            let page: PromptTemplatesPage = try await saves.fetch("/api/prompt_templates")
            templates = mergeTemplates(page.promptTemplates)
            failed = false
        } catch {
            failed = templates == nil
        }
        if let page: RenewalsPage = try? await saves.fetch("/api/renewals") { renewals = mergeRenewals(page.renewals) }
        keep()
    }

    private func mergeTemplates(_ incoming: [PromptTemplate]) -> [PromptTemplate] {
        let mine = Dictionary((templates ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var list = incoming.map { t -> PromptTemplate in
            var t = t
            t.id = saves.localID(t.id)
            guard let local = mine[t.id] else { return t }
            if saves.hasPending(templateKey(t.id)) { t.body = local.body }
            if saves.hasPending(templateMessageKey(t.id)) { t.message = local.message }
            if saves.hasPending(templatePauseKey(t.id)) { t.pausedUntil = local.pausedUntil }
            return t
        }
        list.removeAll { saves.hasPending(templateRemoveKey($0.id)) }
        for t in templates ?? [] where saves.hasPending(templateCreateKey(t.id)) && !list.contains(where: { $0.id == t.id }) { list.append(t) }
        for kind in [PromptKind.fixed, .random] where saves.hasPending(reorderKey(kind)) {
            let order = (templates ?? []).filter { $0.kind == kind }.map(\.id)
            let ofKind = list.filter { $0.kind == kind }.sorted { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
            list = list.filter { $0.kind != kind } + ofKind
        }
        return list
    }

    private func mergeRenewals(_ incoming: [Renewal]) -> [Renewal] {
        let mine = Dictionary((renewals ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var list = incoming.map { r -> Renewal in
            var r = r
            r.id = saves.localID(r.id)
            guard let local = mine[r.id] else { return r }
            if saves.hasPending(renewalKey(r.id)) { r.name = local.name }
            if saves.hasPending(renewalIdeasKey(r.id)) { r.inspirations = local.inspirations }
            if saves.hasPending(renewalMessageKey(r.id)) { r.message = local.message }
            if saves.hasPending(renewalEveryKey(r.id)) { r.everyNDays = local.everyNDays }
            if saves.hasPending(renewalPauseKey(r.id)) { r.pausedUntil = local.pausedUntil }
            return r
        }
        list.removeAll { saves.hasPending(renewalRemoveKey($0.id)) }
        for r in renewals ?? [] where saves.hasPending(renewalCreateKey(r.id)) && !list.contains(where: { $0.id == r.id }) { list.append(r) }
        if saves.hasPending(renewalsReorderKey) {
            let order = (renewals ?? []).map(\.id)
            list.sort { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
        }
        return list
    }

    /// Keeps Settings as they stand on the device.
    private func keep() {
        if let templates { saves.store.save(templates, Self.templatesName) }
        if let renewals { saves.store.save(renewals, Self.renewalsName) }
    }

    // MARK: Questions

    func add(_ kind: PromptKind) async {
        let id = saves.newLocalID()
        let position = (templates(kind).map(\.position).max() ?? -1) + 1
        if templates == nil { templates = [] }
        templates?.append(PromptTemplate(id: id, kind: kind, body: "", message: nil, active: true, position: position))
        focusTemplate = id
        saves.save(templateCreateKey(id), "POST", "/api/prompt_templates", body: ["prompt_template": ["kind": kind.rawValue, "body": ""]], creates: id)
        keep()
    }

    func setBody(_ id: Int, _ value: String) {
        guard let i = templates?.firstIndex(where: { $0.id == id }) else { return }
        templates![i].body = value
        saves.save(templateKey(id), "PATCH", "/api/prompt_templates/\(id)", body: ["prompt_template": ["body": value]], after: DayModel.typingPause)
        keep()
    }

    /// An everyday question's message (Markdown); today's page shows it too.
    func setTemplateMessage(_ id: Int, _ value: String) {
        guard let i = templates?.firstIndex(where: { $0.id == id }) else { return }
        templates![i].message = value
        saves.save(templateMessageKey(id), "PATCH", "/api/prompt_templates/\(id)", body: ["prompt_template": ["message": value]], after: DayModel.typingPause)
        keep()
    }

    func remove(_ template: PromptTemplate) async {
        templates?.removeAll { $0.id == template.id }
        saves.save(templateRemoveKey(template.id), "DELETE", "/api/prompt_templates/\(template.id)", body: EmptyBody())
        keep()
    }

    func move(_ kind: PromptKind, from source: IndexSet, to destination: Int) async {
        var ofKind = templates(kind)
        ofKind.move(fromOffsets: source, toOffset: destination)
        templates = (templates ?? []).filter { $0.kind != kind } + ofKind
        struct Reorder: Encodable { let ids: [Int] }
        saves.save(reorderKey(kind), "POST", "/api/prompt_templates/reorder", body: Reorder(ids: ofKind.map(\.id)))
        keep()
    }

    // MARK: Renewals

    private struct RenewalBody: Encodable {
        struct Fields: Encodable { var name: String?; var everyNDays: Int?; var inspirations: [String]?; var message: String? }
        let renewal: Fields
    }

    func addRenewal() async {
        let id = saves.newLocalID()
        let position = renewals?.count ?? 0
        let renewal = Renewal(id: id, name: "", everyNDays: 1, position: position, upcoming: [], inspirations: [], message: "")
        renewals = (renewals ?? []) + [renewal]
        focusRenewal = id
        saves.save(renewalCreateKey(id), "POST", "/api/renewals", body: RenewalBody(renewal: .init(name: "", everyNDays: 1)), creates: id)
        keep()
    }

    func setRenewalName(_ id: Int, _ value: String) {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        renewals![i].name = value
        saves.save(renewalKey(id), "PATCH", "/api/renewals/\(id)", body: RenewalBody(renewal: .init(name: value)), after: DayModel.typingPause)
        keep()
    }

    /// The renewal's ideas, saved as one field (the whole list at a time).
    func setRenewalIdeas(_ id: Int, _ ideas: [String]) {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        renewals![i].inspirations = ideas
        saves.save(renewalIdeasKey(id), "PATCH", "/api/renewals/\(id)", body: RenewalBody(renewal: .init(inspirations: ideas)), after: DayModel.typingPause)
        keep()
    }

    /// The renewal's message (Markdown), autosaved like any other field.
    func setRenewalMessage(_ id: Int, _ value: String) {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        renewals![i].message = value
        saves.save(renewalMessageKey(id), "PATCH", "/api/renewals/\(id)", body: RenewalBody(renewal: .init(message: value)), after: DayModel.typingPause)
        keep()
    }

    /// Every day (1), or once in every `days`-day window (2–30). The days it
    /// next comes are the server's to pick, so they show once it has.
    func setRenewalEvery(_ id: Int, _ days: Int) async {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        let days = min(max(days, 1), 30)
        renewals![i].everyNDays = days
        if days <= 1 { renewals![i].upcoming = [] }
        saves.save(renewalEveryKey(id), "PATCH", "/api/renewals/\(id)", body: RenewalBody(renewal: .init(everyNDays: days))) { [weak self] data in
            guard let self, let saved = try? APIClient.decoder.decode(Renewal.self, from: data) else { return }
            // Only if nothing changed meanwhile (a stepper can be tapped quickly).
            if let j = self.renewals?.firstIndex(where: { $0.id == id }), self.renewals![j].everyNDays == saved.everyNDays {
                self.renewals![j].upcoming = saved.upcoming
                self.keep()
            }
        }
        keep()
    }

    func removeRenewal(_ renewal: Renewal) async {
        renewals?.removeAll { $0.id == renewal.id }
        saves.save(renewalRemoveKey(renewal.id), "DELETE", "/api/renewals/\(renewal.id)", body: EmptyBody())
        keep()
    }

    func moveRenewals(from source: IndexSet, to destination: Int) async {
        guard var list = renewals else { return }
        list.move(fromOffsets: source, toOffset: destination)
        renewals = list
        struct Reorder: Encodable { let ids: [Int] }
        saves.save(renewalsReorderKey, "POST", "/api/renewals/reorder", body: Reorder(ids: list.map(\.id)))
        keep()
    }

    // MARK: Pausing

    /// The user's today, as the server sees it.
    var today: DayDate { me.flatMap { DayDate($0.today) } ?? DayDate(Date()) }

    static let maxPauseDays = 60

    /// The first day back after a pause of `days` from today (nil: not paused).
    private func pausedUntil(_ days: Int?) -> String? {
        days.map { today.adding(days: min(max($0, 1), Self.maxPauseDays)).iso }
    }

    /// Leaves a question off today's page for `days` days (nil resumes it,
    /// and it's back on today's page at once). ChatGPT still sees it.
    func pauseTemplate(_ id: Int, days: Int?) {
        guard let i = templates?.firstIndex(where: { $0.id == id }) else { return }
        let until = pausedUntil(days)
        templates![i].pausedUntil = until
        saves.save(templatePauseKey(id), "PATCH", "/api/prompt_templates/\(id)", body: ["prompt_template": ["paused_until": until]])
        keep()
    }

    /// Leaves a renewal off today's page for `days` days (nil resumes it).
    func pauseRenewal(_ id: Int, days: Int?) {
        guard let i = renewals?.firstIndex(where: { $0.id == id }) else { return }
        let until = pausedUntil(days)
        renewals![i].pausedUntil = until
        saves.save(renewalPauseKey(id), "PATCH", "/api/renewals/\(id)", body: ["renewal": ["paused_until": until]])
        keep()
    }

    // MARK: About you

    func setPersonalContext(_ value: String) {
        guard session.me != nil else { return }
        session.me?.personalContext = value
        saves.save(Self.personalContextKey, "PATCH", "/api/me", body: ["user": ["personal_context": value]], after: DayModel.typingPause)
    }

    func setUseRecent(_ value: Bool) async {
        session.me?.useRecentEntriesForPrompts = value
        struct Body: Encodable { struct User: Encodable { let useRecentEntriesForPrompts: Bool }; let user: User }
        saves.save("use-recent", "PATCH", "/api/me", body: Body(user: .init(useRecentEntriesForPrompts: value)))
    }

    func setSource(_ source: FreshQuestionSource) async {
        guard session.me?.freshQuestionSource != source else { return }
        session.me?.freshQuestionSource = source
        saves.save("fresh-question-source", "PATCH", "/api/me", body: ["user": ["fresh_question_source": source.rawValue]]) { [weak self] data in
            guard let self, let updated = try? APIClient.decoder.decode(Me.self, from: data),
                  self.session.me?.freshQuestionSource == updated.freshQuestionSource else { return }
            // Keep the note as typed; it may be mid-save.
            let note = self.session.me?.personalContext ?? updated.personalContext
            self.session.me = updated
            self.session.me?.personalContext = note
        }
    }

    func disconnect(_ connection: Connection) async {
        session.me?.connections.removeAll { $0.id == connection.id }
        saves.save(nil, "DELETE", "/api/connections/\(connection.id)", body: EmptyBody())
    }

    /// Sends everything now (closing Settings).
    func flush() async {
        saves.sendNow()
    }

    private func templateKey(_ id: Int) -> String { "template-\(id)" }
    private func templateMessageKey(_ id: Int) -> String { "template-\(id)-message" }
    private func templatePauseKey(_ id: Int) -> String { Self.templatePauseKey(id) }
    /// Also used by a question's card on today's page (DayModel.pause).
    static func templatePauseKey(_ id: Int) -> String { "template-\(id)-pause" }
    private func templateCreateKey(_ id: Int) -> String { "template-\(id)-create" }
    private func templateRemoveKey(_ id: Int) -> String { "template-\(id)-remove" }
    private func reorderKey(_ kind: PromptKind) -> String { "templates-reorder-\(kind.rawValue)" }
    private func renewalKey(_ id: Int) -> String { "renewal-\(id)" }
    private func renewalIdeasKey(_ id: Int) -> String { "renewal-\(id)-ideas" }
    private func renewalMessageKey(_ id: Int) -> String { "renewal-\(id)-message" }
    private func renewalEveryKey(_ id: Int) -> String { "renewal-\(id)-every" }
    private func renewalPauseKey(_ id: Int) -> String { "renewal-\(id)-pause" }
    private func renewalCreateKey(_ id: Int) -> String { "renewal-\(id)-create" }
    private func renewalRemoveKey(_ id: Int) -> String { "renewal-\(id)-remove" }
    private var renewalsReorderKey: String { "renewals-reorder" }
}
