# Journal for iOS ("Still Water" on the home screen)

Native SwiftUI app (iOS 26+), backed by the same JSON API as the web app
(`/api`, `app/controllers/api`), signed in with a per-device bearer token
(`POST /api/session` → `ApiToken`).

- The Xcode project is **generated** by [XcodeGen](https://github.com/yonaskolb/XcodeGen)
  from `project.yml`: run `xcodegen generate` in `ios/`; never hand-edit or
  commit `Journal.xcodeproj`.
- Built and tested on GitHub Actions macOS runners (`.github/workflows/ios.yml`),
  so no Mac is required. The tests are dealt over five machines
  (`scripts/test_shard.py`, balanced by each test's measured time), one
  simulator each; each machine builds the app while its simulator boots. Each run
  uploads a **screenshot of every screen** (`ios-screenshots-0…4`: UI tests run against fixtures, `-ui-testing`, so they
  need no server), including the horizon at six times of day, light and dark,
  and frames of the motion tests (`ios-motion`). UI tests hold the sky still
  (`-ui-still-sky`; MotionTests let it drift): while it moves, XCUITest waits
  up to a minute for the app to settle whenever a menu or sheet opens.
- Every push to `main` that touches `ios/` is signed and uploaded to
  **TestFlight** (`.github/workflows/testflight.yml`) once the App Store Connect
  secrets exist (below). The build number is the workflow run number.
- The API host comes from `JOURNAL_API_BASE_URL` (build setting / Info.plist,
  overridable by env var at launch).
- Parity with the web app: `ios/PARITY.md`.

## Design

The web app's "still water" design, made native:

- Same palette (light mist / dark "night lake"), as dynamic colors in
  `Design/Theme.swift`. Questions and writing are set in New York (Apple's
  serif, in place of the web's Literata); everything else is SF.
- The day page works the same way: one question open, floating between a pile
  of stacked cards above and below, cards never change order, writing grows
  with no inner scrollbar, "show all" remembered per device.
- Past days and Settings sit behind one "…" menu in the toolbar's glass
  bubble, beside + and show-all (Past days pushes; Settings is a sheet).
  The date stays on the page, never in the bar. Where the system keeps the
  status bar and toolbar in a column at the side (the unfolded iPhone Duo),
  the day page has no bar across the top at all: no strip, no blur.
- **It works offline** (`Journal/Sync`). `LocalStore` keeps the last copy
  of each page, Settings and Past days on the device (Application Support,
  out of backups). Every change goes into `SaveCenter`, an outbox kept there
  too: typing replaces its field's pending change and is sent after a pause,
  one request at a time, in order, retried with backoff and the moment the
  network returns (`NWPathMonitor`), across launches. Things made offline get
  negative local ids that are swapped for the server's once their create
  lands (creates carry an `Idempotency-Key`). A new day opened offline is laid
  out from the kept Settings and matched to the server's page by
  `template_id` / `renewal_id`; where the server's page already has writing,
  both are kept. Screens ask `hasPending` so a refresh never overwrites a
  change on its way, and reload on `syncedTick`. Signing out on purpose
  forgets everything kept; a token the server revoked keeps the outbox for
  the same account.
- Saving is silent. Offline, an "Offline. Your changes are kept here." pill
  sits in the bottom right, above the keyboard; only when the server keeps
  refusing (three attempts in a row) does "Not saved yet" appear instead.
  UI tests: `-ui-offline`, `-ui-keep-store`, `-ui-forget-today` (see
  `UITestLaunch`).
- **The horizon** (`Design/Horizon.swift`) follows the real time of day: a sky
  over still water whose colours drift slowly, a sun (or moon) on its arc
  laying a broken path of light on the water, and stars at night. It holds
  still with Reduce Motion. `Sky` is the pure, unit-tested model; tests pin the
  hour with `-ui-hour`.
- **The day page's colours follow the sky** (`Design/DayPalette.swift`): the
  page takes a wash of the horizon's lowest colour (so the sky has no edge),
  cards a lighter one, and the action colour drifts through the day (rose at
  dawn, sage mid-morning, sea-teal at noon, amber late, violet at dusk,
  moon-blue at night). Dark mode runs the same day on the night-lake set.
  Day-page views read it from `@Environment(\.dayPalette)`; everything else
  keeps the fixed palette. Tests check WCAG AA at every hour, both modes.

## Screen sizes

One layout for every iPhone, the iPhone Duo and iPad, portrait and landscape:

- Every screen is one centred column, 620pt at most (`Column` and
  `readableColumn` in `Design/Theme.swift`). The sky runs edge to edge,
  under the side safe areas and the Duo's toolbar column.
- Lists (Past days, Settings) use `readableList`: they run under the side
  safe areas and set their own margins, so rows, dividers and headers keep
  clear of the Duo's toolbar column. Nothing scrolls sideways.
- The day page has room below the last card only while a card is open, so
  that card can glide up to the top. With every card folded, a page that
  fits has nowhere to scroll.
- The `layouts` CI job screenshots the main screens on an iPhone Duo, iPad
  mini, iPad Pro (landscape) and an iPhone on its side, and checks that a
  sideways swipe moves nothing.

## Name

Apple reserves "Journal" (its own app), so the bundle and display name are
**Still Water** (ITMS-90129 otherwise). The App Store Connect record is
"Journal - Still Water"; inside the app it's still your journal.

## TestFlight setup (one time)

Uses the same Apple Developer team as MealMate (`G6E8DB25NV`).

1. Register the bundle ID `com.giantcola.journal` with the **Associated
   Domains** capability.
2. Create the app in App Store Connect with that bundle ID, and an internal
   TestFlight group.
3. Add three repository secrets (Settings → Secrets and variables → Actions):
   `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (the contents of the `.p8`
   file). The key needs the **Admin** role so cloud signing can manage the
   distribution certificate and profile. MealMate's key can be reused.
