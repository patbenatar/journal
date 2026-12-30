# AGENTS.md — Working in this repo

How AI coding agents work on **Journal**. **Read [`PLAN.md`](PLAN.md) first** for
what the app is, the data model, and the ChatGPT/MCP roadmap.

---

## Running it

Everything is dockerized — no host Ruby/Node needed.

```bash
docker compose up -d          # app + postgres + mailpit + css & js watchers
docker compose down
docker compose logs app -f
```

| Service | URL / Port | Purpose |
| --- | --- | --- |
| `app` | http://localhost:**3005** | Rails (container 3000 → host 3005; 3000–3004 are held by other local projects) |
| `postgres` | localhost:**5437** | Postgres 18, same major as the cluster (5432–5436 are taken) |
| `mailpit` | http://localhost:**8028** | Catches dev email (password resets) |
| `css` | — | `tailwindcss:watch` → `app/assets/builds/tailwind.css` |
| `js` | — | Node 26, `npm run watch` (esbuild) → `app/assets/builds/journal.js` |

- Containers run as uid `1000:1000` so bind-mounted files stay yours.
- Gems are baked into the image at `/usr/local/bundle`. **After editing the
  Gemfile:** `docker compose run --rm --no-deps -u 0 --entrypoint bash app -c "bundle lock && chown 1000:1000 Gemfile.lock"`, then
  `docker compose build app css && docker compose up -d`.
- Seeded dev account: **demo@example.com / password123** (with a few past pages).
- `OPENAI_API_KEY` in `.env` turns on real prompt generation; without it, fresh
  prompts come from a built-in list.

---

## Testing — the rules

```bash
docker compose exec app bin/rails test          # models, services, API (fast)
docker compose exec app bin/rails test:system   # headless Chromium, drives the React app
docker run --rm -u 1000:1000 -e HOME=/tmp -v "$PWD":/app -w /app node:26-slim npm run typecheck
```

**Every user-facing feature ships with a Capybara system test** that drives the
real flow in the browser (the React app needs `app/assets/builds/journal.js`, so
keep the `js` service running or `npm run build`).

