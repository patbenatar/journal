import Foundation
import Observation
import UIKit

/// The app's save model, as on the web (app/frontend/lib/useAutosave.ts):
/// there are no save buttons. Each editable field has a `FieldSaver` that
///
/// * saves `delay` after the last change, never more than one request in
///   flight — edits made meanwhile are sent right after;
/// * retries failures with backoff, quietly: nothing is shown unless saving
///   keeps failing (three attempts in a row), and then "Not saved" stays
///   until a retry succeeds;
/// * flushes at once when the app goes to the background, inside a
///   background task so iOS lets the request finish.
@MainActor
@Observable
final class SaveCenter {
    enum Status: Equatable { case idle, saving, saved, failed }

    private var states: [String: FieldState] = [:]
    /// Bumped on every successful save (UI tests read it; nothing shows it).
    private(set) var savedTick = 0
    @ObservationIgnored private var savers: [String: WeakSaver] = [:]

    enum FieldState { case dirty, saving, failed }

    var status: Status {
        if states.values.contains(.failed) { return .failed }
        if states.values.contains(where: { $0 != .failed }) { return .saving }
        return savedTick > 0 ? .saved : .idle
    }

    func set(_ key: String, _ state: FieldState?) {
        states[key] = state
    }

    func markSaved(_ key: String) {
        states[key] = nil
        savedTick += 1
    }

    func register(_ saver: FieldSaver) {
        savers[saver.key] = WeakSaver(saver: saver)
    }

    func unregister(_ key: String) {
        savers[key] = nil
    }

    /// Sends every pending edit now (the app is going to the background).
    func flushAll() {
        let pending = savers.values.compactMap(\.saver)
        guard !pending.isEmpty else { return }
        let task = UIApplication.shared.beginBackgroundTask(withName: "Save writing")
        Task {
            await withTaskGroup(of: Void.self) { group in
                for saver in pending { group.addTask { await saver.flush() } }
            }
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    private struct WeakSaver { weak var saver: FieldSaver? }
}

@MainActor
final class FieldSaver {
    let key: String
    private let save: @MainActor (String) async throws -> Void
    private weak var center: SaveCenter?
    private let delay: Duration

    private(set) var latest: String
    private(set) var saved: String
    private var inFlight = false
    private var timer: Task<Void, Never>?
    private var backoff: Duration = .seconds(2)
    private static let maxBackoff: Duration = .seconds(30)
    /// Failed attempts in a row. A blip that a retry fixes is never shown.
    private var failures = 0
    static let failuresBeforeShowing = 3

    init(key: String, value: String, center: SaveCenter?, delay: Duration = .milliseconds(600),
         save: @escaping @MainActor (String) async throws -> Void) {
        self.key = key
        self.latest = value
        self.saved = value
        self.center = center
        self.delay = delay
        self.save = save
        center?.register(self)
    }

    var isDirty: Bool { latest != saved }

    /// The field changed: save after a short pause.
    func update(_ value: String) {
        latest = value
        guard isDirty else { return }
        center?.set(key, inFlight ? .saving : .dirty)
        schedule(after: delay)
    }

    /// Save now (backgrounding, leaving a screen).
    func flush() async {
        timer?.cancel()
        await run()
    }

    private func schedule(after wait: Duration) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    private func run() async {
        guard isDirty else {
            if !inFlight { center?.set(key, nil) }
            return
        }
        guard !inFlight else { return }  // the save in flight re-checks when it finishes
        let sending = latest
        inFlight = true
        center?.set(key, .saving)
        do {
            try await save(sending)
            saved = sending
            backoff = .seconds(2)
            failures = 0
            inFlight = false
            if isDirty {
                await run()
            } else {
                center?.markSaved(key)
            }
        } catch {
            inFlight = false
            failures += 1
            center?.set(key, failures >= Self.failuresBeforeShowing ? .failed : .saving)
            schedule(after: backoff)
            backoff = min(backoff * 2, Self.maxBackoff)
        }
    }
}
