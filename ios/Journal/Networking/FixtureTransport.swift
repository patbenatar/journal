import Foundation

/// Canned API responses for UI tests (`-ui-testing`), so every screen renders
/// deterministically with no server (CI screenshots). It keeps a little state
/// (today's page, templates) so edits made in a test stick for its duration.
///
/// Scenarios (`-ui-scenario <name>`): `waiting` (today's fresh question is
/// waiting for ChatGPT), `pending` (one is being written), `chatgpt` (ChatGPT
/// writes fresh questions and is connected), `empty` (no past pages),
/// `renewals-done` / `all-done` (every renewal and every question of today
/// is done, so the line's finale shows), `no-renewals` (none set up),
/// `chatgpt-added` (ChatGPT added a question of its own, with a message).
struct FixtureTransport: APITransport {
    let store = FixtureStore(scenario: UITestLaunch.scenario)

    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data) {
        try? await Task.sleep(for: .milliseconds(UITestLaunch.latencyMilliseconds ?? 120))
        if UITestLaunch.offline { throw APIError.network("The Internet connection appears to be offline.") }
        return await store.respond(to: request)
    }
}

actor FixtureStore {
    let scenario: String?
    private var me: [String: Any]
    private var today: [String: Any]
    private var templates: [[String: Any]]
    private var renewals: [[String: Any]]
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
        let allDone = scenario == "renewals-done" || scenario == "all-done"
        let earlier = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-2 * 3600))
        let fresh: [String: Any] = switch scenario ?? "" {
        case "waiting": ["id": 3, "kind": "random", "template_id": 13, "status": "pending", "source": "chatgpt", "body": "", "response": "", "position": 2, "done": false, "completed_at": NSNull()]
        case "pending": ["id": 3, "kind": "random", "template_id": 13, "status": "pending", "source": "openai", "body": "", "response": "", "position": 2, "done": false, "completed_at": NSNull()]
        default: ["id": 3, "kind": "random", "template_id": 13, "status": "ready", "source": chatgpt ? "chatgpt" : "openai",
                  "body": "When you imagine letting someone close see you tired and unsure, what do you hope they would do?",
                  "response": allDone ? "That they'd sit with me and not try to fix it." : "", "position": 2,
                  "done": allDone, "completed_at": allDone ? earlier : NSNull()]
        }
        let avoiding = scenario == "long" ? Self.longAnswer : allDone ? "The email to my landlord, again." : ""
        let todays: [[String: Any]] = scenario == "no-renewals" ? [] : [
            ["id": 41, "renewal_id": 31, "name": "Walk outside", "every_n_days": 1, "done": allDone, "completed_at": allDone ? earlier : NSNull()],
            ["id": 42, "renewal_id": 32, "name": "Stretch for ten minutes", "every_n_days": 1, "done": true, "completed_at": earlier],
            ["id": 43, "renewal_id": 33, "name": "Read before bed", "message": Self.readingMessage, "every_n_days": 1, "done": allDone, "completed_at": allDone ? earlier : NSNull()],
            ["id": 44, "renewal_id": 34, "name": "Call someone I love", "inspiration": "Your sister, about nothing in particular", "every_n_days": 3, "done": allDone, "completed_at": allDone ? earlier : NSNull()],
        ]
        let soon = { (days: Int) in DayDate(Date()).adding(days: days).iso }
        renewals = scenario == "no-renewals" ? [] : [
            ["id": 31, "name": "Walk outside", "every_n_days": 1, "position": 0, "upcoming": [], "inspirations": [], "message": ""],
            ["id": 32, "name": "Stretch for ten minutes", "every_n_days": 1, "position": 1, "upcoming": [], "inspirations": [], "message": ""],
            ["id": 33, "name": "Read before bed", "every_n_days": 1, "position": 2, "upcoming": [], "inspirations": [], "message": Self.readingMessage],
            ["id": 34, "name": "Call someone I love", "every_n_days": 3, "position": 3, "upcoming": [soon(0), soon(4), soon(6)],
             "inspirations": ["Your sister, about nothing in particular", "An old friend you miss", "Grandma, just to hear her voice"], "message": ""],
        ]
        today = [
            "date": todayIso,
            "notes": "",
            "updated_at": "2026-12-06T13:02:11.000Z",
            "renewals": todays,
            "prompts": [
                ["id": 1, "kind": "fixed", "status": "ready", "source": "template", "template_id": 11,
                 "body": "What am I feeling today? How does it present in my body?",
                 "response": "Rested, for once. A little flutter in my chest about tomorrow, but my shoulders are down and my jaw is soft.", "position": 0,
                 "done": true, "completed_at": earlier],
                ["id": 2, "kind": "fixed", "status": "ready", "source": "template", "template_id": 12, "body": "What am I avoiding today?",
                 "message": Self.avoidingMessage, "response": avoiding, "position": 1, "done": !avoiding.isEmpty, "completed_at": avoiding.isEmpty ? NSNull() : earlier],
                fresh,
            ] + (scenario == "chatgpt-added" ? [
                ["id": 4, "kind": "custom", "status": "ready", "source": "chatgpt", "body": "Who could you call tonight, just to hear their voice?",
                 "message": "- Your sister\n- An old friend you miss", "response": "", "position": 3, "done": false, "completed_at": NSNull()],
            ] : []),
        ]
        templates = [
            ["id": 11, "kind": "fixed", "body": "What am I feeling today? How does it present in my body?", "active": true, "position": 0],
            ["id": 12, "kind": "fixed", "body": "What am I avoiding today?", "message": Self.avoidingMessage, "active": true, "position": 1],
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
            if date == todayIso { return json(shownToday(todayIso)) }
            if request.method == "POST" || DayDate(date)!.day % 3 != 0 { return json(Self.pastEntry(date)) }
            return json(["error": "not_found"], status: 404)
        case ("PATCH", "entries/:date"):
            if parts[2] == todayIso, let notes = (body["entry"] as? [String: Any])?["notes"] { today["notes"] = notes }
            return json(["date": parts[2], "updated_at": "2026-12-06T13:02:11.000Z"])

        case ("POST", "entries/:date/prompts"):
            nextId += 1
            let asked = (body["entry_prompt"] as? [String: Any])?["body"] as? String ?? ""
            let prompt: [String: Any] = ["id": nextId, "kind": "custom", "status": "ready", "source": "user", "body": asked, "response": "", "position": 99,
                                         "done": false, "completed_at": NSNull()]
            today["prompts"] = (today["prompts"] as! [[String: Any]]) + [prompt]
            return json(prompt, status: 201)
        case ("PATCH", "entry_prompts/:id"):
            // Like the server: an answer counts only with words in it, keeps
            // the first time it counted, and erasing it clears that.
            let id = Int(parts[2])!
            let fields = body["entry_prompt"] as? [String: Any] ?? [:]
            var list = today["prompts"] as! [[String: Any]]
            guard let i = list.firstIndex(where: { ($0["id"] as! Int) == id }) else {
                return json(["id": id, "updated_at": "2026-12-06T13:02:11.000Z", "done": false, "completed_at": NSNull()])
            }
            for key in ["response", "body"] { if let v = fields[key] { list[i][key] = v } }
            let answered = !((list[i]["response"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !answered {
                list[i]["completed_at"] = NSNull()
            } else if let done = fields["done"] as? Bool {
                list[i]["completed_at"] = done ? (list[i]["completed_at"] as? String ?? ISO8601DateFormatter().string(from: Date())) : NSNull()
            }
            list[i]["done"] = list[i]["completed_at"] is String
            today["prompts"] = list
            return json(["id": id, "updated_at": "2026-12-06T13:02:11.000Z", "done": list[i]["done"]!, "completed_at": list[i]["completed_at"]!])
        case ("DELETE", "entry_prompts/:id"):
            today["prompts"] = (today["prompts"] as! [[String: Any]]).filter { ($0["id"] as! Int) != Int(parts[2])! }
            return (204, Data())
        case ("POST", "entry_prompts/:id/regenerate"):
            let id = Int(parts[2])!
            var list = today["prompts"] as! [[String: Any]]
            if let i = list.firstIndex(where: { ($0["id"] as! Int) == id }) {
                for (k, v) in ["status": "pending", "source": "openai", "body": "", "message": NSNull()] as [String: Any] { list[i][k] = v }
                today["prompts"] = list
            }
            return json(["id": id, "kind": "random", "status": "pending", "source": "openai", "body": "", "response": "", "position": 2,
                         "done": false, "completed_at": NSNull()])

        case ("GET", "prompt_templates"):
            return json(["prompt_templates": templates])
        case ("POST", "prompt_templates"):
            nextId += 1
            let t = (body["prompt_template"] as? [String: Any] ?? [:]).merging(["id": nextId, "active": true, "position": 99]) { $1 }
            templates.append(t)
            joinToday(nextId)
            return json(t, status: 201)
        case ("PATCH", "prompt_templates/:id"):
            guard let i = templates.firstIndex(where: { ($0["id"] as! Int) == Int(parts[2])! }) else { return json(["error": "not_found"], status: 404) }
            for (k, v) in body["prompt_template"] as? [String: Any] ?? [:] { templates[i][k] = v }
            joinToday(templates[i]["id"] as! Int)
            return json(templates[i])
        case ("DELETE", "prompt_templates/:id"):
            joinToday(Int(parts[2])!, removing: true)
            templates.removeAll { ($0["id"] as! Int) == Int(parts[2])! }
            return (204, Data())
        case ("POST", "prompt_templates/reorder"):
            return json(["prompt_templates": templates])

        case ("PATCH", "entry_renewals/:id"):
            let id = Int(parts[2])!
            let done = (body["entry_renewal"] as? [String: Any])?["done"] as? Bool ?? false
            var list = today["renewals"] as! [[String: Any]]
            guard let i = list.firstIndex(where: { ($0["id"] as! Int) == id }) else { return json(["error": "not_found"], status: 404) }
            list[i]["done"] = done
            list[i]["completed_at"] = done ? ISO8601DateFormatter().string(from: Date()) : NSNull()
            today["renewals"] = list
            return json(list[i])

        case ("GET", "renewals"):
            return json(["renewals": renewals])
        case ("POST", "renewals"):
            nextId += 1
            let fields = body["renewal"] as? [String: Any] ?? [:]
            let renewal: [String: Any] = ["id": nextId, "name": fields["name"] ?? "", "every_n_days": fields["every_n_days"] ?? 1,
                                          "position": renewals.count, "upcoming": [], "inspirations": [], "message": ""]
            renewals.append(renewal)
            return json(renewal, status: 201)
        case ("PATCH", "renewals/:id"):
            let id = Int(parts[2])!
            guard let i = renewals.firstIndex(where: { ($0["id"] as! Int) == id }) else { return json(["error": "not_found"], status: 404) }
            for (k, v) in body["renewal"] as? [String: Any] ?? [:] { renewals[i][k] = v }
            let every = renewals[i]["every_n_days"] as? Int ?? 1
            let start = DayDate(Date())
            renewals[i]["upcoming"] = every > 1 ? [1, 1 + every, 1 + 2 * every].map { start.adding(days: $0).iso } : []
            return json(renewals[i])
        case ("DELETE", "renewals/:id"):
            renewals.removeAll { ($0["id"] as! Int) == Int(parts[2])! }
            return (204, Data())
        case ("POST", "renewals/reorder"):
            let ids = body["ids"] as? [Int] ?? []
            renewals.sort { (ids.firstIndex(of: $0["id"] as! Int) ?? .max) < (ids.firstIndex(of: $1["id"] as! Int) ?? .max) }
            return json(["renewals": renewals])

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

    /// Read before bed's message (made up), in Markdown.
    static let avoidingMessage = "## Where it hides\n\n- The task you keep moving to tomorrow.\n- The talk you rehearse in the shower.\n\n> Naming it is enough for today."
    static let readingMessage = "# Before sleep\n\n- Put the phone in the other room.\n- Read until the words blur.\n\n**If sleep won't come:** a page is still rest.\n\n> Rest is part of the work."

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
    /// Like the server (Prompts::JoinToday): an everyday question added in
    /// Settings joins today's page once it has words, and until it's answered
    /// follows Settings. (Templates the fixtures start with are older than the page.)
    /// Today's page as the server shows it: a question or renewal paused in
    /// Settings is left out unless it's answered or done.
    private func shownToday(_ todayIso: String) -> [String: Any] {
        func paused(_ list: [[String: Any]], _ id: Any?) -> Bool {
            guard let id = id as? Int, let until = list.first(where: { $0["id"] as? Int == id })?["paused_until"] as? String else { return false }
            return until > todayIso
        }
        var page = today
        page["prompts"] = (today["prompts"] as! [[String: Any]]).filter { p in
            !(paused(templates, p["template_id"]) && ((p["response"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        page["renewals"] = (today["renewals"] as! [[String: Any]]).filter { r in
            !(paused(renewals, r["renewal_id"]) && r["done"] as? Bool != true)
        }
        return page
    }

    private func joinToday(_ templateId: Int, removing: Bool = false) {
        guard templateId > 100, let template = templates.first(where: { ($0["id"] as! Int) == templateId }),
              template["kind"] as? String == "fixed" else { return }
        var list = today["prompts"] as! [[String: Any]]
        let index = list.firstIndex { $0["template_id"] as? Int == templateId }
        if let index, !((list[index]["response"] as? String) ?? "").isEmpty { return }
        let body = (template["body"] as? String) ?? ""
        if removing || body.isEmpty || template["active"] as? Bool == false {
            if let index { list.remove(at: index) }
        } else if let index {
            list[index]["body"] = body
            list[index]["message"] = template["message"] ?? NSNull()
        } else {
            nextId += 1
            list.append(["id": nextId, "kind": "fixed", "status": "ready", "source": "template", "body": body, "message": template["message"] ?? NSNull(),
                         "response": "", "position": 98, "done": false, "completed_at": NSNull(), "template_id": templateId])
        }
        today["prompts"] = list
    }

    static func history(before today: DayDate) -> [[String: Any]] {
        (1...24).compactMap { offset -> [String: Any]? in
            let day = today.adding(days: -offset)
            guard day.day % 3 != 0 else { return nil }
            let excerpt = excerpts[offset % excerpts.count]
            return ["date": day.iso, "answered": excerpt.isEmpty ? 0 : 2 + offset % 2, "total": 3, "has_notes": offset % 4 == 0,
                    "excerpt": excerpt, "words": excerpt.split(separator: " ").count * 3]
        }
    }

    /// The device's UTC offset ("+01:00"), so a past page's times are local.
    private static var pastOffset: String {
        let seconds = TimeZone.current.secondsFromGMT()
        return String(format: "%@%02d:%02d", seconds < 0 ? "-" : "+", abs(seconds) / 3600, abs(seconds) % 3600 / 60)
    }

    static func pastEntry(_ date: String) -> [String: Any] {
        [
            "date": date, "notes": "Quiet evening. Early night.", "updated_at": "2026-12-01T21:02:11.000Z",
            // Finished in the evening, so the past page's marks are stars.
            "renewals": [
                ["id": 141, "name": "Walk outside", "every_n_days": 1, "done": true, "completed_at": "\(date)T21:40:00\(pastOffset)"],
                ["id": 142, "name": "Stretch for ten minutes", "every_n_days": 1, "done": true, "completed_at": "\(date)T22:05:00\(pastOffset)"],
                ["id": 143, "name": "Read before bed", "every_n_days": 1, "done": false, "completed_at": NSNull()],
            ],
            "prompts": [
                ["id": 101, "kind": "fixed", "status": "ready", "source": "template", "body": "What am I feeling today? How does it present in my body?",
                 "response": excerpts[0], "position": 0, "done": true, "completed_at": "\(date)T21:10:00\(pastOffset)"],
                ["id": 102, "kind": "fixed", "status": "ready", "source": "template", "body": "What am I avoiding today?",
                 "response": "The email to my landlord.", "position": 1, "done": true, "completed_at": "\(date)T21:20:00\(pastOffset)"],
                ["id": 103, "kind": "random", "status": "ready", "source": "openai", "body": "What would rest look like if you didn't have to earn it?",
                 "response": "", "position": 2, "done": false, "completed_at": NSNull()],
            ],
        ]
    }
}
