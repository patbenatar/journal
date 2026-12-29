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
///   -ui-offline              no request reaches the server
///   -ui-keep-store           keep what the last launch kept on the device
///                            (otherwise it starts empty)
///   -ui-forget-today         …except today's page, as on a new day
///   -ui-still-sky            the sky holds still (as with Reduce Motion), so
///                            XCUITest isn't left waiting for it to settle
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
    static var offline: Bool { flag("-ui-offline") }
    static var keepStore: Bool { flag("-ui-keep-store") }
    static var forgetToday: Bool { flag("-ui-forget-today") }
    static var stillSky: Bool { flag("-ui-still-sky") }

    private static func flag(_ name: String) -> Bool {
        AppEnvironment.isUITesting && ProcessInfo.processInfo.arguments.contains(name)
    }
}
