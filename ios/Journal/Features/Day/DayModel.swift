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
/// change goes into the outbox (SaveCenter), and the page is kept on the
/// device as it stands, so it opens and can be written in offline. A page
/// from the server never overwrites a change still on its way.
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

    @ObservationIgnored private let saves: SaveCenter
    @ObservationIgnored var onUnauthenticated: @MainActor () -> Void = {}
    /// Layout measurements for gliding an opened card to the top: where the
    /// cards start on the page, and the height of a stacked card's line.
    @ObservationIgnored var cardsTop: CGFloat?
    @ObservationIgnored var stackedRowHeight: CGFloat = 22
    static let showAllKey = "journal.dayView.showAll"
    static let renewalsExpandedKey = "journal.renewals.expanded"

    init(date: DayDate, today: DayDate, saves: SaveCenter) {
        self.date = date
        self.isToday = date == today
        self.saves = saves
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

    /// The file the page is kept in on the device.
    static func cacheName(_ date: DayDate) -> String { "entry-\(date.iso)" }

    /// Shows the copy kept on the device at once, then the server's.
    /// Offline, the kept copy stands; a new day with none is laid out from
    /// the Settings kept on the device.
    func load() async {
        guard state != .future else { return }
        if state != .ready, let kept: Entry = saves.store.load(Self.cacheName(date)) { adopt(kept, fromServer: false) }
        // A page laid out offline waits for the server to lay out its own;
        // the outbox matches them up, then this reloads.
        if saves.hasPending(layoutKey) { saves.kick(); return }
        do {
            // A page fetched while a change of ours reached the server is
            // from before it (and would undo it): fetch again.
            var fetched: Entry
            var attempts = 0
            repeat {
                let saved = saves.savedTick
                fetched = try await saves.fetch("/api/entries/\(date.iso)")
                attempts += 1
                if saves.savedTick == saved { break }
            } while attempts < 5
            adopt(fetched, fromServer: true)
        } catch APIError.notFound {
            if state != .ready { state = .missing }
        } catch APIError.unauthenticated {
            onUnauthenticated()
        } catch APIError.network {
            guard state != .ready else { return }
            if isToday && layOutOffline() { return }
            state = .failed(isToday
                ? "You're offline, and today's page isn't on this device yet. It will open when you're back online."
                : "You're offline, and this day isn't on this device yet. It will open when you're back online.")
        } catch {
            if state != .ready { state = .failed(error.localizedDescription) }
        }
    }

    /// Starts a page for a past day that has none (needs the server).
    func start() async {
        state = .loading
        do {
            adopt(try await saves.send("POST", "/api/entries/\(date.iso)", body: EmptyBody()), fromServer: true)
        } catch APIError.network {
            state = .failed("You're offline. You can start this page when you're back online.")
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Lays out today's page from the Settings kept on the device, as the
    /// server would: the everyday questions, a slot for each fresh one (it
    /// comes once the server can write it), the renewals due today. Returns
    /// false if Settings were never kept.
    private func layOutOffline() -> Bool {
        guard let templates: [PromptTemplate] = saves.store.load(SettingsModel.templatesName) else { return false }
        let kept: [Renewal] = saves.store.load(SettingsModel.renewalsName) ?? []
        let chatgpt = saves.store.load("me", as: Me.self)?.freshQuestionSource == .chatgpt
        var layout = PageLayout(date: date.iso)
        var list: [EntryPrompt] = []
        // A paused one is left out, as the server's page leaves it out.
        let usable = templates.filter { $0.active && !$0.body.trimmingCharacters(in: .whitespaces).isEmpty && !paused($0.pausedUntil) }
            .sorted { $0.position < $1.position }
        for kind in [PromptKind.fixed, .random] {
            for t in usable where t.kind == kind {
                let id = saves.newLocalID()
                layout.prompts[id] = t.id
                list.append(EntryPrompt(id: id, kind: kind, status: kind == .fixed ? .ready : .pending,
                                        source: kind == .fixed ? "template" : (chatgpt ? "chatgpt" : "openai"),
                                        body: kind == .fixed ? t.body : "", message: kind == .fixed ? t.message.flatMap { $0.isEmpty ? nil : $0 } : nil,
                                        response: "", position: list.count + 1, completedAt: nil, templateId: t.id))
            }
        }
        var rows: [EntryRenewal] = []
        for r in kept.sorted(by: { $0.position < $1.position }) where (r.everyNDays <= 1 || r.upcoming.contains(date.iso)) && !paused(r.pausedUntil) {
            let id = saves.newLocalID()
            layout.renewals[id] = r.id
            rows.append(EntryRenewal(id: id, renewalId: r.id, name: r.name, inspiration: nil, message: r.message.isEmpty ? nil : r.message,
                                     everyNDays: r.everyNDays, done: false, completedAt: nil))
        }
        saves.put(OutboxOp(key: layoutKey, method: "GET", path: "/api/entries/\(date.iso)", layout: layout))
        adopt(Entry(date: date.iso, notes: "", prompts: list, renewals: rows), fromServer: false)
        return true
    }

    /// Paused (in Settings) on this page's day.
    private func paused(_ until: String?) -> Bool {
        until.flatMap(DayDate.init).map { date < $0 } ?? false
    }

    /// A page from the server, or the copy kept on the device. The server's
    /// never replaces a change still on its way: what's typed, a question
    /// marked done or removed or asked for again, a renewal ticked, a
    /// question added on this device.
    private func adopt(_ incoming: Entry, fromServer: Bool) {
        let entry = fromServer ? saves.localize(incoming) : incoming
        let mine = Dictionary(prompts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var list = entry.prompts.filter { !(fromServer && (saves.hasPending(removeKey($0.id)) || pausing($0))) }.map { p -> EntryPrompt in
            guard fromServer, let local = mine[p.id] else { return p }
            var kept = p
            if saves.hasPending(doneKey(p.id)) || saves.hasPending(responseKey(p.id)) { kept.completedAt = local.completedAt }
            if saves.hasPending(regenerateKey(p.id)) {
                kept.status = local.status
                kept.body = local.body
                kept.source = local.source
                kept.message = local.message
            }
            return kept
        }
        if fromServer {
            for p in prompts where saves.hasPending(createKey(p.id)) && !list.contains(where: { $0.id == p.id }) { list.append(p) }
        }
        prompts = list.sorted { $0.position < $1.position }
        for p in prompts {
            if !fromServer || !saves.hasPending(responseKey(p.id)) { responses[p.id] = p.response }
            if !fromServer || !saves.hasPending(bodyKey(p.id)) { bodies[p.id] = p.body }
        }
        if !fromServer || !saves.hasPending(notesKey) { notes = entry.notes }
        let localRenewals = Dictionary(renewals.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        renewals = (entry.renewals ?? []).map { r in
            fromServer && saves.hasPending(renewalKey(r.id)) ? (localRenewals[r.id] ?? r) : r
        }
        if active == nil { active = firstUnanswered }
        state = .ready
        keep()
    }

    /// Keeps the page as it stands on the device.
    private func keep() {
        guard state == .ready else { return }
        let snapshot = Entry(date: date.iso, notes: notes, prompts: prompts.map { p in
            var p = p
            p.response = response(p.id)
            if p.kind == .custom { p.body = body(p.id) }
            return p
        }, renewals: renewals)
        saves.store.save(snapshot, Self.cacheName(date))
    }

    /// Opens on the first question that hasn't been answered yet.
    private var firstUnanswered: CardKey { keys.first { !isAnswered($0) } ?? .notes }

    /// While questions are being written, check back for them. Only their
    /// text and status are merged in.
    func pollWhilePending() async {
        while hasPending, !Task.isCancelled {
            try? await Task.sleep(for: saves.offline ? .seconds(15) : onlyWaitingForChatGPT ? .seconds(30) : .seconds(2.5))
            guard !Task.isCancelled, !saves.hasPending(layoutKey),
                  let fetched: Entry = try? await saves.fetch("/api/entries/\(date.iso)") else { continue }
            let byId = Dictionary(saves.localize(fetched).prompts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            prompts = prompts.map { p in
                guard p.status == .pending, !saves.hasPending(regenerateKey(p.id)), let f = byId[p.id] else { return p }
                var updated = p
                updated.status = f.status
                updated.body = f.body
                updated.source = f.source
                updated.message = f.message
                return updated
            }
            keep()
        }
    }

    // MARK: Writing

    /// How long typing rests before it's sent.
    static let typingPause: Duration = .milliseconds(600)

    func setResponse(_ id: Int, _ value: String) {
        responses[id] = value
        saves.save(responseKey(id), "PATCH", "/api/entry_prompts/\(id)", body: ["entry_prompt": ["response": value]], after: Self.typingPause)
        // Erasing the answer takes it back off the line (the server does the same).
        if Self.words(value) == 0 { replace(id) { $0.completedAt = nil } }
        keep()
    }

    func setBody(_ id: Int, _ value: String) {
        bodies[id] = value
        saves.save(bodyKey(id), "PATCH", "/api/entry_prompts/\(id)", body: ["entry_prompt": ["body": value]], after: Self.typingPause)
        keep()
    }

    func setNotes(_ value: String) {
        notes = value
        saves.save(notesKey, "PATCH", "/api/entries/\(date.iso)", body: ["entry": ["notes": value]], after: Self.typingPause)
        keep()
    }

    /// Sends everything now, without waiting for typing to settle.
    func flush() async {
        saves.sendNow()
    }

    private func responseKey(_ id: Int) -> String { "prompt-\(id)-response" }
    private func bodyKey(_ id: Int) -> String { "prompt-\(id)-body" }
    private func doneKey(_ id: Int) -> String { "prompt-\(id)-done" }
    private func createKey(_ id: Int) -> String { "prompt-\(id)-create" }
    private func removeKey(_ id: Int) -> String { "prompt-\(id)-remove" }
    private func regenerateKey(_ id: Int) -> String { "prompt-\(id)-regenerate" }
    private func renewalKey(_ id: Int) -> String { "entry-renewal-\(id)-done" }
    private var notesKey: String { "notes-\(date.iso)" }
    private var layoutKey: String { "page-\(date.iso)-layout" }

    // MARK: Questions

    /// Adds a question of your own to this page; returns its card. It's
    /// there at once, online or not; the server hears of it in turn.
    func addQuestion() async -> CardKey? {
        let id = saves.newLocalID()
        let position = (prompts.map(\.position).max() ?? 0) + 1
        prompts.append(EntryPrompt(id: id, kind: .custom, status: .ready, source: "user", body: "", message: nil,
                                   response: "", position: position, completedAt: nil))
        responses[id] = ""
        bodies[id] = ""
        active = .prompt(id)
        saves.save(createKey(id), "POST", "/api/entries/\(date.iso)/prompts", body: ["entry_prompt": ["body": ""]], creates: id)
        keep()
        return .prompt(id)
    }

    func remove(_ prompt: EntryPrompt) async {
        prompts.removeAll { $0.id == prompt.id }
        if active == .prompt(prompt.id) { active = nil }
        saves.save(removeKey(prompt.id), "DELETE", "/api/entry_prompts/\(prompt.id)", body: EmptyBody())
        keep()
    }

    /// Asks for a different question in a fresh-question slot (or, while
    /// waiting on ChatGPT, has the app write one now). Offline, it's asked
    /// for once the server can be reached.
    func regenerate(_ prompt: EntryPrompt) async {
        replace(prompt.id) { $0.status = .pending; $0.body = ""; $0.message = nil; $0.source = "openai" }
        saves.save(regenerateKey(prompt.id), "POST", "/api/entry_prompts/\(prompt.id)/regenerate", body: EmptyBody())
        keep()
    }

    /// Pauses this question's Settings question for `days` days, from its
    /// card on today's page (the same pause as in Settings). It leaves the
    /// page unless it's answered; ChatGPT still sees it. Offline, the pause
    /// reaches the server once it can be reached.
    func pause(_ prompt: EntryPrompt, days: Int) async {
        guard isToday, let template = prompt.templateId else { return }
        let until = date.adding(days: min(max(days, 1), SettingsModel.maxPauseDays)).iso
        if var kept: [PromptTemplate] = saves.store.load(SettingsModel.templatesName),
           let i = kept.firstIndex(where: { $0.id == template }) {
            kept[i].pausedUntil = until
            saves.store.save(kept, SettingsModel.templatesName)
        }
        saves.save(SettingsModel.templatePauseKey(template), "PATCH", "/api/prompt_templates/\(template)",
                   body: ["prompt_template": ["paused_until": until]])
        if !isAnswered(.prompt(prompt.id)) {
            prompts.removeAll { $0.id == prompt.id }
            if active == .prompt(prompt.id) { active = firstUnanswered }
        }
        keep()
    }

    /// Paused from its card while the pause is still on its way: the
    /// server's page doesn't know yet, so it stays off this one.
    private func pausing(_ p: EntryPrompt) -> Bool {
        guard isToday, let template = p.templateId, saves.hasPending(SettingsModel.templatePauseKey(template)),
              p.response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isAnswered(.prompt(p.id)),
              let kept: [PromptTemplate] = saves.store.load(SettingsModel.templatesName) else { return false }
        return paused(kept.first { $0.id == template }?.pausedUntil)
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
        saves.save(doneKey(id), "PATCH", "/api/entry_prompts/\(id)", body: PromptDoneBody(entryPrompt: .init(response: response(id), done: true))) { [weak self] data in
            // Keep the server's time (the first time it counted).
            guard let saved = try? APIClient.decoder.decode(PromptSaved.self, from: data), saved.done, let at = saved.completedAt else { return }
            self?.replace(id) { if $0.done { $0.completedAt = at } }
            self?.keep()
        }
        keep()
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

    /// Ticks a renewal off (or undoes it) at once; the outbox sends it.
    func setRenewal(_ id: Int, done: Bool) {
        guard let i = renewals.firstIndex(where: { $0.id == id }), renewals[i].done != done else { return }
        renewals[i].done = done
        renewals[i].completedAt = done ? Date() : nil
        saves.save(renewalKey(id), "PATCH", "/api/entry_renewals/\(id)", body: ["entry_renewal": ["done": done]])
        keep()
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
