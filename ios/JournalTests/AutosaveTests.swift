import Foundation
import Testing
@testable import Journal

@MainActor
@Suite struct AutosaveTests {
    @MainActor final class Server {
        var received: [String] = []
        var failuresLeft = 0
        var delay: Duration = .zero
        func save(_ value: String) async throws {
            if delay > .zero { try? await Task.sleep(for: delay) }
            if failuresLeft > 0 { failuresLeft -= 1; throw APIError.network("offline") }
            received.append(value)
        }
    }

    @Test func typingIsSavedOnceAfterAPause() async throws {
        let server = Server()
        let center = SaveCenter()
        let saver = FieldSaver(key: "f", value: "", center: center, delay: .milliseconds(40)) { try await server.save($0) }
        for text in ["H", "He", "Hel", "Hello"] { saver.update(text) }
        #expect(center.status == .saving)
        try await Task.sleep(for: .milliseconds(200))
        #expect(server.received == ["Hello"])
        #expect(center.status == .saved)
        #expect(!saver.isDirty)
    }

    @Test func editsDuringASaveAreSentRightAfter() async throws {
        let server = Server()
        server.delay = .milliseconds(80)
        let saver = FieldSaver(key: "f", value: "", center: nil, delay: .milliseconds(10)) { try await server.save($0) }
        saver.update("first")
        try await Task.sleep(for: .milliseconds(40))  // the save is in flight
        saver.update("first and more")
        try await Task.sleep(for: .milliseconds(400))
        #expect(server.received == ["first", "first and more"])
    }

    @Test func aFailureThatARetryFixesIsNeverShown() async throws {
        let server = Server()
        server.failuresLeft = 2
        let center = SaveCenter()
        let saver = FieldSaver(key: "f", value: "", center: center, delay: .milliseconds(10)) { try await server.save($0) }
        saver.update("kept")
        try await Task.sleep(for: .milliseconds(100))
        #expect(center.status == .saving)
        try await Task.sleep(for: .seconds(2.5))  // first retry after 2s, fails again
        #expect(center.status == .saving)
        try await Task.sleep(for: .seconds(4))  // second retry after 4s more
        #expect(server.received == ["kept"])
        #expect(center.status == .saved)
    }

    @Test func persistentFailuresAreShownUntilASaveWorks() async throws {
        let server = Server()
        server.failuresLeft = 3
        let center = SaveCenter()
        let saver = FieldSaver(key: "f", value: "", center: center, delay: .milliseconds(10)) { try await server.save($0) }
        saver.update("kept")
        try await Task.sleep(for: .seconds(7))  // tries at 0s, 2s and 6s
        #expect(center.status == .failed)
        try await Task.sleep(for: .seconds(8))  // the next retry, at 14s, works
        #expect(server.received == ["kept"])
        #expect(center.status == .saved)
    }

    @Test func flushSendsImmediately() async {
        let server = Server()
        let saver = FieldSaver(key: "f", value: "", center: nil, delay: .seconds(60)) { try await server.save($0) }
        saver.update("before backgrounding")
        await saver.flush()
        #expect(server.received == ["before backgrounding"])
    }
}

@MainActor
@Suite struct DayModelTests {
    private func model() -> DayModel {
        let today = DayDate(Date())
        let client = APIClient(transport: FixtureTransport(), tokenProvider: { "t" })
        UserDefaults.standard.removeObject(forKey: DayModel.showAllKey)
        return DayModel(date: today, today: today, client: client, center: nil)
    }

    @Test func opensOnTheFirstUnansweredQuestion() async {
        let m = model()
        await m.load()
        #expect(m.state == .ready)
        #expect(m.keys == [.prompt(1), .prompt(2), .prompt(3), .notes])
        #expect(m.openKey == .prompt(2), "question 1 is already answered")
        #expect(m.isAnswered(.prompt(1)))
    }

    @Test func addingAQuestionOpensIt() async {
        let m = model()
        await m.load()
        let key = await m.addQuestion()
        #expect(key != nil)
        #expect(m.openKey == key)
        #expect(m.keys.dropLast().last == key, "it joins the end, before the notes")
    }

    @Test func aRefreshNeverOverwritesTyping() async {
        let m = model()
        await m.load()
        m.setResponse(2, "typing right now")
        await m.load()
        #expect(m.response(2) == "typing right now")
    }

    @Test func aFutureDayDoesntLoad() async {
        let today = DayDate(Date())
        let m = DayModel(date: today.adding(days: 1), today: today, client: APIClient(transport: FixtureTransport(), tokenProvider: { nil }), center: nil)
        await m.load()
        #expect(m.state == .future)
    }
}
