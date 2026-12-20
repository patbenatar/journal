import Foundation
import Network
import Observation
import UIKit

/// One change waiting to reach the server.
struct OutboxOp: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    /// A later change with the same key replaces this one (a field's latest
    /// text wins) and goes to the back of the queue.
    var key: String?
    var method: String
    /// Local ids (below zero: made on this device) are swapped for the
    /// server's when it's sent, here and in a body's `ids`.
    var path: String
    var body: Data?
    /// Not sent before this, so typing settles first.
    var readyAt = Date()
    /// A create: the local id the response's `id` belongs to.
    var createsLocalID: Int?
    /// A page laid out on this device while offline: how its rows match the
    /// server's page once that's fetched.
    var layout: PageLayout?
}

/// How a page laid out offline matches the server's: each local question by
/// the Settings question it came from, each renewal by its renewal.
struct PageLayout: Codable, Equatable, Sendable {
    var date: String
    var prompts: [Int: Int] = [:]
    var renewals: [Int: Int] = [:]
}

/// The app's save model, on the web's terms (app/frontend/lib/useAutosave.ts)
/// but made to work offline. There are no save buttons: every change goes
/// into this outbox, which is kept on the device (LocalStore) and sent in
/// order, one at a time, whenever there's a connection, across launches.
///
/// * Typing replaces its field's pending change and is sent after a pause.
/// * Things made offline get local ids; their create is sent first and the
///   ids the server gives are swapped in for everything queued after it.
///   Creates carry an Idempotency-Key, so a retry never makes two.
/// * Offline, it waits (with backoff) and tries again the moment the
///   network returns. A server error is retried the same way, and shown
///   only once it keeps failing. A change the server refuses for good (it's
///   gone, or invalid) is dropped.
/// * Screens ask `hasPending` so a refresh never overwrites a change that
///   hasn't landed, and reload when `syncedTick` moves.
@MainActor
@Observable
final class SaveCenter {
    enum Status: Equatable { case idle, saving, saved, failed, offline }

    private(set) var ops: [OutboxOp] = []
    /// The last request couldn't reach the server (or the network is down).
    private(set) var offline = false
    /// Server errors in a row; shown once there are a few.
    private(set) var failures = 0
    /// Bumped on every change that lands (UI tests read it; nothing shows it).
    private(set) var savedTick = 0
    /// Bumped when the server may now differ from what screens show: the
    /// outbox emptied after being offline (or after changes from a last
    /// launch, or Settings changes, which can reach today's page), or a page
    /// laid out offline reached the server. Screens reload then. Not after
    /// ordinary saves: those change nothing the screen doesn't already show,
    /// and a reload mid-animation would only get in the way.
    private(set) var syncedTick = 0
    @ObservationIgnored private var catchingUp = false

    static let failuresBeforeShowing = 3
    /// Changes that can reach a page (a question added in Settings joins today's).
    static let settingsPaths = ["/api/prompt_templates", "/api/renewals", "/api/me"]

    @ObservationIgnored let store: LocalStore
    @ObservationIgnored let client: APIClient
    @ObservationIgnored var onUnauthenticated: @MainActor () -> Void = {}
    @ObservationIgnored private var ids: [Int: Int] = [:]
    @ObservationIgnored private var localIDs: [Int: Int] = [:]
    @ObservationIgnored private var lastLocalID = 0
    @ObservationIgnored private var inFlight: UUID?
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var napping: Task<Void, Never>?
    /// The current nap is a wait after a failure (not for typing to settle).
    @ObservationIgnored private var backingOff = false
    @ObservationIgnored private var paused = false
    @ObservationIgnored private var onSent: [UUID: @MainActor (Data) -> Void] = [:]
    @ObservationIgnored private let firstBackoff: Duration
    @ObservationIgnored private var backoff: Duration
    @ObservationIgnored private var monitor: NWPathMonitor?
    private static let maxBackoff: Duration = .seconds(30)

    private struct Saved: Codable {
        var ops: [OutboxOp]
        var ids: [Int: Int]
        var lastLocalID: Int
    }

