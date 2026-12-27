import Foundation
import Testing
@testable import Journal

/// A server for the outbox to talk to: the fixtures, unless a test says
/// otherwise, and unreachable while `offline`.
final class TestServer: APITransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _offline = false
    private var _requests: [APIRequest] = []
    private var _reply: (@Sendable (APIRequest) -> (Int, Data)?)?
    private var _delay: (@Sendable (APIRequest) -> Duration?)?
    let fixtures: FixtureStore

    init(scenario: String? = nil) { fixtures = FixtureStore(scenario: scenario) }

    var offline: Bool {
        get { lock.withLock { _offline } }
        set { lock.withLock { _offline = newValue } }
    }
    var requests: [APIRequest] { lock.withLock { _requests } }
    /// Answers a request itself, or nil to leave it to the fixtures.
    var reply: (@Sendable (APIRequest) -> (Int, Data)?)? {
        get { lock.withLock { _reply } }
        set { lock.withLock { _reply = newValue } }
    }

    /// Keeps a request waiting before it's answered (nil: answer at once).
    var delay: (@Sendable (APIRequest) -> Duration?)? {
        get { lock.withLock { _delay } }
        set { lock.withLock { _delay = newValue } }
    }

    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data) {
        if offline { throw APIError.network("offline") }
        lock.withLock { _requests.append(request) }
        let answer = reply?(request)
        if let wait = delay?(request) { try? await Task.sleep(for: wait) }
        if let answer { return answer }
        return await fixtures.respond(to: request)
    }

    /// The JSON body of the requests to `path`.
    func bodies(_ method: String, _ path: String) -> [[String: Any]] {
        requests.filter { $0.method == method && $0.path == path }
            .map { $0.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:] }
    }
}

@MainActor
enum TestSaves {
    static func store(_ directory: URL? = nil) -> LocalStore {
        LocalStore(directory: directory ?? FileManager.default.temporaryDirectory.appending(path: "journal-tests-\(UUID().uuidString)"),
                   writeDelay: .milliseconds(5))
    }

    static func make(_ transport: APITransport = FixtureTransport(), store: LocalStore? = nil) -> SaveCenter {
        SaveCenter(client: APIClient(transport: transport, tokenProvider: { "t" }), store: store ?? self.store(), firstBackoff: .milliseconds(50))
    }

    static func day(_ saves: SaveCenter, date: DayDate = DayDate(Date())) -> DayModel {
        UserDefaults.standard.removeObject(forKey: DayModel.showAllKey)
        return DayModel(date: date, today: DayDate(Date()), saves: saves)
    }

    /// Settings kept on the device, as the app keeps them after signing in.
    static func keepSettings(_ saves: SaveCenter, from server: TestServer) async throws {
        let (_, templates) = await server.fixtures.respond(to: APIRequest(method: "GET", path: "/api/prompt_templates", body: nil))
        let (_, renewals) = await server.fixtures.respond(to: APIRequest(method: "GET", path: "/api/renewals", body: nil))
        saves.store.save(try APIClient.decoder.decode(PromptTemplatesPage.self, from: templates).promptTemplates, SettingsModel.templatesName)
        saves.store.save(try APIClient.decoder.decode(RenewalsPage.self, from: renewals).renewals, SettingsModel.renewalsName)
    }
}

/// True the first time it's asked, then false.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var taken = false
    func take() -> Bool { lock.withLock { defer { taken = true }; return !taken } }
}

