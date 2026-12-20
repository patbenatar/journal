import Foundation
import Observation

/// The signed-in state of the app. The token lives in the Keychain; the
/// account (`Me`) is fetched from the API on launch, and kept on the device
/// so the app opens offline too. Changes go through `saves` (the outbox),
/// and what's kept on the device lives in `store`.
@MainActor
@Observable
final class Session {
    enum State: Equatable { case loading, signedOut, signedIn, failed }

    private(set) var state: State = .loading
    var me: Me? {
        didSet { if let me { store.save(me, "me") } }
    }
    private(set) var token: String?
    let client: APIClient
    let store: LocalStore
    let saves: SaveCenter
    private let tokenBox: TokenBox

    init() {
        let initial = AppEnvironment.isUITesting
            ? (ProcessInfo.processInfo.arguments.contains("-signed-out") ? nil : "ui-test-token")
            : Keychain.readToken()
        let box = TokenBox(initial)
        token = initial
        tokenBox = box
        client = APIClient(transport: AppEnvironment.makeTransport(), tokenProvider: { box.value })
        store = LocalStore.standard()
        saves = SaveCenter(client: client, store: store)
        saves.onUnauthenticated = { [weak self] in self?.signOutLocally() }
        saves.watchNetwork()
        if initial == nil { saves.pause() }
    }

    /// Today, as the server sees it in the user's time zone (which follows
    /// this device's); offline, a kept copy of the account may be from an
    /// earlier day, so the device's own date wins once it's later.
    var today: DayDate {
        let here = DayDate(Date())
        guard let server = me.flatMap({ DayDate($0.today) }) else { return here }
        return max(server, here)
    }

    func restore() async {
        guard token != nil else { state = .signedOut; return }
        await loadMe()
    }

    /// Fetches the account and keeps its time zone in step with this device,
    /// so the server's idea of "today" matches the user's. Offline, the copy
    /// kept on the device stands in.
    func loadMe() async {
        do {
            var current: Me = try await saves.fetch("/api/me")
            let zone = TimeZone.current.identifier
            if current.timeZone != zone {
                current = try await saves.send("PATCH", "/api/me", body: ["user": ["time_zone": zone]])
            }
            adopt(current)
            state = .signedIn
            await keepSettingsCopy()
        } catch APIError.unauthenticated {
            signOutLocally()
        } catch {
            if me == nil, let kept: Me = store.load("me") { me = kept }
            if me == nil { state = .failed } else { state = .signedIn }
        }
    }

    /// The account from the server. What's kept on the device belongs to one
    /// account: another one starts afresh. A note still on its way stays as
    /// typed.
    private func adopt(_ current: Me) {
        if let owner: String = store.load("owner"), owner != current.email {
            store.wipe()
            saves.reset()
        }
        store.save(current.email, "owner")
        var current = current
        if saves.hasPending(SettingsModel.personalContextKey), let typed = me?.personalContext { current.personalContext = typed }
        me = current
    }

    /// Settings as the server has them, so a new day can be laid out offline
    /// (DayModel). Skipped while changes to them are still on their way.
    private func keepSettingsCopy() async {
        guard !saves.ops.contains(where: { $0.path.contains("prompt_templates") || $0.path.contains("/api/renewals") }) else { return }
        if let page: PromptTemplatesPage = try? await saves.fetch("/api/prompt_templates") {
            store.save(page.promptTemplates.map { t in var t = t; t.id = saves.localID(t.id); return t }, SettingsModel.templatesName)
        }
        if let page: RenewalsPage = try? await saves.fetch("/api/renewals") {
            store.save(page.renewals.map { r in var r = r; r.id = saves.localID(r.id); return r }, SettingsModel.renewalsName)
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
            saves.resume()
            return state == .signedIn ? nil : "Signed in, but your journal didn't load. Try again."
        } catch APIError.unauthenticated {
            return "That email and password don't match."
        } catch {
            return error.localizedDescription
        }
    }

    /// Signing out sends what's still waiting first (briefly), then forgets
    /// everything kept on the device.
    func signOut() async {
        _ = await saves.sendAll(timeout: .seconds(5))
        try? await client.delete("/api/session")
        signOutLocally(forgetting: true)
    }

    /// Signed out by the server (the token was revoked) keeps the changes
    /// still on their way, in case the same account signs in again; signing
    /// out on purpose forgets them.
    func signOutLocally(forgetting: Bool = false) {
        Keychain.deleteToken()
        token = nil
        tokenBox.value = nil
        saves.pause()
        if forgetting {
            saves.reset()
            store.wipe()
        }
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
