import Foundation

// Shapes of the JSON API. They mirror app/presenters/entry_presenter.rb and
// the controllers under app/controllers/api (and app/frontend/lib/api.ts) —
// change them together. They're Codable so the phone can keep a copy of them
// (LocalStore). An `id` below zero is a local one: made on this phone and not
// yet sent (SaveCenter swaps it for the server's).

struct Me: Codable, Sendable, Equatable {
    var email: String
    var timeZone: String
    /// The user's today, as the server sees it (yyyy-MM-dd).
    var today: String
    var personalContext: String
    var useRecentEntriesForPrompts: Bool
    var aiConfigured: Bool
    var freshQuestionSource: FreshQuestionSource
    var chatgptDeadlineHour: Int
    var mcpUrl: String
    var connections: [Connection]
}

enum FreshQuestionSource: String, Codable, Sendable, CaseIterable {
    case app, chatgpt
}

struct Connection: Codable, Sendable, Equatable, Identifiable {
    let id: Int
    let name: String
    let connectedAt: Date
    let lastUsedAt: Date?
}

enum PromptKind: String, Codable, Sendable {
    case fixed, random, custom
}

enum PromptStatus: String, Codable, Sendable {
    case ready, pending, failed
}

struct EntryPrompt: Codable, Sendable, Equatable, Identifiable {
    var id: Int
    var kind: PromptKind
    var status: PromptStatus
    var source: String
    var body: String
    /// More to read about the question (Markdown): from Settings for an
    /// everyday one, from ChatGPT for a fresh one; nil when it has none.
    var message: String?
    var response: String
    var position: Int
    /// When the answer started to count on the day's horizon line (a few
    /// words, then a pause, a fold or leaving the page); nil until then, and
    /// again once the answer is erased. The server's `done` mirrors it.
    var completedAt: Date?
    /// The Settings question it came from (nil for your own, or once that's
    /// deleted); how a page laid out offline is matched to the server's.
    var templateId: Int?

    var waitingForChatGPT: Bool { status == .pending && source == "chatgpt" }
    /// A question the user added with +, whose words they can edit. One
    /// ChatGPT added (MCP add_todays_questions) reads like any other.
    var isYourOwn: Bool { kind == .custom && source != "chatgpt" }
    var done: Bool { completedAt != nil }
}

/// What `PATCH /api/entry_prompts/:id` says back when it's told an answer
/// counts (`done: true`).
struct PromptSaved: Codable, Sendable {
    let done: Bool
    let completedAt: Date?
}

struct Entry: Codable, Sendable, Equatable {
    let date: String
    var notes: String
    var prompts: [EntryPrompt]
    /// The day's renewals, in order (absent from older servers).
    var renewals: [EntryRenewal]?
}

/// A renewal on one day's page, and whether it's done.
struct EntryRenewal: Codable, Sendable, Equatable, Identifiable {
    var id: Int
    /// The renewal in Settings it came from (nil once that's deleted, or from older servers).
    var renewalId: Int?
    var name: String
    /// One of the renewal's ideas, picked for this day (nil when it has none).
    var inspiration: String?
    /// The renewal's message (Markdown) as it was that day; nil when it has none.
    var message: String?
    var everyNDays: Int
    var done: Bool
    var completedAt: Date?

    /// It comes now and then rather than every day.
    var occasional: Bool { everyNDays > 1 }
}

struct EntrySummary: Codable, Sendable, Equatable, Identifiable {
    let date: String
    let answered: Int
    let total: Int
    let hasNotes: Bool
    let excerpt: String
    let words: Int

    var id: String { date }
}

struct EntriesPage: Codable, Sendable {
    let entries: [EntrySummary]
    let hasMore: Bool
}

struct PromptTemplate: Codable, Sendable, Equatable, Identifiable {
    var id: Int
    let kind: PromptKind
    var body: String
    /// More to read with an everyday question, opened from its card.
    var message: String?
    var active: Bool
    var position: Int
    /// Paused until this day (yyyy-MM-dd, the first it's back): today's page
    /// leaves it out unless it's answered. Nil when it isn't paused.
    var pausedUntil: String? = nil
}

struct PromptTemplatesPage: Codable, Sendable {
    let promptTemplates: [PromptTemplate]
}

/// One of the user's renewals (Settings → Renewals). `everyNDays` is 1 for
/// every day, or N for once in every N-day window, on a day picked at random.
struct Renewal: Codable, Sendable, Equatable, Identifiable {
    var id: Int
    var name: String
    var everyNDays: Int
    var position: Int
    /// The next days it's due (yyyy-MM-dd); empty for every day.
    var upcoming: [String]
    /// Ideas, one of which comes with it each time it's due.
    var inspirations: [String]
    /// Words to read (Markdown), opened from the renewal on the day page.
    var message: String
    /// Paused until this day (yyyy-MM-dd, the first it's back): today's page
    /// leaves it out unless it's done. Nil when it isn't paused.
    var pausedUntil: String? = nil
}

struct RenewalsPage: Codable, Sendable {
    let renewals: [Renewal]
}