/// Waits (up to `seconds`) for `condition`.
@MainActor
func eventually(_ seconds: Double = 4, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() {
        if Date() > deadline { return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return true
}

@MainActor
@Suite struct OutboxTests {
    @Test func typingSettlesAndOnlyTheLatestIsSent() async {
        let server = TestServer()
        let saves = TestSaves.make(server)
        for text in ["H", "He", "Hello"] {
            saves.save("notes", "PATCH", "/api/entries/2026-12-01", body: ["entry": ["notes": text]], after: .milliseconds(60))
        }
        #expect(saves.ops.count == 1, "each keystroke replaces the last")
        #expect(saves.status == .saving)
        #expect(await eventually { saves.ops.isEmpty })
        #expect(server.bodies("PATCH", "/api/entries/2026-12-01").map { ($0["entry"] as? [String: Any])?["notes"] as? String } == ["Hello"])
        #expect(saves.status == .saved)
    }

    @Test func offlineChangesWaitThenGoInOrder() async {
        let server = TestServer()
        server.offline = true
        let saves = TestSaves.make(server)
        saves.save("a", "PATCH", "/api/entries/2026-12-01", body: ["entry": ["notes": "first"]])
        saves.save("b", "PATCH", "/api/entries/2026-12-02", body: ["entry": ["notes": "second"]])
        #expect(await eventually { saves.offline })
        #expect(saves.status == .offline)
        #expect(saves.ops.count == 2, "nothing is lost")

        server.offline = false
        saves.kick()
        #expect(await eventually { saves.ops.isEmpty })
        #expect(server.requests.map(\.path) == ["/api/entries/2026-12-01", "/api/entries/2026-12-02"])
        #expect(!saves.offline)
    }

    @Test func aChangeReplacedLaterGoesAfterTheOthers() async {
        let server = TestServer()
        server.offline = true
        let saves = TestSaves.make(server)
        saves.save("answer", "PATCH", "/api/entry_prompts/2", body: ["entry_prompt": ["response": "one"]])
        saves.save("done", "PATCH", "/api/entry_prompts/2", body: ["entry_prompt": ["response": "one", "done": "yes"]])
        saves.save("answer", "PATCH", "/api/entry_prompts/2", body: ["entry_prompt": ["response": "one and two"]])
        #expect(saves.ops.map(\.key) == ["done", "answer"], "the latest text lands last, so it wins")
    }

    @Test func changesSurviveTheAppBeingClosed() async {
        let directory = FileManager.default.temporaryDirectory.appending(path: "journal-tests-\(UUID().uuidString)")
        let offline = TestServer()
        offline.offline = true
        let first = TestSaves.make(offline, store: TestSaves.store(directory))
        first.save("notes", "PATCH", "/api/entries/2026-12-01", body: ["entry": ["notes": "written on the train"]])
        first.store.writePending()
        first.pause()

        let server = TestServer()
        let reopened = TestSaves.make(server, store: TestSaves.store(directory))
        #expect(reopened.ops.count == 1)
        #expect(await eventually { reopened.ops.isEmpty })
        #expect(server.bodies("PATCH", "/api/entries/2026-12-01").count == 1)
    }

    @Test func somethingMadeOfflineIsCreatedOnceAndThenEdited() async {
        let server = TestServer()
        server.offline = true
        let saves = TestSaves.make(server)
        let today = DayDate(Date()).iso
        let id = saves.newLocalID()
        #expect(id < 0)
        saves.save("prompt-\(id)-create", "POST", "/api/entries/\(today)/prompts", body: ["entry_prompt": ["body": ""]], creates: id)
        saves.save("prompt-\(id)-body", "PATCH", "/api/entry_prompts/\(id)", body: ["entry_prompt": ["body": "Why was today long?"]])

        server.offline = false
        saves.kick()
        #expect(await eventually { saves.ops.isEmpty })
        let created = server.requests.first { $0.method == "POST" }
        #expect(created?.idempotencyKey != nil, "a retried create can't make two")
        let serverID = saves.serverID(id)
        #expect(serverID != nil && serverID! > 0)
        #expect(server.requests.last?.path == "/api/entry_prompts/\(serverID!)")
        #expect(saves.localID(serverID!) == id, "the server's id is known by the local one")
    }

    @Test func aReorderNamesWhatWasMadeOfflineByTheServersId() async throws {
        let server = TestServer()
        server.offline = true
        let saves = TestSaves.make(server)
        let id = saves.newLocalID()
        saves.save("template-\(id)-create", "POST", "/api/prompt_templates", body: ["prompt_template": ["kind": "fixed", "body": ""]], creates: id)
        saves.save("reorder", "POST", "/api/prompt_templates/reorder", body: ["ids": [id, 11, 12]])
        server.offline = false
        saves.kick()
        #expect(await eventually { saves.ops.isEmpty })
        let ids = server.bodies("POST", "/api/prompt_templates/reorder").first?["ids"] as? [Int]
        #expect(ids == [try #require(saves.serverID(id)), 11, 12])
    }

    @Test func refusedChangesAreDroppedAndServerErrorsRetried() async {
        let server = TestServer()
        let failing = LockedCounter()
        server.reply = { request in
            switch request.path {
            case "/api/refused": return (422, Data(#"{"error":"invalid"}"#.utf8))
            case "/api/entry_prompts/999": return (404, Data())
            case "/api/flaky": return failing.next() <= 3 ? (503, Data()) : (200, Data("{}".utf8))
            default: return nil
            }
        }
        let saves = TestSaves.make(server)
        saves.save(nil, "PATCH", "/api/refused", body: EmptyBody())
        saves.save(nil, "DELETE", "/api/entry_prompts/999", body: EmptyBody())
        #expect(await eventually { saves.ops.isEmpty }, "neither will ever work, so neither blocks the rest")
        #expect(saves.savedTick == 1, "a delete of something already gone counts as done")

        saves.save(nil, "PATCH", "/api/flaky", body: EmptyBody())
        #expect(await eventually { saves.status == .failed }, "shown once it keeps failing")
        #expect(await eventually { saves.ops.isEmpty })
        #expect(saves.status == .saved)
    }

    @Test func signingOutForgetsEverything() async {
        let server = TestServer()
        server.offline = true
        let saves = TestSaves.make(server)
        saves.save("a", "PATCH", "/api/entries/2026-12-01", body: EmptyBody())
        saves.store.save("kept", "me")
        saves.reset()
        saves.store.wipe()
        #expect(saves.ops.isEmpty)
        #expect(saves.store.load("me", as: String.self) == nil)
    }

    @Test func writingIsNeverLostWhenTwoVersionsMeet() {
        #expect(SaveCenter.together("From the web.", "") == "From the web.")
        #expect(SaveCenter.together("From the web.", "From the web. And more.") == "From the web. And more.")
        #expect(SaveCenter.together("From the web. And more.", "From the web.") == "From the web. And more.")
        #expect(SaveCenter.together("From the web.", "From the phone.") == "From the web.\n\nFrom the phone.")
    }
}

final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int { lock.withLock { count += 1; return count } }
}

@MainActor
@Suite struct DayModelTests {
    @Test func opensOnTheFirstUnansweredQuestion() async {
        let m = TestSaves.day(TestSaves.make())
        await m.load()
        #expect(m.state == .ready)
        #expect(m.keys == [.prompt(1), .prompt(2), .prompt(3), .notes])
        #expect(m.openKey == .prompt(2), "question 1 is already answered")
        #expect(m.isAnswered(.prompt(1)))
    }

    @Test func addingAQuestionOpensItAtOnce() async {
        let saves = TestSaves.make()
        let m = TestSaves.day(saves)
        await m.load()
        let key = await m.addQuestion()
        #expect(key != nil)
        #expect(m.openKey == key)
        #expect(m.keys.dropLast().last == key, "it joins the end, before the notes")
        #expect(await eventually { saves.ops.isEmpty })
        await m.load()
        #expect(m.keys.dropLast().last == key, "the server's copy lines up with it")
        #expect(m.keys.count == 5)
    }

    @Test func aPageFetchedAsASaveLandsDoesntUndoIt() async {
        let server = TestServer()
        let saves = TestSaves.make(server)
        let m = TestSaves.day(saves)
        await m.load()
        let path = "/api/entries/\(DayDate(Date()).iso)"
        // The page as it was before the answer reached the server, arriving late.
        let (_, stale) = await server.fixtures.respond(to: APIRequest(method: "GET", path: path, body: nil))
        let once = Once()
        server.reply = { request in
            guard request.method == "GET", request.path == path, once.take() else { return nil }
            return (200, stale)
        }
        server.delay = { request in request.method == "GET" && request.path == path ? .milliseconds(1200) : nil }
        m.setResponse(2, "Written while the page was on its way.")
        await m.load()
        #expect(saves.ops.isEmpty, "the answer was sent during the fetch")
        #expect(m.response(2) == "Written while the page was on its way.")
    }

    @Test func aRefreshNeverOverwritesTyping() async {
        let m = TestSaves.day(TestSaves.make())
        await m.load()
        m.setResponse(2, "typing right now")
        await m.load()
        #expect(m.response(2) == "typing right now")
    }

    @Test func aFutureDayDoesntLoad() async {
        let today = DayDate(Date())
        let m = DayModel(date: today.adding(days: 1), today: today, saves: TestSaves.make())
        await m.load()
        #expect(m.state == .future)
    }

    @Test func aPageOpensOfflineAsItWasLeft() async {
        let store = TestSaves.store()
        let server = TestServer()
        let online = TestSaves.day(TestSaves.make(server, store: store))
        await online.load()
        online.setResponse(2, "Written before the signal went")
        store.writePending()

        server.offline = true
        let saves = TestSaves.make(server, store: TestSaves.store(store.directory))
        let offline = TestSaves.day(saves)
        await offline.load()
        #expect(offline.state == .ready)
        #expect(offline.response(2) == "Written before the signal went")
        offline.setResponse(3, "And this on the train")
        #expect(await eventually { saves.offline })

        server.offline = false
        saves.kick()
        #expect(await eventually { saves.ops.isEmpty })
        #expect(server.bodies("PATCH", "/api/entry_prompts/3").last.flatMap { ($0["entry_prompt"] as? [String: Any])?["response"] as? String } == "And this on the train")
    }

    @Test func aPastDayNeverKeptSaysItWillOpenOnline() async {
        let server = TestServer()
        server.offline = true
        let m = TestSaves.day(TestSaves.make(server), date: DayDate(Date()).adding(days: -2))
        await m.load()
        guard case .failed(let message) = m.state else { Issue.record("expected a message, got \(m.state)"); return }
        #expect(message.contains("back online"))
    }

    /// A question or renewal paused in Settings is left off today's page,
    /// online (the server leaves it out) and offline (laid out from the
    /// Settings kept on the device).
    @Test func pausedOnesAreLeftOffTodaysPage() async throws {
        let server = TestServer()
        let saves = TestSaves.make(server)
        let tomorrow = DayDate(Date()).adding(days: 1).iso
        for (path, field) in [("/api/prompt_templates/12", "prompt_template"), ("/api/renewals/31", "renewal")] {
            saves.save(nil, "PATCH", path, body: [field: ["paused_until": tomorrow]])
        }
        #expect(await eventually { saves.ops.isEmpty })

        let online = TestSaves.day(saves)
        await online.load()
        #expect(online.prompts.map(\.templateId) == [11, 13])
        #expect(online.renewals.map(\.renewalId) == [32, 33, 34])

        let offline = TestServer()
        let kept = TestSaves.make(offline)
        try await TestSaves.keepSettings(kept, from: server)
        offline.offline = true
        let m = TestSaves.day(kept)
        await m.load()
        #expect(m.prompts.map(\.templateId) == [11, 13])
        #expect(m.renewals.map(\.renewalId) == [32, 33, 34])
    }

    @Test func pausingFromItsCardReachesTheServer() async throws {
        let server = TestServer()
        let saves = TestSaves.make(server)
        try await TestSaves.keepSettings(saves, from: server)
        let m = TestSaves.day(saves)
        await m.load()
        let avoiding = try #require(m.prompts.first { $0.templateId == 12 })
        await m.pause(avoiding, days: 7)
        #expect(m.prompts.map(\.templateId) == [11, 13], "it leaves the page at once")
        #expect(await eventually { saves.ops.isEmpty })

        let week = DayDate(Date()).adding(days: 7).iso
        let sent = server.bodies("PATCH", "/api/prompt_templates/12")
        #expect(sent.count == 1)
        #expect((sent.first?["prompt_template"] as? [String: Any])?["paused_until"] as? String == week)
        let kept: [PromptTemplate] = try #require(saves.store.load(SettingsModel.templatesName))
        #expect(kept.first { $0.id == 12 }?.pausedUntil == week, "Settings kept on the device know too")

        // The server's page leaves it out from now on.
        let again = TestSaves.day(saves)
        await again.load()
        #expect(again.prompts.map(\.templateId) == [11, 13])
        let (_, templates) = await server.fixtures.respond(to: APIRequest(method: "GET", path: "/api/prompt_templates", body: nil))
        let page = try APIClient.decoder.decode(PromptTemplatesPage.self, from: templates)
        #expect(page.promptTemplates.first { $0.id == 12 }?.pausedUntil == week)
    }

    @Test func anAnsweredQuestionPausedFromItsCardStays() async throws {
        let server = TestServer()
        let saves = TestSaves.make(server)
        let m = TestSaves.day(saves)
        await m.load()
        let feeling = try #require(m.prompts.first { $0.templateId == 11 })
        #expect(m.isAnswered(.prompt(feeling.id)))
        await m.pause(feeling, days: 3)
        #expect(m.prompts.map(\.templateId) == [11, 12, 13])
        #expect(await eventually { saves.ops.isEmpty })
        #expect(server.bodies("PATCH", "/api/prompt_templates/11").count == 1)
    }

    @Test func aPauseOnItsWayKeepsItOffThePage() async throws {
        let server = TestServer()
        let saves = TestSaves.make(server)
        try await TestSaves.keepSettings(saves, from: server)
        let m = TestSaves.day(saves)
        await m.load()
        let avoiding = try #require(m.prompts.first { $0.templateId == 12 })

        // Offline: it leaves the page, and a page laid out again stays without it.
        server.offline = true
        await m.pause(avoiding, days: 2)
        #expect(m.prompts.map(\.templateId) == [11, 13])
        let offline = TestSaves.day(saves)
        await offline.load()
        #expect(offline.prompts.map(\.templateId) == [11, 13])

        // Back online, the server's page (which doesn't know yet) doesn't bring it back.
        server.delay = { $0.method == "PATCH" ? .milliseconds(600) : nil }
        server.offline = false
        saves.kick()
        let online = TestSaves.day(saves)
        await online.load()
        #expect(online.prompts.map(\.templateId) == [11, 13])
        #expect(await eventually { saves.ops.isEmpty })
        #expect(server.bodies("PATCH", "/api/prompt_templates/12").count == 1)
    }

    @Test func pastPagesCantPause() async throws {
        let server = TestServer()
        let saves = TestSaves.make(server)
        let yesterday = DayDate(Date()).adding(days: -1)
        let m = DayModel(date: yesterday, today: DayDate(Date()), saves: saves)
        await m.load()
        if let first = m.prompts.first { await m.pause(first, days: 3) }
        #expect(await eventually { saves.ops.isEmpty })
        #expect(server.requests.filter { $0.path.hasPrefix("/api/prompt_templates") && $0.method == "PATCH" }.isEmpty)
    }

    @Test func resumingSendsAnEmptyPause() throws {
        let until: String? = nil
        let body = try APIClient.encoder.encode(["prompt_template": ["paused_until": until]])
        #expect(String(decoding: body, as: UTF8.self) == #"{"prompt_template":{"paused_until":null}}"#)
    }

    /// A new day, offline: the page is laid out from Settings kept on the
    /// device, written in, then matched to the server's page with nothing lost.
    @Test func aNewDayOfflineIsLaidOutAndMatchedUpLater() async throws {
        let server = TestServer()
        let saves = TestSaves.make(server)
        try await TestSaves.keepSettings(saves, from: server)
        server.offline = true

        let m = TestSaves.day(saves)
        await m.load()
        #expect(m.state == .ready)
        #expect(m.prompts.map(\.kind) == [.fixed, .fixed, .random])
        #expect(m.prompts.allSatisfy { $0.id < 0 })
        #expect(m.prompts.map(\.templateId) == [11, 12, 13])
        #expect(m.prompts[2].status == .pending)
        #expect(m.renewals.map(\.renewalId) == [31, 32, 33, 34], "every-day ones, and one due today")

        let feeling = m.prompts[0].id
        let walk = m.renewals[0].id
        m.setResponse(feeling, "Tired, a bit sore")
        m.setRenewal(walk, done: true)
        m.setNotes("A note from the train")

        server.offline = false
        saves.kick()
        #expect(await eventually { saves.ops.isEmpty })
        // The server's page already had an answer there (written on the web):
        // both are kept.
        let sent = server.bodies("PATCH", "/api/entry_prompts/1").last.flatMap { ($0["entry_prompt"] as? [String: Any])?["response"] as? String }
        #expect(sent?.hasPrefix("Rested, for once.") == true)
        #expect(sent?.hasSuffix("Tired, a bit sore") == true)
        #expect(server.bodies("PATCH", "/api/entry_renewals/41").count == 1)
        #expect(saves.serverID(feeling) == 1)

        await m.load()
        #expect(m.prompts.first?.id == feeling, "the page keeps the ids it showed")
        #expect(m.response(feeling) == sent)
        #expect(m.renewals.first { $0.id == walk }?.done == true)
        #expect(m.prompts[2].status == .ready, "the fresh question arrived")
    }

    @Test func aNewDayOfflineWithoutSettingsSaysItWillOpenOnline() async {
        let server = TestServer()
        server.offline = true
        let m = TestSaves.day(TestSaves.make(server))
        await m.load()
        guard case .failed(let message) = m.state else { Issue.record("expected a message, got \(m.state)"); return }
        #expect(message.contains("back online"))
    }
}
