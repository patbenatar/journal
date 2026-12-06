import Foundation

// Shapes of the JSON API. They mirror app/presenters/entry_presenter.rb and
// the controllers under app/controllers/api (and app/frontend/lib/api.ts) —
// change them together.

struct Me: Decodable, Sendable, Equatable {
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

struct Connection: Decodable, Sendable, Equatable, Identifiable {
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

struct EntryPrompt: Decodable, Sendable, Equatable, Identifiable {
    let id: Int
    var kind: PromptKind
    var status: PromptStatus
    var source: String
    var body: String
    var response: String
    var position: Int

    var waitingForChatGPT: Bool { status == .pending && source == "chatgpt" }
}

struct Entry: Decodable, Sendable, Equatable {
    let date: String
    var notes: String
    var prompts: [EntryPrompt]
}

struct EntrySummary: Decodable, Sendable, Equatable, Identifiable {
    let date: String
    let answered: Int
    let total: Int
    let hasNotes: Bool
    let excerpt: String
    let words: Int

    var id: String { date }
}

struct EntriesPage: Decodable, Sendable {
    let entries: [EntrySummary]
    let hasMore: Bool
}

struct PromptTemplate: Decodable, Sendable, Equatable, Identifiable {
    let id: Int
    let kind: PromptKind
    var body: String
    var active: Bool
    var position: Int
}

struct PromptTemplatesPage: Decodable, Sendable {
    let promptTemplates: [PromptTemplate]
}
