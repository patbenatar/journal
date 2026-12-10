import Foundation
import Observation

/// A card on the day page: one per question, then the notes.
enum CardKey: Hashable, Sendable, CustomStringConvertible {
    case prompt(Int)
    case notes

    var description: String {
        switch self {
        case .prompt(let id): "prompt-\(id)"
        case .notes: "notes"
        }
    }
}

/// One day's page: its questions and everything typed into them. Every
/// field autosaves through a `FieldSaver`; server refreshes only ever merge
/// pending questions' text/status, never anything the user is typing.
@MainActor
@Observable
final class DayModel {
    enum State: Equatable { case loading, ready, missing, future, failed(String) }

    let date: DayDate
    let isToday: Bool
    private(set) var state: State = .loading
    private(set) var prompts: [EntryPrompt] = []
    private(set) var responses: [Int: String] = [:]
    private(set) var bodies: [Int: String] = [:]
    private(set) var notes = ""
    /// The day's renewals, in order.
    private(set) var renewals: [EntryRenewal] = []
    /// Finished renewals are listed too, not just the ones still to do.
    /// Remembered per device; only the user closes it again.
    var renewalsExpanded: Bool {
        didSet { UserDefaults.standard.set(renewalsExpanded, forKey: Self.renewalsExpandedKey) }
    }
    var active: CardKey?
    /// One at a time, with every card folded back into the pile (its open
    /// card's question was tapped).
    var noneOpen = false
    /// Every card open, except these, folded back to their one line.
    var collapsedInAll: Set<CardKey> = []
    /// Every card open at once, or one at a time. Remembered per device.
    var showAll: Bool {
        didSet { UserDefaults.standard.set(showAll, forKey: Self.showAllKey) }
    }

    @ObservationIgnored private let client: APIClient
    @ObservationIgnored private weak var center: SaveCenter?
    @ObservationIgnored private var savers: [String: FieldSaver] = [:]
    @ObservationIgnored var onUnauthenticated: @MainActor () -> Void = {}
    /// Layout measurements for gliding an opened card to the top: where the
    /// cards start on the page, and the height of a stacked card's line.
    @ObservationIgnored var cardsTop: CGFloat?
    @ObservationIgnored var stackedRowHeight: CGFloat = 22
    /// Renewals whose tick (or undo) hasn't reached the server yet; a reload
    /// keeps them as they are on screen.
    @ObservationIgnored private var renewalsSaving: [Int: Int] = [:]

    static let showAllKey = "journal.dayView.showAll"
    static let renewalsExpandedKey = "journal.renewals.expanded"

    init(date: DayDate, today: DayDate, client: APIClient, center: SaveCenter?) {
        self.date = date
        self.isToday = date == today
        self.client = client
        self.center = center
        self.showAll = UserDefaults.standard.bool(forKey: Self.showAllKey)
        self.renewalsExpanded = UserDefaults.standard.bool(forKey: Self.renewalsExpandedKey)
        if date > today { state = .future }
    }

    var keys: [CardKey] { prompts.map { .prompt($0.id) } + [.notes] }

    /// The open card (focus mode): the chosen one, else the first.
    var openKey: CardKey { active.flatMap { keys.contains($0) ? $0 : nil } ?? keys[0] }

    var hasPending: Bool { prompts.contains { $0.status == .pending } }
    /// Questions waiting on the user's ChatGPT scheduled task can take hours.
    var onlyWaitingForChatGPT: Bool { hasPending && prompts.filter { $0.status == .pending }.allSatisfy(\.waitingForChatGPT) }

    func response(_ id: Int) -> String { responses[id] ?? "" }
    func body(_ id: Int) -> String { bodies[id] ?? "" }

