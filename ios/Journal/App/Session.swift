import Foundation
import Observation

/// The signed-in state of the app. The token lives in the Keychain; the
/// account (`Me`) is fetched from the API on launch.
@MainActor
@Observable
final class Session {
    enum State: Equatable { case loading, signedOut, signedIn, failed }

    private(set) var state: State = .loading
    var me: Me?
    private(set) var token: String?
    let client: APIClient
    private let tokenBox: TokenBox

    init() {
        let initial = AppEnvironment.isUITesting
            ? (ProcessInfo.processInfo.arguments.contains("-signed-out") ? nil : "ui-test-token")
            : Keychain.readToken()
        let box = TokenBox(initial)
        token = initial
        tokenBox = box
        client = APIClient(transport: AppEnvironment.makeTransport(), tokenProvider: { box.value })
    }

    /// Today, as the server sees it in the user's time zone.
    var today: DayDate { me.flatMap { DayDate($0.today) } ?? DayDate(Date()) }

    func restore() async {
        guard token != nil else { state = .signedOut; return }
        await loadMe()
    }

    /// Fetches the account and keeps its time zone in step with this device,
    /// so the server's idea of "today" matches the user's.
    func loadMe() async {
        do {
            var current: Me = try await client.get("/api/me")
            let zone = TimeZone.current.identifier
            if current.timeZone != zone {
                current = try await client.send("PATCH", "/api/me", body: ["user": ["time_zone": zone]])
            }
            me = current
            state = .signedIn
        } catch APIError.unauthenticated {
            signOutLocally()
        } catch {
            if me == nil { state = .failed }
        }
    }

    /// Returns a message to show, or nil when signed in.
    func signIn(email: String, password: String) async -> String? {
        struct Body: Encodable { let email: String; let password: String; let deviceName: String }
        struct Payload: Decodable { let token: String }
        do {
            let payload: Payload = try await client.send("POST", "/api/session", body: Body(email: email, password: password, deviceName: "Journal for iOS"))
            if !AppEnvironment.isUITesting { Keychain.save(token: payload.token) }
            token = payload.token
            tokenBox.value = payload.token
            await loadMe()
            return state == .signedIn ? nil : "Signed in, but your journal didn't load. Try again."
        } catch APIError.unauthenticated {
            return "That email and password don't match."
        } catch {
            return error.localizedDescription
        }
    }

    func signOut() async {
        try? await client.delete("/api/session")
        signOutLocally()
    }

    func signOutLocally() {
        Keychain.deleteToken()
        token = nil
        tokenBox.value = nil
        me = nil
        state = .signedOut
    }
}

/// Thread-safe holder so the (Sendable) API client reads the current token.
final class TokenBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: String?
    init(_ value: String?) { _value = value }
    var value: String? {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
