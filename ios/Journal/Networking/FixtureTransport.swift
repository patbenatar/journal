import Foundation

/// Canned API responses for UI tests (`-ui-testing`), so every screen renders
/// deterministically with no server (CI screenshots). It keeps a little state
/// (today's page, templates) so edits made in a test stick for its duration.
///
/// Scenarios (`-ui-scenario <name>`): `waiting` (today's fresh question is
/// waiting for ChatGPT), `pending` (one is being written), `chatgpt` (ChatGPT
/// writes fresh questions and is connected), `empty` (no past pages).
struct FixtureTransport: APITransport {
    let store = FixtureStore(scenario: UITestLaunch.scenario)

    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data) {
        try? await Task.sleep(for: .milliseconds(UITestLaunch.latencyMilliseconds ?? 120))
        return await store.respond(to: request)
    }
}

actor FixtureStore {
    let scenario: String?
    private var me: [String: Any]
    private var today: [String: Any]
    private var templates: [[String: Any]]
    private var nextId = 500

    init(scenario: String?) {
        self.scenario = scenario
        let todayIso = DayDate(Date()).iso
        let chatgpt = scenario == "chatgpt" || scenario == "waiting"
        me = [
            "email": "demo@example.com",
            "time_zone": TimeZone.current.identifier,
            "today": todayIso,
            "personal_context": "Working on boundaries at work, sleeping badly, and trying to be more present with the kids.",
            "use_recent_entries_for_prompts": true,
            "ai_configured": true,
            "fresh_question_source": chatgpt ? "chatgpt" : "app",
            "chatgpt_deadline_hour": 10,
            "mcp_url": "https://journal.giantcola.app/mcp",
            "connections": chatgpt ? [["id": 1, "name": "ChatGPT", "connected_at": "2026-12-04T16:44:36.233Z", "last_used_at": "2026-12-06T13:02:11.000Z"]] : [],
            "csrf_token": NSNull(),
        ]
        let fresh: [String: Any] = switch scenario ?? "" {
        case "waiting": ["id": 3, "kind": "random", "status": "pending", "source": "chatgpt", "body": "", "response": "", "position": 2]
        case "pending": ["id": 3, "kind": "random", "status": "pending", "source": "openai", "body": "", "response": "", "position": 2]
        default: ["id": 3, "kind": "random", "status": "ready", "source": chatgpt ? "chatgpt" : "openai",
                  "body": "When you imagine letting someone close see you tired and unsure, what do you hope they would do?", "response": "", "position": 2]
        }
        today = [
            "date": todayIso,
            "notes": "",
            "updated_at": "2026-12-06T13:02:11.000Z",
            "prompts": [
                ["id": 1, "kind": "fixed", "status": "ready", "source": "template",
                 "body": "What am I feeling today? How does it present in my body?",
                 "response": "Rested, for once. A little flutter in my chest about tomorrow, but my shoulders are down and my jaw is soft.", "position": 0],
                ["id": 2, "kind": "fixed", "status": "ready", "source": "template", "body": "What am I avoiding today?",
                 "response": scenario == "long" ? Self.longAnswer : "", "position": 1],
                fresh,
            ],
        ]
        templates = [
            ["id": 11, "kind": "fixed", "body": "What am I feeling today? How does it present in my body?", "active": true, "position": 0],
            ["id": 12, "kind": "fixed", "body": "What am I avoiding today?", "active": true, "position": 1],
            ["id": 13, "kind": "random", "body": "A gentle, specific question that helps me look at something I'm working through from a new angle.", "active": true, "position": 0],
        ]
    }

    func respond(to request: APIRequest) -> (status: Int, body: Data) {
        let body = request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let parts = request.path.split(separator: "?")[0].split(separator: "/").map(String.init)  // ["api", ...]
        let route = parts.dropFirst().map { DayDate($0) != nil ? ":date" : (Int($0) != nil ? ":id" : $0) }.joined(separator: "/")
        let todayIso = me["today"] as! String

        // Every save fails, as if the server were down.
        if scenario == "saves-fail", request.method == "PATCH" {
            return json(["error": "unavailable", "message": "The server isn't answering."], status: 503)
        }

        switch (request.method, route) {
        case ("POST", "session"):
            if (body["password"] as? String) == "wrong" {
                return json(["error": "invalid_credentials", "message": "That email and password don't match."], status: 401)
            }
            return json(["token": "ui-test-token"], status: 201)
        case ("DELETE", "session"):
            return (204, Data())

        case ("GET", "me"):
            return json(me)
        case ("PATCH", "me"):
            for (k, v) in body["user"] as? [String: Any] ?? [:] { me[k] = v }
            return json(me)

        case ("GET", "entries"):
            return json(["entries": scenario == "empty" ? [] : Self.history(before: DayDate(todayIso)!), "has_more": false])
        case ("GET", "entries/:date"), ("POST", "entries/:date"):
            let date = parts[2]
            if date == todayIso { return json(today) }
            if request.method == "POST" || DayDate(date)!.day % 3 != 0 { return json(Self.pastEntry(date)) }
            return json(["error": "not_found"], status: 404)
        case ("PATCH", "entries/:date"):
            if parts[2] == todayIso, let notes = (body["entry"] as? [String: Any])?["notes"] { today["notes"] = notes }
            return json(["date": parts[2], "updated_at": "2026-12-06T13:02:11.000Z"])

        case ("POST", "entries/:date/prompts"):
            nextId += 1
            let prompt: [String: Any] = ["id": nextId, "kind": "custom", "status": "ready", "source": "user", "body": "", "response": "", "position": 99]
            today["prompts"] = (today["prompts"] as! [[String: Any]]) + [prompt]
            return json(prompt, status: 201)
        case ("PATCH", "entry_prompts/:id"):
            return json(["id": Int(parts[2])!, "updated_at": "2026-12-06T13:02:11.000Z"])
        case ("DELETE", "entry_prompts/:id"):
            today["prompts"] = (today["prompts"] as! [[String: Any]]).filter { ($0["id"] as! Int) != Int(parts[2])! }
            return (204, Data())
        case ("POST", "entry_prompts/:id/regenerate"):
            return json(["id": Int(parts[2])!, "kind": "random", "status": "pending", "source": "openai", "body": "", "response": "", "position": 2])

        case ("GET", "prompt_templates"):
            return json(["prompt_templates": templates])
        case ("POST", "prompt_templates"):
            nextId += 1
            let t = (body["prompt_template"] as? [String: Any] ?? [:]).merging(["id": nextId, "active": true, "position": 99]) { $1 }
            templates.append(t)
            return json(t, status: 201)
        case ("PATCH", "prompt_templates/:id"):
            return json(templates.first { ($0["id"] as! Int) == Int(parts[2])! } ?? [:])
        case ("DELETE", "prompt_templates/:id"):
            templates.removeAll { ($0["id"] as! Int) == Int(parts[2])! }
            return (204, Data())
        case ("POST", "prompt_templates/reorder"):
            return json(["prompt_templates": templates])

        case ("DELETE", "connections/:id"):
            me["connections"] = []
            return (204, Data())

        default:
            return json(["error": "no_fixture", "message": "No fixture for \(request.method) \(request.path)"], status: 500)
        }
    }

    private func json(_ object: Any, status: Int = 200) -> (status: Int, body: Data) {
        (status, try! JSONSerialization.data(withJSONObject: object))
    }

    static let longAnswer = Array(repeating: "The email to my landlord, mostly. I keep drafting it in my head on the walk to work and then losing my nerve by the time I sit down. It isn't even a hard email. I think I'm avoiding the feeling of asking for something.", count: 6).joined(separator: "\n\n")

    private static let excerpts = [
        "Slept badly again but the walk at lunch helped. Noticed how much I hold my breath before meetings.",
        "Grateful for the long call with my sister. I keep avoiding the conversation about the holidays.",
        "Felt steady most of the day. A small win: I said no to the extra project and nothing fell apart.",
        "",
        "Tired and a little raw after therapy. Writing it down helps it feel smaller.",
        "The kids were wild at dinner and I laughed instead of snapping. That felt like progress.",
        "Anxious about the review on Thursday. My body knows before I do: tight jaw, shallow breaths.",
        "Quiet morning with coffee on the step. I want more mornings like this one.",
    ]

    /// Past pages: every day before today except every third day.
    static func history(before today: DayDate) -> [[String: Any]] {
        (1...24).compactMap { offset -> [String: Any]? in
            let day = today.adding(days: -offset)
            guard day.day % 3 != 0 else { return nil }
            let excerpt = excerpts[offset % excerpts.count]
            return ["date": day.iso, "answered": excerpt.isEmpty ? 0 : 2 + offset % 2, "total": 3, "has_notes": offset % 4 == 0,
                    "excerpt": excerpt, "words": excerpt.split(separator: " ").count * 3]
        }
    }

    static func pastEntry(_ date: String) -> [String: Any] {
        [
            "date": date, "notes": "Quiet evening. Early night.", "updated_at": "2026-12-01T21:02:11.000Z",
            "prompts": [
                ["id": 101, "kind": "fixed", "status": "ready", "source": "template", "body": "What am I feeling today? How does it present in my body?",
                 "response": excerpts[0], "position": 0],
                ["id": 102, "kind": "fixed", "status": "ready", "source": "template", "body": "What am I avoiding today?",
                 "response": "The email to my landlord.", "position": 1],
                ["id": 103, "kind": "random", "status": "ready", "source": "openai", "body": "What would rest look like if you didn't have to earn it?",
                 "response": "", "position": 2],
            ],
        ]
    }
}
