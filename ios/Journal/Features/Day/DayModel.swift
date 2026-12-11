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

/// Something on the day's horizon line: a renewal, or a question.
enum HorizonKey: Hashable, Sendable {
    case renewal(Int)
    case prompt(Int)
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
    /// Questions whose "done" hasn't reached the server yet.
    @ObservationIgnored private var promptsSaving: [Int: Int] = [:]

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
        let localPrompts = Dictionary(uniqueKeysWithValues: prompts.map { ($0.id, $0) })
        prompts = entry.prompts.sorted { $0.position < $1.position }.map { p in
            // An answer still on its way (or its "done") stays as it is on screen.
            guard promptsSaving[p.id] != nil || saver(responseKey(p.id))?.isDirty == true, let local = localPrompts[p.id] else { return p }
            var kept = p
            kept.completedAt = local.completedAt
            return kept
        }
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
        // Erasing the answer takes it back off the line (the server does the same).
        if Self.words(value) == 0 { replace(id) { $0.completedAt = nil } }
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

    // MARK: The horizon line

    /// A question counts once it has this many words (and then a pause, a
    /// fold, or leaving the page).
    static let wordsToCount = 3

    static func words(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    func hasEnoughWords(_ id: Int) -> Bool { Self.words(response(id)) >= Self.wordsToCount }

    func isDone(_ key: HorizonKey) -> Bool {
        switch key {
        case .renewal(let id): renewals.first { $0.id == id }?.done ?? false
        case .prompt(let id): prompts.first { $0.id == id }?.done ?? false
        }
    }

    /// Everything on the line: each renewal, then each question (the notes
    /// card isn't on it).
    var horizonKeys: [HorizonKey] { renewals.map { HorizonKey.renewal($0.id) } + prompts.map { HorizonKey.prompt($0.id) } }
    var horizonTotal: Int { renewals.count + prompts.count }
    var horizonDone: Int { renewals.filter(\.done).count + prompts.filter(\.done).count }
    var allHorizonDone: Bool { horizonTotal > 0 && horizonDone == horizonTotal }

    /// The finished ones, in the order they were finished.
    var doneInOrder: [HorizonKey] {
        var items: [(HorizonKey, Date?)] = []
        for r in renewals { items.append((HorizonKey.renewal(r.id), r.completedAt)) }
        for p in prompts { items.append((HorizonKey.prompt(p.id), p.completedAt)) }
        return Self.completionOrder(items)
    }

    /// Finished items by when they were finished (unfinished ones left out);
    /// ties keep the page's order.
    static func completionOrder(_ items: [(HorizonKey, Date?)]) -> [HorizonKey] {
        struct Finished { let index: Int; let key: HorizonKey; let at: Date }
        var finished: [Finished] = []
        for (index, item) in items.enumerated() {
            if let at = item.1 { finished.append(Finished(index: index, key: item.0, at: at)) }
        }
        finished.sort { a, b in a.at == b.at ? a.index < b.index : a.at < b.at }
        return finished.map(\.key)
    }

    /// The last time anything on this page was finished (a past page takes
    /// its marks from that part of the day).
    var lastCompletedAt: Date? { (renewals.compactMap(\.completedAt) + prompts.compactMap(\.completedAt)).max() }

    /// The answer now counts: on the line at once, then saved with the
    /// answer itself so a slower autosave can't undo it. Only for answers
    /// with a few words that aren't done yet; returns whether it changed.
    @discardableResult
    func markPromptDone(_ id: Int) -> Bool {
        guard hasEnoughWords(id), let i = prompts.firstIndex(where: { $0.id == id }), !prompts[i].done else { return false }
        prompts[i].completedAt = Date()
        let text = response(id)
        promptsSaving[id, default: 0] += 1
        Task {
            defer {
                promptsSaving[id, default: 1] -= 1
                if promptsSaving[id] == 0 { promptsSaving[id] = nil }
            }
            do {
                let saved: PromptSaved = try await client.send("PATCH", "/api/entry_prompts/\(id)", body: PromptDoneBody(entryPrompt: .init(response: text, done: true)))
                // Keep the server's time (the first time it counted).
                if saved.done, let at = saved.completedAt { replace(id) { if $0.done { $0.completedAt = at } } }
            } catch APIError.unauthenticated {
                onUnauthenticated()
            } catch {
                // Offline: it stays done here; the next load tells the truth.
            }
        }
        return true
    }

    /// Leaving the page (or the app): every answer with a few words counts,
    /// without any animation.
    func finishAnsweredQuietly() {
        for p in prompts where !p.done && hasEnoughWords(p.id) { markPromptDone(p.id) }
    }

    // MARK: Renewals

    var renewalsDone: Int { renewals.filter(\.done).count }
    var allRenewalsDone: Bool { !renewals.isEmpty && renewals.allSatisfy(\.done) }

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

/// `{"entry_prompt": {"response": …, "done": true}}`
private struct PromptDoneBody: Encodable, Sendable {
    struct Fields: Encodable, Sendable {
        let response: String
        let done: Bool
    }
    let entryPrompt: Fields
}
