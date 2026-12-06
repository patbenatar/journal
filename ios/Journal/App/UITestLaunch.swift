import Foundation

/// Launch arguments UI tests use to open screens directly and pin down
/// things that otherwise depend on the clock. Only honored with -ui-testing.
///
///   -signed-out              start at sign in
///   -ui-scenario <name>      fixture variations (see FixtureTransport)
///   -ui-route past|settings|day:<yyyy-MM-dd>
///   -ui-hour 6.5             the horizon's time of day (0–24, fractional)
///   -ui-latency 1200         fixture responses take this long (default 120ms)
///   -ui-dark                 dark appearance
///   -ui-saved-seconds 5      how long the Saved pill stays (default 4 in UI tests)
enum UITestLaunch {
    static func value(after flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard AppEnvironment.isUITesting, let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var scenario: String? { value(after: "-ui-scenario") }
    static var route: String? { value(after: "-ui-route") }
    static var hour: Double? { value(after: "-ui-hour").flatMap(Double.init) }
    static var latencyMilliseconds: Int? { value(after: "-ui-latency").flatMap(Int.init) }
    /// Slow CI simulators can miss a pill that's gone in a second, so UI tests
    /// hold it for 4 unless told otherwise.
    static var savedSeconds: Double? {
        guard AppEnvironment.isUITesting else { return nil }
        return value(after: "-ui-saved-seconds").flatMap(Double.init) ?? 4
    }
}
