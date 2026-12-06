import SwiftUI

/// Where the app talks to, and how. UI tests launch with `-ui-testing`, which
/// swaps in canned fixtures so screens render without a server.
enum AppEnvironment {
    static var isUITesting: Bool { ProcessInfo.processInfo.arguments.contains("-ui-testing") }

    /// `-AppleInterfaceStyle Dark` doesn't reach the iOS 26 simulator, so UI
    /// tests force the scheme from it (or `-ui-dark`) explicitly.
    static var uiTestColorScheme: ColorScheme? {
        guard isUITesting else { return nil }
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-ui-dark") { return .dark }
        if let i = args.firstIndex(of: "-AppleInterfaceStyle"), args.indices.contains(i + 1) {
            return args[i + 1].lowercased() == "dark" ? .dark : .light
        }
        return .light
    }

    static var apiBaseURL: URL {
        if let raw = ProcessInfo.processInfo.environment["JOURNAL_API_BASE_URL"], let url = URL(string: raw) { return url }
        if let raw = Bundle.main.object(forInfoDictionaryKey: "JournalAPIBaseURL") as? String, let url = URL(string: raw) { return url }
        return URL(string: "https://journal.giantcola.app")!
    }

    /// Web pages the app hands off to (password reset, account changes).
    static func webURL(_ path: String) -> URL { URL(string: path, relativeTo: apiBaseURL)!.absoluteURL }

    static func makeTransport() -> APITransport {
        isUITesting ? FixtureTransport() : HTTPTransport(baseURL: apiBaseURL)
    }
}