    init(client: APIClient, store: LocalStore, firstBackoff: Duration = .seconds(2)) {
        self.client = client
        self.store = store
        self.firstBackoff = firstBackoff
        self.backoff = firstBackoff
        if let saved: Saved = store.load("outbox") {
            ops = saved.ops
            ids = saved.ids
            lastLocalID = saved.lastLocalID
            localIDs = Dictionary(saved.ids.map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            catchingUp = !ops.isEmpty
        }
        kick()
    }

    var status: Status {
        if offline { return .offline }
        if failures >= Self.failuresBeforeShowing { return .failed }
        if !ops.isEmpty { return .saving }
        return savedTick > 0 ? .saved : .idle
    }

    // MARK: Queueing

    /// Queues a change. Returns its id.
    @discardableResult
    func put(_ op: OutboxOp, onSent handler: (@MainActor (Data) -> Void)? = nil) -> UUID {
        if let key = op.key {
            // The same change again (a field re-setting its text) changes nothing.
            if let same = ops.first(where: { $0.key == key && $0.id != inFlight && $0.method == op.method && $0.path == op.path && $0.body == op.body }) {
                if let handler { onSent[same.id] = handler }
                return same.id
            }
            // A newer version of what keeps failing starts the count (and
            // the wait between tries) again.
            if ops.first?.key == key && ops.first?.id != inFlight {
                failures = 0
                backoff = firstBackoff
            }
            for old in ops where old.key == key && old.id != inFlight { onSent[old.id] = nil }
            ops.removeAll { $0.key == key && $0.id != inFlight }
        }
        ops.append(op)
        if let handler { onSent[op.id] = handler }
        persist()
        // Offline, the retry already waiting will take it (or the network
        // coming back will); typing needn't knock on the door each time.
        if !(offline && runner != nil) { kick() }
        return op.id
    }

    /// Queues a request with a JSON body.
    @discardableResult
    func save(_ key: String?, _ method: String, _ path: String, body: some Encodable, after delay: Duration = .zero,
              creates local: Int? = nil, onSent handler: (@MainActor (Data) -> Void)? = nil) -> UUID {
        put(OutboxOp(key: key, method: method, path: path, body: try? APIClient.encoder.encode(body),
                     readyAt: Date().addingTimeInterval(delay.seconds), createsLocalID: local), onSent: handler)
    }

    func hasPending(_ key: String) -> Bool { ops.contains { $0.key == key } }

    /// A new local id for something made on this device.
    func newLocalID() -> Int {
        lastLocalID -= 1
        persist()
        return lastLocalID
    }

    /// The id this device knows a server id by (its local id, if it was made
    /// here), so pages from the server line up with what's on screen.
    func localID(_ server: Int) -> Int { localIDs[server] ?? server }

    /// The server's id for a local one, once known.
    func serverID(_ id: Int) -> Int? { id < 0 ? ids[id] : id }

    /// A page from the server in this device's ids.
    func localize(_ entry: Entry) -> Entry {
        var entry = entry
        for i in entry.prompts.indices {
            entry.prompts[i].id = localID(entry.prompts[i].id)
            entry.prompts[i].templateId = entry.prompts[i].templateId.map(localID)
        }
        if let renewals = entry.renewals {
            entry.renewals = renewals.map { r in
                var r = r
                r.id = localID(r.id)
                r.renewalId = r.renewalId.map(localID)
                return r
            }
        }
        return entry
    }

    // MARK: Fetching

    /// A GET for a screen to show, noting whether the server could be reached.
    func fetch<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
        try await noting { try await client.get(path) }
    }

    /// A request a screen waits on (one that can't be queued).
    func send<T: Decodable>(_ method: String, _ path: String, body: some Encodable & Sendable, as type: T.Type = T.self) async throws -> T {
        try await noting { try await client.send(method, path, body: body) }
    }

    private func noting<T>(_ work: () async throws -> T) async throws -> T {
        do {
            let value = try await work()
            if offline { offline = false; kick(retryNow: true) }
            return value
        } catch let error as APIError {
            if case .network = error { offline = true } else if offline { offline = false; kick(retryNow: true) }
            throw error
        }
    }

    // MARK: Sending

    /// Sends what's ready (a change was queued). A wait after a failure is
    /// kept unless `retryNow` (the network came back, the app was opened):
    /// typing mustn't hurry a retry the server isn't ready for.
    func kick(retryNow: Bool = false) {
        if retryNow || !backingOff { napping?.cancel() }
        guard runner == nil, !paused, !ops.isEmpty else { return }
        runner = Task { [weak self] in
            await self?.drain()
            self?.runner = nil
        }
    }

