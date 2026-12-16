import Foundation
import Testing
@testable import Journal

@MainActor
@Suite struct RenewalMarkTests {
    @Test func eachPartOfTheDayHasItsMark() {
        #expect(DayPeriod(hour: 4.4) == .night)
        #expect(DayPeriod(hour: 4.5) == .dawn)
        #expect(DayPeriod(hour: 8.49) == .dawn)
        #expect(DayPeriod(hour: 8.5) == .day)
        #expect(DayPeriod(hour: 18.49) == .day)
        #expect(DayPeriod(hour: 18.5) == .dusk)
        #expect(DayPeriod(hour: 20.5) == .night)
        #expect(DayPeriod(hour: 23.9) == .night)
        #expect(DayPeriod(hour: 24.2) == .night)
    }

    @Test func slotsSpreadAlongTheLineAndTheLightReachesTheLastFilledOne() {
        #expect(abs(HorizonLine.slotX(0, 1) - 0.46) < 0.0001)
        #expect(abs(HorizonLine.slotX(0, 4) - 0.184) < 0.0001)
        #expect(abs(HorizonLine.slotX(3, 4) - 0.736) < 0.0001)
        #expect(HorizonLine.lit(0, 4) == 0)
        #expect(HorizonLine.lit(2, 4) == HorizonLine.slotX(1, 4))
        #expect(HorizonLine.lit(4, 4) == 1)
    }

    @Test func decodesADaysRenewals() async throws {
        let store = FixtureStore(scenario: nil)
        let (_, body) = await store.respond(to: APIRequest(method: "GET", path: "/api/entries/\(DayDate(Date()).iso)", body: nil))
        let entry = try APIClient.decoder.decode(Entry.self, from: body)
        let renewals = try #require(entry.renewals)
        #expect(renewals.map(\.id) == [41, 42, 43, 44])
        #expect(renewals[1].done && renewals[1].completedAt != nil)
        #expect(renewals[3].occasional)
        #expect(!renewals[0].occasional)
    }
}