- New UI feature → system test through the actual flow.
- New API endpoint → integration test in `test/integration/api_test.rb`,
  auth-scoped AND ownership-scoped (another user's record must 404).
- New service logic → test under `test/services/`.
- OpenAI is stubbed at the HTTP hop: `with_openai_key { … }` +
  `stub_openai_prompts` (`test/support/openai_stub.rb`). No test may reach the
  network (`WebMock.disable_net_connect!`).
- System tests run jobs inline. `Capybara.enable_aria_label` is on — icon buttons
  and the borderless writing areas are found by their `aria-label`.
- `assert_saved` waits for the autosave indicator to say "Saved".
- Day cards: `open_card(selector)` brings a stacked card up before you type in
  it; target the open one with `[data-state=open]`. The test browser runs with
  reduced motion (an animating card at opacity 0 counts as invisible).
- Use `data-testid="…"` for anything a test must target unambiguously.

---

## Architecture conventions

- **Rails is a JSON API + one HTML shell.** `AppController#show` serves the React
  app for every client route; the API lives under `/api` (`app/controllers/api`).
  Auth pages are server-rendered Devise views (`app/views/devise`), styled with
  the same tokens. Session cookie lasts a year so the home-screen app stays
  signed in.
- **Everything is scoped to `current_user`.** Reach records through the
  ownership graph (`current_user.entries…`, the `entries.user_id` join for
  prompts), never by bare id.
- **Business logic lives in services** (`app/services/<domain>/<action>.rb`):
  `Entries::Open` (lay out a page), `Prompts::Generate` (AI prompts),
  `OpenaiClient` (Responses API + Structured Outputs). Controllers stay thin;
  the future MCP tools and iOS API must call the same services.
- **Pages are snapshots.** Templates are copied onto a page when it's created;
  never make a template change rewrite existing pages. (Exceptions: an
  everyday question's message also reaches today's page, `Prompts::ShareMessage`;
  and a question added in Settings after today's page was laid out joins it
  at once and follows Settings until answered, `Prompts::JoinToday`.)
- **JSON shapes are defined once** in `app/presenters/entry_presenter.rb`, mirrored
  as TypeScript types in `app/frontend/lib/api.ts`. Change both together.
- **Autosave is the save model.** There are no save buttons. Every editable field
  uses `useAutosave` (`app/frontend/lib/useAutosave.ts`): debounced, one request
  in flight per field, retry with backoff, flush with `keepalive` when the app is
  backgrounded, and reports to the global `<SaveIndicator>`. Server responses
  never overwrite a field the user is typing in (polling only merges pending AI
  prompts' text/status).
- **Mobile first, one column.** Screens render inside `.app-shell` + `.app-gutter`
  (`app/assets/tailwind/application.css`); never add your own `max-w-*` page
  wrapper. Respect safe areas (`.safe-top` / `.safe-bottom`), keep inputs ≥16px
  (iOS zoom), and nothing may overflow horizontally.
- **Calm is the brief ("still water").** It's a mental health app: low arousal,
  welcoming, never noisy. Palette tokens in `app/assets/tailwind/application.css`
  (`--base` mist, `--surface`, `--ink`, `--soft`, `--faint`, `--line`, `--sage` the
  one action color, `--dusk` for AI-written questions, `--rose` for removing),
  exposed as Tailwind colors (`bg-base`, `text-soft`, `text-sage`, …) with a
  dark "night lake" set. Keep text at WCAG AA (check new colors).
  - Type: **Literata** (self-hosted, `public/fonts`) for questions and the user's
    writing; **Lexend** light for UI. Questions sit in `text-soft`, the user's
    words in `text-ink`.
  - The day page shows one question at a time. Cards never change order: the
    open card (`.day-card`) sits in its own place, floating between a pile of
    stacked cards above it and one below it
    (`.day-card-stacked`, each showing its first line). Tapping one opens it in
    place, focuses its writing area inside the tap (`flushSync`, so iOS raises
    the keyboard) and scrolls to its top. Tapping an open card's question folds it back (one at a
    time, the page becomes a single pile; with every card open, just that one). The header is one line: the date, then icons
    to add your own question (+) and to open every card at once (tapped again, it
    folds every card back into the pile, the first one too); the choice is kept per device in localStorage. All cards stay
    mounted under one parent (`DayCards`) so switching never drops typing.
    Cards reach halfway into the page gutter (`-mx-3`), since they carry their
    own padding. Writing areas grow with their content; never an inner scrollbar. Grouped
    settings/history rows use `.group-surface`.
  - Copy is sentence case and gentle: no all-caps labels, no middle-dot meta
    strings, no exclamation marks. Errors say what happened and what to do.
  - The page is one flat color (`--base`, matching `theme-color`), so the app
    meets the iOS status bar seamlessly. No gradients or glows behind the
    header; no ambient motion; respect `prefers-reduced-motion`.
- **Renewals** are small daily self-care to-dos (`Renewal` in Settings,
  `EntryRenewal` on a page). `every_n_days` 1 = every day; N = once in each
  N-day window on a hashed random day (`Renewals::Schedule`). Today's page
  follows Settings (`Renewals::Sync` on every GET of today; finished ones stay);
  past pages are snapshots. A renewal can carry ideas (`renewals.inspirations`);
  each time it lands on a page one is picked (`Renewals::Inspiration`, a
  shuffle bag over earlier pages) and kept on the row (`entry_renewals.inspiration`).
  It can also carry a message (`renewals.message`, Markdown, copied onto the
  row like the name): its row's circle still finishes it, anywhere else opens
  the message in a sheet (`lib/markdown.tsx` renders it as React elements,
  never HTML) whose title has the same circle.
- **Settings is a quiet list.** Each question or renewal is one row: its
  words and at most one line of state as a short sentence
  (`lib/settingsStore.ts` `templateState` / `renewalState`), opening its own
  page (`screens/SettingsDetail.tsx`, `/settings/questions/:id`,
  `/settings/renewals/:id`) that holds every control. Don't add controls to
  the rows; add them to the page. The list and pages share one copy of the
  data (`settingsStore`), so a row's state line is current on the way back.
- **Pausing.** A Settings question or renewal can be paused for 1–60 days
  (`paused_until`, the first day it's back; `Pausable`). It only changes what
  today's page shows (`Entry#shown_prompts` / `#shown_renewals`, used by
  `EntryPresenter.full`): a paused one is left out unless already answered or
  done. It's still laid out on pages and ChatGPT still sees and fills it over
  MCP; resuming brings it back to today's page at once. Past pages show
  everything. One tap pauses (Settings: 3 days, then change the days; a
  question's card menu on today's page: 1 day to a month). Never put a
  separate confirm step between choosing and saving: closing Settings with
  an unconfirmed choice lost it.
- **A question can carry a message** too (`entry_prompts.message`, Markdown):
  everyday ones from Settings (`prompt_templates.message`), fresh ones from
  ChatGPT (`submit_todays_questions` takes `{ question, message }`). An open
  card with one shows "Read more", which opens the same sheet
  (`components/ReadingSheet.tsx`; iOS `ReadingSheet`) without a circle. Asking
  for a different question clears it.
- **The day's horizon** (`components/Horizon.tsx`) is one line under the date
  with a place for every renewal and every question (not the notes card).
  Finishing one turns its circle into the hour's mark (sun at dawn, flower
  by day, aura at dusk, star at night), which glides up to the next place; the
  hour's finale plays when all are done. Renewal rows have 22px circles;
  folded question cards keep a small 9px one, and open cards none, so the
  question and answer share one edge (one that counts while open just lands
  on the line). A question counts (`EntryPrompt#completed_at`,
  sent as `done` with the answer) once it has 3+ words and the writer pauses
  30 s, folds it, opens another or leaves; erasing the answer clears it.
  Tapping anywhere on the line shows finished renewals (kept per device).