    func isAnswered(_ key: CardKey) -> Bool {
        switch key {
        case .prompt(let id): !response(id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .notes: !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    // MARK: Loading

    func load() async {
        guard state != .future else { return }
        do {
            adopt(try await client.get("/api/entries/\(date.iso)"))
        } catch APIError.notFound {
            state = .missing
        } catch APIError.unauthenticated {
            onUnauthenticated()
        } catch {
            if state != .ready { state = .failed(error.localizedDescription) }
        }
    }

    /// Starts a page for a past day that has none.
    func start() async {
        state = .loading
        do {
            adopt(try await client.send("POST", "/api/entries/\(date.iso)", body: EmptyBody()))
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func adopt(_ entry: Entry) {
        prompts = entry.prompts.sorted { $0.position < $1.position }
        for p in prompts {
            // Never overwrite what's been typed since the page loaded.
            if saver(responseKey(p.id))?.isDirty != true { responses[p.id] = p.response }
            if saver(bodyKey(p.id))?.isDirty != true { bodies[p.id] = p.body }
        }
        if saver(notesKey)?.isDirty != true { notes = entry.notes }
        let local = Dictionary(uniqueKeysWithValues: renewals.map { ($0.id, $0) })
        renewals = (entry.renewals ?? []).map { r in
            renewalsSaving[r.id] != nil ? (local[r.id] ?? r) : r
        }
        if active == nil { active = firstUnanswered }
        state = .ready
    }

    /// Opens on the first question that hasn't been answered yet.
    private var firstUnanswered: CardKey { keys.first { !isAnswered($0) } ?? .notes }

    /// While questions are being written, check back for them. Only their
    /// text and status are merged in.
    func pollWhilePending() async {
        while hasPending, !Task.isCancelled {
            try? await Task.sleep(for: onlyWaitingForChatGPT ? .seconds(30) : .seconds(2.5))
            guard !Task.isCancelled, let fresh: Entry = try? await client.get("/api/entries/\(date.iso)") else { continue }
            let byId = Dictionary(uniqueKeysWithValues: fresh.prompts.map { ($0.id, $0) })
            prompts = prompts.map { p in
                guard p.status == .pending, let f = byId[p.id] else { return p }
                var updated = p
                updated.status = f.status
                updated.body = f.body
                updated.source = f.source
                return updated
            }
        }
    }

    // MARK: Writing

    func setResponse(_ id: Int, _ value: String) {
        let saver = saverFor(responseKey(id), initial: response(id)) { [client] v in
            try await client.send("PATCH", "/api/entry_prompts/\(id)", body: ["entry_prompt": ["response": v]])
        }
        responses[id] = value
        saver.update(value)
    }

    func setBody(_ id: Int, _ value: String) {
        let saver = saverFor(bodyKey(id), initial: body(id)) { [client] v in
            try await client.send("PATCH", "/api/entry_prompts/\(id)", body: ["entry_prompt": ["body": v]])
        }
        bodies[id] = value
        saver.update(value)
    }

    func setNotes(_ value: String) {
        let saver = saverFor(notesKey, initial: notes) { [client, date] v in
            try await client.send("PATCH", "/api/entries/\(date.iso)", body: ["entry": ["notes": v]])
        }
        notes = value
        saver.update(value)
    }

    func flush() async {
        for saver in savers.values { await saver.flush() }
    }

    private func responseKey(_ id: Int) -> String { "prompt-\(id)-response" }
    private func bodyKey(_ id: Int) -> String { "prompt-\(id)-body" }
    private var notesKey: String { "notes-\(date.iso)" }

    private func saver(_ key: String) -> FieldSaver? { savers[key] }

    /// The field's saver, made on first edit from the value it started with.
    private func saverFor(_ key: String, initial: String, save: @escaping @MainActor (String) async throws -> Void) -> FieldSaver {
        if let existing = savers[key] { return existing }
        let saver = FieldSaver(key: key, value: initial, center: center, save: save)
        savers[key] = saver
        return saver
    }

    // MARK: Questions

    /// Adds a question of your own to this page; returns its card.
    func addQuestion() async -> CardKey? {
        do {
            let created: EntryPrompt = try await client.send("POST", "/api/entries/\(date.iso)/prompts", body: ["entry_prompt": ["body": ""]])
            prompts.append(created)
            responses[created.id] = ""
            bodies[created.id] = ""
            active = .prompt(created.id)
            return .prompt(created.id)
        } catch {
            return nil
        }
    }

    func remove(_ prompt: EntryPrompt) async {
        let index = prompts.firstIndex(of: prompt)
        prompts.removeAll { $0.id == prompt.id }
        if active == .prompt(prompt.id) { active = nil }
        do {
            try await client.delete("/api/entry_prompts/\(prompt.id)")
        } catch {
            prompts.insert(prompt, at: min(index ?? prompts.count, prompts.count))
        }
    }

    /// Asks for a different question in a fresh-question slot (or, while
    /// waiting on ChatGPT, has the app write one now).
    func regenerate(_ prompt: EntryPrompt) async {
        replace(prompt.id) { $0.status = .pending; $0.body = ""; $0.source = "openai" }
        do {
            try await client.send("POST", "/api/entry_prompts/\(prompt.id)/regenerate", body: EmptyBody())
        } catch {
            replace(prompt.id) { $0 = prompt }
        }
    }

    // MARK: Renewals

    var renewalsDone: Int { renewals.filter(\.done).count }
    var allRenewalsDone: Bool { !renewals.isEmpty && renewals.allSatisfy(\.done) }

    /// The last time a renewal on this page was finished (a past page takes
    /// its marks from that part of the day).
    var lastRenewalAt: Date? { renewals.compactMap(\.completedAt).max() }

    /// Ticks a renewal off (or undoes it) at once, then saves; puts it back
    /// if the save fails.
    func setRenewal(_ id: Int, done: Bool) {
        guard let i = renewals.firstIndex(where: { $0.id == id }), renewals[i].done != done else { return }
        let before = renewals[i]
        renewals[i].done = done
        renewals[i].completedAt = done ? Date() : nil
        renewalsSaving[id, default: 0] += 1
        Task {
            defer {
                renewalsSaving[id, default: 1] -= 1
                if renewalsSaving[id] == 0 { renewalsSaving[id] = nil }
            }
            do {
                let saved: EntryRenewal = try await client.send("PATCH", "/api/entry_renewals/\(id)", body: ["entry_renewal": ["done": done]])
                if let j = renewals.firstIndex(where: { $0.id == id }), renewals[j].done == saved.done { renewals[j] = saved }
            } catch APIError.unauthenticated {
                onUnauthenticated()
            } catch {
                if let j = renewals.firstIndex(where: { $0.id == id }), renewals[j].done == done { renewals[j] = before }
            }
        }
    }

    private func replace(_ id: Int, _ change: (inout EntryPrompt) -> Void) {
        guard let i = prompts.firstIndex(where: { $0.id == id }) else { return }
        change(&prompts[i])
    }
}
