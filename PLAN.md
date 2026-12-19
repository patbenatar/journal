# Journal — plan

A personal journaling app: every day you get a fresh page of prompts, some fixed
(the same every day) and some freshly written by AI from your own instructions.
You answer throughout the day, add your own prompts, and jot general thoughts.
Everything autosaves; any page, past or present, stays editable.

The web app (Rails API + React, installable to the iOS home screen) is how we
iterate on the UI cheaply. A native iOS app comes later against the same API.

## Data model

| Table | What |
| --- | --- |
| `users` | Devise account + `time_zone` (decides "today"; synced from the device), `personal_context` (private notes that personalize AI prompts), `use_recent_entries_for_prompts` |
| `prompt_templates` | The user's daily-page setup. `kind: fixed` → `body` is the prompt. `kind: random` → `body` is the *instruction* for generating a new prompt each day. Ordered by `position`; `active` flag |
| `entries` | One page per user per date (`unique [user_id, date]`), with free-form `notes` ("General thoughts") |
| `entry_prompts` | A prompt on a page + the `response`. `kind: fixed/random/custom`, `status: ready/pending/failed`, `source: template/openai/fallback/user/chatgpt`. **Snapshotted** from templates when the page is created, so editing templates never rewrites past pages |

## How a day's page comes to be

1. `PrepareDailyEntriesJob` runs hourly; once a user's local day has started (3am),
   it calls `Entries::Open` for their today. Opening the app does the same, lazily.
2. `Entries::Open` copies active fixed templates verbatim and adds one **pending**
   prompt per active random template, then enqueues `GenerateEntryPromptsJob`.
3. `Prompts::Generate` fills every pending slot with **one** OpenAI Responses API
   call (Structured Outputs), passing each slot's instruction, the user's personal
   context, optionally their last 14 days of writing, and recent prompts to avoid
   repeats. No API key → built-in fallback prompts. API error → `failed`; the UI
   offers "Try again". The same path serves "Give me a different prompt".
4. Past days with no page show "Start a page", which runs the same flow.

## Personalizing with ChatGPT's memory: research (Dec 2026)

The goal is to have the prompts benefit from what ChatGPT already knows about
the user (therapy themes, recent life context) the way the user's current
ChatGPT scheduled task does.

**The API cannot read ChatGPT memory.** Neither the Responses API, the Apps SDK,
nor "Sign in with ChatGPT" (partner-only, launched ~Oct 2026) exposes a consumer
account's memory or chat history; the help center says sign-in shares only
name/email/picture, not conversations or memory.
([sign in with ChatGPT](https://help.openai.com/en/articles/20001410-sign-in-with-chatgpt))

**Inverting control (ChatGPT → our MCP server) is possible, with caveats:**

- ChatGPT can connect to a remote MCP server ("apps" / developer mode) over
  streamable HTTP. Auth is OAuth 2.1 with PKCE (S256): we'd serve
  `/.well-known/oauth-protected-resource` and `/.well-known/oauth-authorization-server`,
  accept ChatGPT's Client ID Metadata Document client
  (`https://chatgpt.com/oauth/client.json`) or offer dynamic client registration,
  allow redirect `https://chatgpt.com/connector_platform_oauth_redirect`, and bind
  tokens to our resource (`aud`). Static bearer tokens aren't a documented option.
  ([auth guide](https://developers.openai.com/apps-sdk/build/auth),
  [developer mode](https://developers.openai.com/api/docs/guides/developer-mode))
- **Plan gating is unclear.** The help center limits full MCP (write tools) to
  Business/Enterprise/Edu and gives Pro read/fetch only; the developer docs list
  Plus and Pro as eligible.
  ([full MCP connectors](https://help.openai.com/en/articles/12584461-developer-mode-and-full-mcp-connectors-in-chatgpt))
- **Write tools need user approval by default** (any tool without
  `readOnlyHint: true`), and an unattended scheduled task can't approve, so the
  run would stall. Official docs say tasks can use "supported apps"; whether a
  task can call a *custom* MCP app is unverified (third-party reports say yes).
  ([scheduled tasks](https://help.openai.com/en/articles/10291617-scheduled-tasks-in-chatgpt))

**Decision:** ship the approach that works on any plan now, and treat the MCP
bridge as phase 2 behind a quick feasibility test.

- **Now:** Settings → *About you*. The user asks ChatGPT a provided question
  ("summarize what you know about what I've been dealing with lately…") and pastes
  the answer; it's sent with every generation request, alongside (opt-in) their
  own recent journal writing. That journal writing is arguably the best signal of
  all, and the app owns it.
- **Phase 2: MCP bridge — built (Dec 2026).** The feasibility test passed:
  ChatGPT's custom connector works on the user's account, write tools ran
  without a confirmation prompt, and scheduled tasks called both tools unattended
  with memory-personalized questions. What shipped:
  - `/mcp` (streamable HTTP, JSON responses; `McpController` → `Mcp::Server`),
    guarded by an OAuth 2.1 authorization server in the app
    (`app/controllers/oauth`): RFC 9728/8414 discovery, consent screen, PKCE
    (S256 only), Client ID Metadata Documents (ChatGPT's client_id is
    `https://chatgpt.com/oauth/client.json`; fetched SSRF-safely by
    `Oauth::ClientLookup`), dynamic registration as a fallback, rotating
    refresh tokens, revocation. Tokens are stored as SHA-256 digests.
  - Tools: `get_todays_questions` (read-only: today's open fresh slots with their
    instructions, the everyday questions, recent fresh questions; never the
    user's writing) and `submit_todays_questions` (fills open slots in order via
    `Prompts::Submit`, `source: "chatgpt"`; answered slots are never touched, so
    re-runs replace rather than pile up).
  - Carrying questions forward (Dec 19): `get_journal_questions` (≤31 days)
    lists every question assigned each day, answered or not, with its full
    message, a stable `question_id` and `slot_id` (the template it came from),
    but never the answers; days with no page say so. `submit_todays_questions`
    items can name a `slot_id` and `carried_from` (an earlier question's id: it
    keeps `first_assigned_on` and, unless given, its message).
    `update_question_message` changes only one question's message
    (`Prompts::UpdateMessage`), any day, answered or not; retries are no-ops.
  - Reading (Dec 7): `list_journal_pages`, `read_journal_pages` (≤31 days) and
    `search_journal` let ChatGPT read and search what the user wrote.
  - Per-user setting `fresh_question_source` (`app` | `chatgpt`). In ChatGPT
    mode today's fresh slots wait (`pending`, `source: "chatgpt"`) until
    `User::CHATGPT_DEADLINE_HOUR` (10am local); then `Prompts::Fallback` (hourly
    job, page loads, switching back) has the app write whatever's missing.
  - Settings → *Who writes fresh questions* shows setup steps, the connector
    address, the scheduled-task message, and connected apps with Disconnect.

## Later

- Native iOS app (SwiftUI, `ios/`): built 2026-12-06 against the same JSON
  API with per-device bearer tokens (`ApiToken`); ships via TestFlight. It
  brings back the time-of-day horizon (dropped from the web app in bcbab6f
  because a gradient clashes with the status-bar blur of a home-screen web app).
- Search across past pages; streaks/calendar view; export.
- Offline drafts (persist unsaved edits locally until the next successful save).