- **The ChatGPT connector** is an MCP server at `/mcp` behind the app's own
  OAuth 2.1 server (`app/controllers/oauth`, `app/services/oauth`,
  `app/services/mcp/server.rb`). MCP tools call the same services as the UI
  (`Entries::Open`, `Prompts::Submit`, `Prompts::Add`, `Prompts::History`,
  `Prompts::UpdateMessage`). Only the reading tools
  (`list_journal_pages`, `read_journal_pages`, `search_journal`) return the
  user's writing, and only their own; `get_journal_questions` says whether a
  question was answered, never the answer. Unanswered questions carry forward
  by `carried_from` (keeps `entry_prompts.first_assigned_on`), matched to
  today's slots by `slot_id` (the prompt template's id).
  `update_question_message` changes only the message: never the question, the
  answer or `completed_at`.
  `add_todays_questions` (`Prompts::Add`) adds questions beyond the slots
  to the end of today's page, as the user's + does, each with an optional
  message: kind `custom`, source `chatgpt`. Clients show them like ChatGPT's
  other questions (their words aren't editable, `isOwnQuestion` / iOS
  `isYourOwn`); a question already on the page isn't added twice; at most
  10 a day.
  Every token request and MCP call is recorded as a `ConnectorEvent` (kept 90
  days, outcomes and counts only, never writing, questions, location or
  credentials); `origin` tells a scheduled ChatGPT run ("unattended") from one
  on a device. Tool arguments and `_meta` are filtered out of request logs.
  Tests: `test/integration/oauth_mcp_test.rb`.
- **The native iOS app (`ios/`) uses the same JSON API** with a per-device
  bearer token (`POST /api/session` → `ApiToken`, only a digest stored;
  `Api::BaseController` signs the token's user in for the request, with no
  cookie and no CSRF). See `ios/README.md`.
  - Every new web feature needs its native counterpart: track it in
    `ios/PARITY.md`. A change to a JSON shape changes `EntryPresenter`,
    `app/frontend/lib/api.ts` AND `ios/Journal/Models/Models.swift` (plus the
    iOS fixtures in `ios/Journal/Networking/FixtureTransport.swift`).
  - The iOS app works offline: every change goes through its outbox
    (`ios/Journal/Sync/SaveCenter.swift`), never straight to the API, and
    screens keep a copy on the device (`LocalStore`). An API change must
    still accept a change sent late, in order, and possibly twice: POSTs
    honour `Idempotency-Key` (`IdempotentCreates`), and page rows carry
    `template_id` / `renewal_id` so a page laid out offline can be matched.
  - iOS builds and tests run only on GitHub Actions macOS runners
    (`.github/workflows/ios.yml`); UI tests run against fixtures
    (`-ui-testing`) and upload a screenshot of every screen. Pushes to `main`
    touching `ios/` go to TestFlight (`testflight.yml`); they don't redeploy
    the web app.
- **Solid Queue runs inside Puma** (`SOLID_QUEUE_IN_PUMA`, async mode) with its
  tables in the primary database. Recurring jobs: `config/recurring.yml`.
- **Env vars:** use `ENV["X"].presence || default` — Compose hands containers
  empty strings for unset vars.

---

## Deploying

Pushing to `main` runs `.github/workflows/deploy.yml`: builds
`ghcr.io/patbenatar/journal`, then `kubectl set image deployment/web` in the
`journal` namespace of the personal DOKS cluster. Manifests live in the
`k8s-personal` repo (`apps/journal.yaml`, namespace + deployer in `base/`, DB role
via `postgres/init-apps.sh`). Production env comes from the `journal/app-env`
secret (`SECRET_KEY_BASE`, `OPENAI_API_KEY`, `SMTP_*`, `MAILER_FROM`) and
`journal/database` (`DATABASE_URL`).

---

## Working style

- Commit and push only when asked; one logical change per commit.
- Track each piece of user feedback as an explicit todo the moment it lands.

## Where things live

```
app/
├── controllers/api/     # JSON API (thin)
├── controllers/app_controller.rb  # HTML shell for the React app
├── frontend/            # React + TypeScript (esbuild → app/assets/builds/journal.js)
│   ├── lib/             # api client, router, dates, autosave + save status
│   ├── components/      # NavMenu, ScreenHeader, SaveIndicator, AutoTextarea, ActionSheet, icons
│   └── screens/         # DayScreen, HistoryScreen, SettingsScreen, SettingsDetail
├── jobs/                # GenerateEntryPromptsJob, PrepareDailyEntriesJob
├── models/              # User, PromptTemplate, Entry, EntryPrompt
├── presenters/          # EntryPresenter (JSON shapes)
├── services/            # Entries::Open, Prompts::{Generate,Submit,Fallback}, OpenaiClient, Oauth::ClientLookup, Mcp::Server
└── views/               # layouts (app shell + auth), styled Devise views
ios/                     # the native SwiftUI app (see ios/README.md)
test/
├── integration/api_test.rb
├── services/  models/  system/
└── support/openai_stub.rb
```