/// Answers like the fixtures, except that every save fails.
private struct SavesFailTransport: APITransport {
    let store = FixtureStore(scenario: nil)
    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data) {
        if request.method == "PATCH" { return (503, Data(#"{"error":"unavailable","message":"Down"}"#.utf8)) }
        return await store.respond(to: request)
    }
}

@MainActor
@Suite struct DayModelRenewalTests {
    private func model(_ transport: APITransport = FixtureTransport()) -> DayModel {
        let today = DayDate(Date())
        UserDefaults.standard.removeObject(forKey: DayModel.renewalsExpandedKey)
        return DayModel(date: today, today: today, client: APIClient(transport: transport, tokenProvider: { "t" }), center: nil)
    }

    @Test func tickingOneOffShowsAtOnceAndSticks() async throws {
        let m = model()
        await m.load()
        #expect(m.renewalsDone == 1)
        m.setRenewal(41, done: true)
        #expect(m.renewalsDone == 2, "at once, before the server answers")
        #expect(m.renewals.first?.completedAt != nil)
        try await Task.sleep(for: .milliseconds(400))
        #expect(m.renewals.first?.done == true)
        await m.load()
        #expect(m.renewalsDone == 2, "the server kept it")
    }

    @Test func aFailedSavePutsItBack() async throws {
        let m = model(SavesFailTransport())
        await m.load()
        m.setRenewal(41, done: true)
        #expect(m.renewals.first?.done == true)
        try await Task.sleep(for: .milliseconds(300))
        #expect(m.renewals.first?.done == false)
    }

    @Test func allDoneOnlyWhenEveryOneIs() async {
        let m = model()
        await m.load()
        #expect(!m.allRenewalsDone)
        for id in [41, 43, 44] { m.setRenewal(id, done: true) }
        #expect(m.allRenewalsDone)
        m.setRenewal(42, done: false)
        #expect(!m.allRenewalsDone)
    }

    @Test func theOpenListIsRemembered() {
        let m = model()
        #expect(!m.renewalsExpanded)
        m.renewalsExpanded = true
        let again = DayModel(date: m.date, today: m.date, client: APIClient(transport: FixtureTransport(), tokenProvider: { "t" }), center: nil)
        #expect(again.renewalsExpanded)
        UserDefaults.standard.removeObject(forKey: DayModel.renewalsExpandedKey)
    }
}

@MainActor
@Suite struct HorizonLineTests {
    private func model(_ scenario: String? = nil) -> DayModel {
        let today = DayDate(Date())
        return DayModel(date: today, today: today, client: APIClient(transport: ScenarioTransport(store: FixtureStore(scenario: scenario)), tokenProvider: { "t" }), center: nil)
    }

    @Test func aFewWordsAreThree() {
        #expect(DayModel.words("") == 0)
        #expect(DayModel.words("  ok \n") == 1)
        #expect(DayModel.words("tired but okay") == 3)
        #expect(DayModel.words("tired\nbut\tokay today") == 4)
        #expect(DayModel.wordsToCount == 3)
    }

    @Test func finishedItemsGoInTheOrderTheyWereFinished() {
        let t = Date(timeIntervalSince1970: 1_000)
        let order = DayModel.completionOrder([
            (.renewal(1), t.addingTimeInterval(30)),
            (.prompt(7), nil),
            (.prompt(8), t),
            (.renewal(2), t.addingTimeInterval(30)),
            (.prompt(9), t.addingTimeInterval(10)),
        ])
        #expect(order == [.prompt(8), .prompt(9), .renewal(1), .renewal(2)], "by time; ties keep the page's order; unfinished left out")
    }

    @Test func theLineHoldsEveryRenewalAndQuestion() async {
        let m = model()
        await m.load()
        #expect(m.horizonTotal == 7, "four renewals and three questions; the notes aren't on it")
        #expect(m.horizonDone == 2, "one renewal and one answered question")
        #expect(m.doneInOrder.count == 2)
        #expect(!m.allHorizonDone)
    }

    @Test func anAnswerCountsOnlyWithAFewWordsAndErasingItUndoesIt() async throws {
        let m = model()
        await m.load()
        #expect(!m.markPromptDone(2), "an empty answer can't count")
        m.setResponse(2, "just two")
        #expect(!m.markPromptDone(2))
        m.setResponse(2, "now three words")
        #expect(m.markPromptDone(2))
        #expect(m.isDone(.prompt(2)))
        #expect(m.horizonDone == 3)
        #expect(!m.markPromptDone(2), "only once")

        try await Task.sleep(for: .milliseconds(400))
        m.setResponse(2, "now three words, and more")
        #expect(m.isDone(.prompt(2)), "writing more never takes it back")
        m.setResponse(2, "  ")
        #expect(!m.isDone(.prompt(2)), "erasing it does")
        #expect(m.horizonDone == 2)
    }

    @Test func leavingCountsEveryAnswerWithAFewWords() async {
        let m = model()
        await m.load()
        m.setResponse(3, "I hope they would stay")
        m.finishAnsweredQuietly()
        #expect(m.isDone(.prompt(3)))
        #expect(!m.isDone(.prompt(2)), "an empty one doesn't")
    }

    @Test func everythingDoneFinishesTheDay() async {
        let m = model("all-done")
        await m.load()
        #expect(m.allHorizonDone)
        #expect(m.lastCompletedAt != nil)
    }
}

/// The fixtures for one scenario.
private struct ScenarioTransport: APITransport {
    let store: FixtureStore
    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data) {
        await store.respond(to: request)
    }
}

@Suite struct RenewalIdeasTests {
    @Test func aPastedListLosesItsMarkers() {
        #expect(RenewalIdeasView.clean("- Write them a letter") == "Write them a letter")
        #expect(RenewalIdeasView.clean("  • Play our song ") == "Play our song")
        #expect(RenewalIdeasView.clean("12. Sit by the water") == "Sit by the water")
        #expect(RenewalIdeasView.clean("[ ] Light a candle") == "Light a candle")
        #expect(RenewalIdeasView.clean("1990s photos") == "1990s photos")
        #expect(RenewalIdeasView.clean("-not a marker") == "-not a marker")
        #expect(RenewalIdeasView.clean("* Light a candle") == "Light a candle")
        #expect(RenewalIdeasView.clean("*Light a candle") == "Light a candle")
        #expect(RenewalIdeasView.clean("•Walk the old route") == "Walk the old route")
    }
}

@Suite struct RenewalMessageTests {
    @Test func aMessageIsSetOutFromItsMarkdown() {
        let blocks = MessageText.blocks("# For heavy mornings\n- I am allowed to rest.\n* This will pass.\n\nBreathe in for four,\nout for six.\n> Be where your feet are.\n1. Name one good thing\n2) Let tomorrow wait")
        #expect(blocks == [
            .heading(level: 1, text: "For heavy mornings"),
            .bullets(["I am allowed to rest.", "This will pass."]),
            .paragraph(["Breathe in for four,", "out for six."]),
            .quote(["Be where your feet are."]),
            .numbered(["Name one good thing", "Let tomorrow wait"]),
        ])
        #expect(MessageText.blocks("").isEmpty)
        #expect(String(MessageText.inline("**Breathe** slowly").characters) == "Breathe slowly")
    }

    @Test func aDaysRenewalCarriesItsMessage() async throws {
        let store = FixtureStore(scenario: nil)
        let (_, body) = await store.respond(to: APIRequest(method: "GET", path: "/api/entries/\(DayDate(Date()).iso)", body: nil))
        let entry = try APIClient.decoder.decode(Entry.self, from: body)
        let renewals = try #require(entry.renewals)
        #expect(renewals[2].message?.contains("Before sleep") == true)
        #expect(renewals[0].message == nil)
    }

    @Test func aQuestionCanCarryAMessage() async throws {
        let store = FixtureStore(scenario: nil)
        let (_, body) = await store.respond(to: APIRequest(method: "GET", path: "/api/entries/\(DayDate(Date()).iso)", body: nil))
        let entry = try APIClient.decoder.decode(Entry.self, from: body)
        #expect(entry.prompts[1].message?.contains("Where it hides") == true)
        #expect(entry.prompts[0].message == nil)
        let (_, templates) = await store.respond(to: APIRequest(method: "GET", path: "/api/prompt_templates", body: nil))
        let page = try APIClient.decoder.decode(PromptTemplatesPage.self, from: templates)
        #expect(page.promptTemplates[1].message?.contains("Where it hides") == true)
        #expect(page.promptTemplates[0].message == nil)
    }
}
