import Foundation

/// What the app keeps on this device so it works offline: the last copy of
/// each page, of Settings and of Past days, and the outbox of changes not yet
/// sent (SaveCenter). One JSON file per thing, in Application Support,
/// readable only once the device has been unlocked since it started, and left
/// out of backups (the server has the journal; this is a copy).
///
/// Writes are gathered for a moment and written together; `writePending()`
/// writes them at once (going to the background). Reads see unwritten
/// values, so nothing is ever read stale.
@MainActor
final class LocalStore {
    let directory: URL
    private var pending: [String: Data] = [:]
    private var writer: Task<Void, Never>?
    private let writeDelay: Duration

    static let encoder = JSONEncoder()
    static let decoder = JSONDecoder()

    init(directory: URL, writeDelay: Duration = .milliseconds(300)) {
        self.directory = directory
        self.writeDelay = writeDelay
        prepare()
    }

    /// The app's store. UI tests get their own, emptied at each launch unless
    /// they ask to keep it (`-ui-keep-store`, for relaunching offline).
    static func standard() -> LocalStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        guard AppEnvironment.isUITesting else { return LocalStore(directory: base.appending(path: "Journal", directoryHint: .isDirectory)) }
        let store = LocalStore(directory: base.appending(path: "JournalUITests", directoryHint: .isDirectory))
        if !UITestLaunch.keepStore { store.wipe() }
        if UITestLaunch.forgetToday { store.remove(DayModel.cacheName(DayDate(Date()))) }
        return store
    }

    func load<T: Decodable>(_ name: String, as type: T.Type = T.self) -> T? {
        guard let data = pending[name] ?? (try? Data(contentsOf: url(name))) else { return nil }
        return try? Self.decoder.decode(T.self, from: data)
    }

    func save<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? Self.encoder.encode(value) else { return }
        pending[name] = data
        guard writer == nil else { return }
        writer = Task { [weak self, writeDelay] in
            try? await Task.sleep(for: writeDelay)
            self?.writePending()
        }
    }

    func remove(_ name: String) {
        pending[name] = nil
        try? FileManager.default.removeItem(at: url(name))
    }

    /// Writes everything gathered so far, now.
    func writePending() {
        writer?.cancel()
        writer = nil
        for (name, data) in pending {
            try? data.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        pending = [:]
    }

    /// Forgets everything (signing out, or another account signing in).
    func wipe() {
        writer?.cancel()
        writer = nil
        pending = [:]
        try? FileManager.default.removeItem(at: directory)
        prepare()
    }

    private func prepare() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private func url(_ name: String) -> URL {
        let safe = name.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
        return directory.appending(path: String(safe) + ".json")
    }
}
