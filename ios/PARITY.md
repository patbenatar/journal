# Native app ↔ web parity checklist

The iOS app must do everything the web app does, adapted to iOS conventions.
Every new web feature needs its native counterpart: add it here.

Legend: `[API][App]` (`x` done, `-` not needed).

## Account
- [x][x] Sign in (email + password → device token)
- [-][x] Create an account, reset a password (hand off to the web pages)
- [-][x] Change email or password (hands off to the web page)
- [x][x] Sign out (revokes this device's token)

## Today / a day's page
- [x][x] Today laid out on first open; the date as the title
- [x][x] One question open at a time, stacked cards above and below, order kept
- [x][x] Opening a card focuses its writing and scrolls to it
  - iOS: the cursor goes in by itself only on an empty card, once it has landed. On a card with writing you tap where you want to carry on, so the keyboard never scrolls the page to the end of an answer.
- [x][x] Tapping an open card's question folds it back
- [x][x] Show all questions (remembered per device)
- [x][x] Autosave every field (debounce, one in flight, retry, flush on background)
  - iOS: no "Saved" indicator; "Not saved yet" shows only after the server refuses three times in a row. The web still shows "Saved".
- [x][x] Works offline (iOS): pages, Settings and Past days are kept on the device; every change waits in an outbox kept there and is sent when the server can be reached, across launches; things made offline get local ids; a new day is laid out from the Settings kept on the device and matched to the server's page later without losing writing. "Offline" shows in the corner.
  - API: `Idempotency-Key` on POSTs (a retried create isn't repeated); pages carry `template_id` / `renewal_id`.
  - Web: not offline (it needs the server).
- [x][x] A question added in Settings joins today's page at once (server-side, `Prompts::JoinToday`; the page reloads once Settings has synced)
- [x][x] Pause a Settings question or renewal for 1–60 days: today's page leaves it out unless it's answered or done; change the days or resume from Settings (resuming brings it back to today's page at once). ChatGPT still sees and fills it.
  - iOS: a page laid out offline leaves paused ones out too.
- [x][x] Pause a question from its card's menu on today's page (1 day to a month, one tap); the same pause as in Settings. An answered one stays on today's page.
  - iOS: works offline; a pause still on its way keeps the question off the server's page.
- [x][x] Add your own question; edit its text
- [x][x] Remove a question (confirm when answered)
- [x][x] Ask for a different fresh question; try again after a failure
- [x][x] Fresh question being written (shimmer, polling)
- [x][x] Waiting for ChatGPT, and "Don't wait, write one now"
- [x][x] A question ChatGPT added to today (MCP add_todays_questions, like your own +): reads like its others ("Written for you by ChatGPT", words not editable), with "Read more" when it has a message
- [x][x] Notes ("Anything else on your mind?")
- [x][x] A future day; a past day with no page ("Start a page")

## The day's line and renewals
- [x][x] One horizon line under the date, no header: a place for every renewal and every question on the page (not the notes); marks fill it in the order things are finished; "N of M done"
- [x][x] Today's renewals between the line and the cards, only when there are any
- [x][x] Tick one off: the circle becomes the mark for that part of the day (dawn sun, day flower, dusk aura, night star) and glides to the line; the row folds away
  - iOS: a light haptic on each, a success haptic on the finale.
- [x][x] Questions: a small 9pt circle before each tucked card's line, tinted once there are words, a small copy of the hour's mark once the answer counts; open cards have no circle, so the question and answer share one edge. Folding a card that counts sends a copy of its mark up to the line; one that counts while open just lands there
- [x][x] An answer counts with 3+ words and then: 30 s without typing, folding the card or opening another, or leaving the page/app (no animation); erasing it takes it off the line
- [x][x] Tap anywhere on the line to show finished renewals too (tap one to undo); stays open until tapped again, remembered per device
- [x][x] All done: light runs along the line, then that part of the day's finale
- [x][x] A past page keeps its line; its marks follow when the last thing was done
- [x][x] Reduce Motion: no flight, instant states, the finale already there
- [x][x] Settings: add, rename (autosaved), remove, reorder; every day, or now and then (once every 2–30 days) with when it's next due
- [x][x] Ideas for a renewal: one per field (autosaved as a list), Return starts the next, pasting several lines splits them into one idea each (list markers dropped); each time the renewal comes up, one idea is picked at random (none repeats until all have come up) and shown under its name
  - Web: the ideas open under the renewal in Settings; Backspace in an empty idea removes it. iOS: they open on their own screen; swipe one to remove it.
- [x][x] A renewal's message: Markdown words to read, written in Settings ("Message", autosaved); on the day page a small page after the name, the circle finishes it and the rest of the row opens the message in a sheet whose title carries the same circle (finishing there sends the mark up from the sheet as it goes); past pages keep the message they had
- [x][x] A question's message: Markdown to read, written for an everyday question in Settings ("Message", autosaved; today's page gets it too) or sent by ChatGPT with a fresh question; an open card with one shows "Read more", opening the same reading sheet (no circle); past pages keep theirs
  - Web: under the renewal in Settings; a bottom sheet on a phone, a centred card on wide screens. iOS: its own screen in Settings; a system sheet.

## Past days
- [x][x] Pages by month, newest first, with excerpt and counts; load more
- [x][x] Open a past day; go to any date

## Settings
- [x][ ] A quiet list: each question or renewal is a row of its words and at most one line of state ("With a message", "Every 3 days, next on Thursday", "Paused until Monday, January 4"; a paused one's words step down to soft), opening its own page with every control in order: words, Pause, How often, Ideas, Message, Delete. Each section has a Reorder mode (remove, move up/down). Adding one opens its page.
  - Web: `/settings/questions/:id`, `/settings/renewals/:id`. iOS: a NavigationLink to a Form; a swipe on a row pauses or resumes it; EditButton for reordering.
- [x][x] Questions for every day: add, edit, remove, reorder
- [x][x] Fresh questions: add, edit, remove, reorder
- [x][x] Who writes fresh questions (this app / your ChatGPT)
- [x][x] ChatGPT setup steps with copy buttons; connections; disconnect
- [x][x] About you (autosaved); "Use my recent pages too"