    /// Everything goes now, without waiting for typing to settle (leaving the
    /// app); iOS is asked for time to finish.
    func sendNow() {
        for i in ops.indices where ops[i].readyAt > Date() { ops[i].readyAt = Date() }
        persist()
        store.writePending()
        guard !ops.isEmpty, !paused else { return }
        let task = UIApplication.shared.beginBackgroundTask(withName: "Send changes")
        backoff = firstBackoff
        kick(retryNow: true)
        Task {
            for _ in 0..<50 where !ops.isEmpty && !offline { try? await Task.sleep(for: .milliseconds(500)) }
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    /// Waits (up to `timeout`) for everything to be sent; true if it was.
    func sendAll(timeout: Duration) async -> Bool {
        sendNow()
        let deadline = ContinuousClock.now + timeout
        while !ops.isEmpty, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(200)) }
        return ops.isEmpty
    }

    /// Stops sending (signed out with changes kept for the same account).
    func pause() {
        paused = true
        napping?.cancel()
    }

    func resume() {
        paused = false
        backoff = firstBackoff
        kick(retryNow: true)
    }

    /// Forgets every change and id (signing out, another account).
    func reset() {
        runner?.cancel()
        runner = nil
        napping?.cancel()
        ops = []
        ids = [:]
        localIDs = [:]
        onSent = [:]
        failures = 0
        offline = false
        persist()
    }

