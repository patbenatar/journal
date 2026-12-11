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
        #expect(abs(RenewalsSection.slotX(0, 1) - 0.46) < 0.0001)
        #expect(abs(RenewalsSection.slotX(0, 4) - 0.184) < 0.0001)
        #expect(abs(RenewalsSection.slotX(3, 4) - 0.736) < 0.0001)
        #expect(RenewalsSection.lit(0, 4) == 0)
        #expect(RenewalsSection.lit(2, 4) == RenewalsSection.slotX(1, 4))
        #expect(RenewalsSection.lit(4, 4) == 1)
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
