import Foundation
import Testing
@testable import Journal

struct StubTransport: APITransport {
    let status: Int
    let body: String
    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data) { (status, Data(body.utf8)) }
}

/// Records what was sent, for checking request shapes.
final class RecordingTransport: APITransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [(APIRequest, String?)] = []
    var requests: [(APIRequest, String?)] { lock.withLock { _requests } }

    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data) {
        lock.withLock { _requests.append((request, token)) }
        return (200, Data("{}".utf8))
    }
}

@Suite struct APIClientTests {
    @Test func decodesTheAccountFromSnakeCase() async throws {
        let store = FixtureStore(scenario: "chatgpt")
        let (status, body) = await store.respond(to: APIRequest(method: "GET", path: "/api/me", body: nil))
        #expect(status == 200)
        let client = APIClient(transport: StubTransport(status: status, body: String(decoding: body, as: UTF8.self)), tokenProvider: { "t" })
        let me: Me = try await client.get("/api/me")
        #expect(me.email == "demo@example.com")
        #expect(me.freshQuestionSource == .chatgpt)
        #expect(me.chatgptDeadlineHour == 10)
        #expect(me.connections.first?.name == "ChatGPT")
        #expect(me.connections.first?.lastUsedAt != nil)
    }

    @Test func mapsStatusesToErrors() async {
        struct Anything: Decodable {}
        let unauthenticated = APIClient(transport: StubTransport(status: 401, body: #"{"error":"unauthenticated"}"#), tokenProvider: { nil })
        await #expect(throws: APIError.unauthenticated) { let _: Anything = try await unauthenticated.get("/api/me") }

        let missing = APIClient(transport: StubTransport(status: 404, body: #"{"error":"not_found"}"#), tokenProvider: { nil })
        await #expect(throws: APIError.notFound) { let _: Anything = try await missing.get("/api/entries/2026-01-01") }

        let invalid = APIClient(transport: StubTransport(status: 422, body: #"{"error":"invalid","messages":["Body is too long"]}"#), tokenProvider: { nil })
        await #expect(throws: APIError.server("Body is too long")) { let _: Anything = try await invalid.get("/api/me") }
    }

    @Test func sendsTheTokenAndSnakeCaseBodies() async throws {
        let transport = RecordingTransport()
        let client = APIClient(transport: transport, tokenProvider: { "device-token" })
        struct Body: Encodable { let deviceName: String }
        try await client.send("POST", "/api/session", body: Body(deviceName: "Journal for iOS"))
        let (request, token) = try #require(transport.requests.first)
        #expect(token == "device-token")
        #expect(request.method == "POST")
        #expect(String(decoding: request.body ?? Data(), as: UTF8.self) == #"{"device_name":"Journal for iOS"}"#)
    }
}

@Suite struct DayDateTests {
    @Test func parsesAndFormatsWithoutShiftingTheDay() throws {
        let day = try #require(DayDate("2026-12-06"))
        #expect(day.iso == "2026-12-06")
        #expect(day.title.contains("December 6"))
        #expect(day.adding(days: 1).iso == "2026-12-07")
        #expect(day.adding(days: -6).iso == "2026-11-30")
        #expect(DayDate("2026-13-01") == nil)
        #expect(DayDate("nope") == nil)
        #expect(DayDate("2026-12-05")! < day)
    }
}