    /// Tries again as soon as the network comes back.
    func watchNetwork() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let up = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                if up {
                    // Try at once; "offline" clears when a request gets
                    // through. With nothing to send, screens reload instead.
                    self.backoff = self.firstBackoff
                    if self.offline && self.ops.isEmpty { self.syncedTick += 1 }
                    self.kick(retryNow: true)
                } else {
                    self.offline = true
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "journal.network"))
        self.monitor = monitor
    }

    private func drain() async {
        while !paused, !Task.isCancelled, let op = ops.first {
            let wait = op.readyAt.timeIntervalSinceNow
            if wait > 0.001 {
                await nap(.seconds(wait))
                continue
            }
            guard let request = resolve(op) else {
                // It belongs to something that was never made (refused for
                // good), so it can't be sent.
                finish(op, sent: nil)
                continue
            }
            inFlight = op.id
            let reply = try? await client.perform(request)
            inFlight = nil
            guard let (status, data) = reply else {
                offline = true
                catchingUp = true
                if supersededAfterFailing(op) { continue }
                await napBackoff()
                continue
            }
            offline = false
            switch status {
            case 200..<300:
                failures = 0
                backoff = firstBackoff
                finish(op, sent: data)
            case 401:
                pause()
                onUnauthenticated()
            case 404 where op.method == "DELETE":
                finish(op, sent: Data())
            case 400..<500:
                // Gone, or refused: sending it again won't change that.
                failures = 0
                finish(op, sent: nil)
            default:
                // A newer version is already waiting: this one needn't be
                // tried again.
                if supersededAfterFailing(op) { continue }
                failures += 1
                await napBackoff()
            }
        }
    }

    /// A newer version of `op` is already waiting, so the one that just
    /// failed needn't be tried again: it's dropped (true).
    private func supersededAfterFailing(_ op: OutboxOp) -> Bool {
        guard let key = op.key, ops.contains(where: { $0.key == key && $0.id != op.id }) else { return false }
        finish(op, sent: nil)
        return true
    }

    private func nap(_ duration: Duration) async {
        let task = Task { _ = try? await Task.sleep(for: duration) }
        napping = task
        await task.value
        if napping == task { napping = nil }
    }

    private func napBackoff() async {
        backingOff = true
        defer { backingOff = false }
        await nap(backoff)
        backoff = min(backoff * 2, Self.maxBackoff)
    }

    /// The request to send, with local ids swapped for the server's; nil if
    /// one isn't known.
    private func resolve(_ op: OutboxOp) -> APIRequest? {
        var segments: [String] = []
        for segment in op.path.split(separator: "/", omittingEmptySubsequences: false).map(String.init) {
            if let n = Int(segment), n < 0 {
                guard let server = ids[n] else { return nil }
                segments.append(String(server))
            } else {
                segments.append(segment)
            }
        }
        var body = op.body
        if let data = body, var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = json["ids"] as? [Int], list.contains(where: { $0 < 0 }) {
            var resolved: [Int] = []
            for n in list {
                guard let server = serverID(n) else { return nil }
                resolved.append(server)
            }
            json["ids"] = resolved
            body = try? JSONSerialization.data(withJSONObject: json)
        }
        return APIRequest(method: op.method, path: segments.joined(separator: "/"), body: body,
                          idempotencyKey: op.method == "POST" ? op.id.uuidString : nil)
    }

    /// Takes a change off the queue; `sent` is the server's reply (nil when
    /// it was dropped).
    private func finish(_ op: OutboxOp, sent data: Data?) {
        ops.removeAll { $0.id == op.id }
        let handler = onSent.removeValue(forKey: op.id)
        if let data {
            savedTick += 1
            if Self.settingsPaths.contains(where: op.path.hasPrefix) { catchingUp = true }
            if let local = op.createsLocalID {
                struct Created: Decodable { let id: Int }
                if let created = try? APIClient.decoder.decode(Created.self, from: data) { remember(local, created.id) }
            }
            if let layout = op.layout, let entry = try? APIClient.decoder.decode(Entry.self, from: data) {
                match(layout, to: entry)
                syncedTick += 1
            }
            handler?(data)
        }
        if ops.isEmpty && catchingUp {
            catchingUp = false
            syncedTick += 1
        }
        persist()
    }

    private func remember(_ local: Int, _ server: Int) {
        ids[local] = server
        localIDs[server] = local
    }

    // MARK: Pages laid out offline

    /// The server's copy of a page laid out offline has arrived: each local
    /// row takes the id of the server's row from the same Settings question
    /// or renewal. Nothing written is lost: where the server's page already
    /// has an answer (written elsewhere), the two are kept together, and a
    /// question the server's page doesn't have becomes one of your own.
    private func match(_ layout: PageLayout, to entry: Entry) {
        var taken = Set<Int>()
        for (local, template) in layout.prompts.sorted(by: { $0.key > $1.key }) {
            let wanted = serverID(template) ?? template
            if let row = entry.prompts.first(where: { $0.templateId == wanted && !taken.contains($0.id) }) {
                taken.insert(row.id)
                remember(local, row.id)
                keepBoth(row.response, in: "prompt-\(local)-response", field: "entry_prompt", "response")
                keepBoth(row.response, in: "prompt-\(local)-done", field: "entry_prompt", "response")
            } else if ops.contains(where: { $0.key == "prompt-\(local)-response" }) {
                let question = store.load(DayModel.cacheName(DayDate(layout.date)!), as: Entry.self)?.prompts.first { $0.id == local }?.body ?? ""
                let create = OutboxOp(key: "prompt-\(local)-create", method: "POST", path: "/api/entries/\(layout.date)/prompts",
                                      body: try? APIClient.encoder.encode(["entry_prompt": ["body": question]]), createsLocalID: local)
                ops.insert(create, at: 0)
            }
        }
        var takenRenewals = Set<Int>()
        for (local, renewal) in layout.renewals.sorted(by: { $0.key > $1.key }) {
            let wanted = serverID(renewal) ?? renewal
            if let row = entry.renewals?.first(where: { $0.renewalId == wanted && !takenRenewals.contains($0.id) }) {
                takenRenewals.insert(row.id)
                remember(local, row.id)
            }
        }
        keepBoth(entry.notes, in: "notes-\(layout.date)", field: "entry", "notes")
    }

    /// A queued text that would replace `server`'s writing keeps it too.
    private func keepBoth(_ server: String, in key: String, field: String, _ name: String) {
        let theirs = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !theirs.isEmpty, let i = ops.firstIndex(where: { $0.key == key }), let data = ops[i].body,
              var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var fields = json[field] as? [String: Any], let mine = fields[name] as? String else { return }
        fields[name] = Self.together(theirs, mine)
        json[field] = fields
        ops[i].body = try? JSONSerialization.data(withJSONObject: json)
    }

    /// Two versions of the same writing, with neither lost.
    static func together(_ theirs: String, _ mine: String) -> String {
        let mineTrimmed = mine.trimmingCharacters(in: .whitespacesAndNewlines)
        if mineTrimmed.isEmpty || mineTrimmed.contains(theirs) { return mineTrimmed.isEmpty ? theirs : mine }
        if theirs.contains(mineTrimmed) { return theirs }
        return theirs + "\n\n" + mine
    }

    private func persist() {
        store.save(Saved(ops: ops, ids: ids, lastLocalID: lastLocalID), "outbox")
    }
}

private extension Duration {
    var seconds: TimeInterval {
        let (s, atto) = components
        return TimeInterval(s) + TimeInterval(atto) / 1e18
    }
}
