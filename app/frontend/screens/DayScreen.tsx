import { useCallback, useEffect, useRef, useState, type ReactNode } from "react"
import { flushSync } from "react-dom"
import { api, ApiError, type Entry, type EntryPrompt, type EntryRenewal } from "../lib/api"
import { addDays, monthDay, todayIso, weekday } from "../lib/dates"
import { navigate } from "../lib/router"
import { useAutosave } from "../lib/useAutosave"
import { AutoTextarea } from "../components/AutoTextarea"
import { CollapseAll, Dots, ExpandAll, Plus, Refresh, Sparkle } from "../components/Icons"
import { ScreenHeader } from "../components/ScreenHeader"
import { ActionSheet, type SheetAction } from "../components/Sheet"
import { Renewals, renewalKey } from "../components/Renewals"
import { PageMark, ReadingSheet, useReadingSheet } from "../components/ReadingSheet"
import { DayHorizon, Mark, useHorizon, type HorizonItem } from "../components/Horizon"

type State =
  | { kind: "loading" }
  | { kind: "missing" }
  | { kind: "error" }
  | { kind: "ready"; entry: Entry }

// The day shows one question open at a time ("focus"), the rest stacked
// beneath it, or every card open ("all"). The choice is remembered per device.
type View = "focus" | "all"
const VIEW_KEY = "journal.dayView"
const NOTES_KEY = "notes"
const promptKey = (p: EntryPrompt) => `prompt-${p.id}`

// Everything the horizon line counts: each renewal, then each question (the
// notes card is optional, so it doesn't).
function horizonItems(entry: Entry): HorizonItem[] {
  return [
    ...entry.renewals.map((r) => ({ key: renewalKey(r), done: r.done, completed_at: r.completed_at })),
    ...entry.prompts.map((p) => ({ key: promptKey(p), done: p.done, completed_at: p.completed_at })),
  ]
}

// A question counts as answered once it has a few words and then the writer
// pauses, folds it, opens another or leaves the page.
const ANSWER_WORDS = 3
const PAUSE_MS = 30_000
const wordCount = (s: string) => s.trim().split(/\s+/).filter(Boolean).length

function useDayView(): [View, (v: View) => void] {
  const [view, setView] = useState<View>(() => {
    try {
      return localStorage.getItem(VIEW_KEY) === "all" ? "all" : "focus"
    } catch {
      return "focus"
    }
  })
  const update = (v: View) => {
    setView(v)
    try {
      localStorage.setItem(VIEW_KEY, v)
    } catch {
      /* private mode */
    }
  }
  return [view, update]
}

// Open on the first question that hasn't been answered yet.
function firstOpenKey(entry: Entry) {
  const p = entry.prompts.find((x) => !x.response.trim())
  return p ? promptKey(p) : NOTES_KEY
}

const POLL_MS = 2500
// Questions waiting on the user's ChatGPT scheduled task can take hours.
const SLOW_POLL_MS = 30_000

export function DayScreen({ date }: { date: string }) {
  const [state, setState] = useState<State>({ kind: "loading" })
  const [activeKey, setActiveKey] = useState<string | null>(null)
  const [view, setStoredView] = useDayView()
  // One at a time with every card folded back into the pile (its open card's
  // question was tapped), or every card open except the folded ones.
  const [noneOpen, setNoneOpen] = useState(false)
  const [folded, setFolded] = useState<ReadonlySet<string>>(new Set())
  // Leaving "every card open" folds them all back into the pile, the first
  // one too, seen from the top.
  const setView = (v: View) => {
    setStoredView(v)
    setNoneOpen(v === "focus")
    setFolded(new Set())
    if (v === "focus") {
      const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches
      window.scrollTo({ top: 0, behavior: reduce ? "auto" : "smooth" })
    }
  }
  const today = todayIso()
  const isFuture = date > today

  const load = useCallback(async () => {
    try {
      const entry = await api.get<Entry>(`/api/entries/${date}`)
      setState({ kind: "ready", entry })
      setActiveKey((k) => k ?? firstOpenKey(entry))
    } catch (e) {
      setState(e instanceof ApiError && e.status === 404 ? { kind: "missing" } : { kind: "error" })
    }
  }, [date])

  useEffect(() => {
    if (!isFuture) load()
  }, [load, isFuture])

  // While AI prompts are being written, poll for them. Only prompt text/status
  // is merged in — never anything the user is typing.
  const pending = state.kind === "ready" ? state.entry.prompts.filter((p) => p.status === "pending") : []
  const hasPending = pending.length > 0
  const onlyWaitingForChatgpt = hasPending && pending.every((p) => p.source === "chatgpt")
  useEffect(() => {
    if (!hasPending) return
    const t = window.setInterval(async () => {
      try {
        const fresh = await api.get<Entry>(`/api/entries/${date}`)
        setState((s) => {
          if (s.kind !== "ready") return s
          const byId = new Map(fresh.prompts.map((p) => [p.id, p]))
          const prompts = s.entry.prompts.map((p) => {
            const f = byId.get(p.id)
            return p.status === "pending" && f ? { ...p, status: f.status, body: f.body, source: f.source } : p
          })
          return { kind: "ready", entry: { ...s.entry, prompts } }
        })
      } catch {
        /* next tick */
      }
    }, onlyWaitingForChatgpt ? SLOW_POLL_MS : POLL_MS)
    return () => window.clearInterval(t)
  }, [hasPending, onlyWaitingForChatgpt, date])

  const updatePrompts = (fn: (prompts: EntryPrompt[]) => EntryPrompt[]) =>
    setState((s) => (s.kind === "ready" ? { kind: "ready", entry: { ...s.entry, prompts: fn(s.entry.prompts) } } : s))
  const updateRenewals = (fn: (renewals: EntryRenewal[]) => EntryRenewal[]) =>
    setState((s) => (s.kind === "ready" ? { kind: "ready", entry: { ...s.entry, renewals: fn(s.entry.renewals) } } : s))
  const setPromptDone = (id: number, done: boolean, completedAt?: string | null) =>
    updatePrompts((ps) =>
      ps.map((p) => (p.id === id ? { ...p, done, completed_at: done ? (completedAt ?? p.completed_at ?? new Date().toISOString()) : null } : p)),
    )

  const startPage = async () => {
    setState({ kind: "loading" })
    try {
      const entry = await api.post<Entry>(`/api/entries/${date}`)
      setState({ kind: "ready", entry })
      setActiveKey(firstOpenKey(entry))
    } catch {
      setState({ kind: "error" })
    }
  }

  // A new question of your own opens with the cursor in it. The keyboard has
  // to be raised during the tap, before the request returns, so a stand-in
  // field holds it until the card exists.
  const addPrompt = async () => {
    const holder = holdKeyboard()
    try {
      const created = await api.post<EntryPrompt>(`/api/entries/${date}/prompts`, { entry_prompt: { body: "" } })
      flushSync(() => {
        updatePrompts((ps) => [...ps, created])
        setActiveKey(promptKey(created))
      })
      focusCard(promptKey(created))
    } finally {
      holder.remove()
    }
  }

  const removePrompt = async (prompt: EntryPrompt) => {
    updatePrompts((ps) => ps.filter((p) => p.id !== prompt.id))
    try {
      await api.del(`/api/entry_prompts/${prompt.id}`)
    } catch {
      updatePrompts((ps) => [...ps, prompt].sort((a, b) => a.position - b.position))
    }
  }

  const regenerate = async (prompt: EntryPrompt) => {
    updatePrompts((ps) => ps.map((p) => (p.id === prompt.id ? { ...p, status: "pending", body: "", source: "openai" } : p)))
    try {
      await api.post(`/api/entry_prompts/${prompt.id}/regenerate`)
    } catch {
      updatePrompts((ps) => ps.map((p) => (p.id === prompt.id ? prompt : p)))
    }
  }

  // Pauses the question's everyday question (Settings) from its card. It
  // leaves today's page unless it's answered; ChatGPT still sees it.
  const pausePrompt = async (prompt: EntryPrompt, days: number, answered: boolean) => {
    if (!prompt.template_id) return
    if (!answered) updatePrompts((ps) => ps.filter((p) => p.id !== prompt.id))
    try {
      await api.patch(`/api/prompt_templates/${prompt.template_id}`, { prompt_template: { paused_until: addDays(today, days) } })
    } catch {
      if (!answered) updatePrompts((ps) => [...ps, prompt].sort((a, b) => a.position - b.position))
    }
  }

  // Open a stacked card in place, put the cursor in it and bring its top into
  // view. iOS only raises the keyboard for a focus() made during the tap
  // itself, so the card is rendered synchronously (flushSync) and focused
  // right here rather than in an effect.
  const open = (key: string) => {
    flushSync(() => {
      if (view === "all") {
        setFolded((f) => new Set([...f].filter((k) => k !== key)))
      } else {
        setActiveKey(key)
        setNoneOpen(false)
      }
    })
    focusCard(key)
  }

  // Tapping an open card's question folds it back to its one line. One at a
  // time, the whole page becomes a single pile, seen from the top.
  const close = (key: string) => {
    ;(document.activeElement as HTMLElement | null)?.blur()
    if (view === "all") {
      setFolded((f) => new Set(f).add(key))
    } else {
      setNoneOpen(true)
      const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches
      window.scrollTo({ top: 0, behavior: reduce ? "auto" : "smooth" })
    }
  }

  const focusCard = (key: string) => {
    const card = document.querySelector<HTMLElement>(`[data-card-key="${key}"]`)
    if (!card) return
    const field = card.querySelector<HTMLTextAreaElement>("[data-focus-target]")
    if (field) {
      field.focus({ preventScroll: true })
      const end = field.value.length
      field.setSelectionRange(end, end)
    }
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    window.scrollTo({ top: Math.max(0, card.getBoundingClientRect().top + window.scrollY - 16), behavior: reduce ? "auto" : "smooth" })
  }


  return (
    <div className="relative">
      <div className="app-shell app-gutter relative pb-40">
        <ScreenHeader
          title={<span data-testid="day-title">{weekday(date)}, {monthDay(date)}</span>}
          right={
            state.kind === "ready" && (
              <>
                <button type="button" aria-label="Add your own question" data-testid="add-prompt" onClick={addPrompt} className="rounded-full p-2.5 text-sage active:bg-sage-wash">
                  <Plus />
                </button>
                <button
                  type="button"
                  aria-label={view === "all" ? "Fold every question" : "Show all questions"}
                  aria-pressed={view === "all"}
                  data-testid="toggle-view"
                  onClick={() => setView(view === "all" ? "focus" : "all")}
                  className={`rounded-full p-2.5 text-sage active:bg-sage-wash ${view === "all" ? "bg-sage-wash" : ""}`}
                >
                  {view === "all" ? <CollapseAll /> : <ExpandAll />}
                </button>
              </>
            )
          }
        />

        {isFuture ? (
          <Empty title="This day hasn't arrived yet." action={{ label: "Return to today", onClick: () => navigate("/") }} />
        ) : state.kind === "loading" ? (
          <PageSkeleton />
        ) : state.kind === "error" ? (
          <Empty title="This page didn't load." body="Check your connection, then try again." action={{ label: "Try again", onClick: load }} />
        ) : state.kind === "missing" ? (
          <Empty title="You didn't write on this day." body="You can still start a page for it now." action={{ label: "Start a page", onClick: startPage }} />
        ) : (
          <DayHorizon key={date} items={horizonItems(state.entry)} isToday={date === today} hasRenewals={state.entry.renewals.length > 0}>
          <Renewals renewals={state.entry.renewals} onChange={updateRenewals} />
          <DayCards
            entry={state.entry}
            date={date}
            isToday={date === today}
            view={view}
            activeKey={noneOpen ? null : activeKey}
            noneOpen={noneOpen}
            folded={folded}
            onOpen={open}
            onClose={close}
            onActivate={setActiveKey}
            onRemove={removePrompt}
            onRegenerate={regenerate}
            onPause={pausePrompt}
            onDone={setPromptDone}
          />
          </DayHorizon>
        )}
      </div>
    </div>
  )
}

type CardMode = "open" | "stacked" | "all"

// Every card stays mounted under one parent (keyed), so moving between open
// and stacked never drops what's being typed or its pending autosave.
function DayCards({ entry, date, isToday, view, activeKey, noneOpen, folded, onOpen, onClose, onActivate, onRemove, onRegenerate, onPause, onDone }: {
  entry: Entry
  date: string
  isToday: boolean
  view: View
  activeKey: string | null
  noneOpen: boolean
  folded: ReadonlySet<string>
  onOpen: (key: string) => void
  onClose: (key: string) => void
  onActivate: (key: string) => void
  onRemove: (p: EntryPrompt) => void
  onRegenerate: (p: EntryPrompt) => void
  onPause: (p: EntryPrompt, days: number, answered: boolean) => void
  onDone: (id: number, done: boolean, completedAt?: string | null) => void
}) {
  const keys = [...entry.prompts.map(promptKey), NOTES_KEY]
  const active = activeKey && keys.includes(activeKey) ? activeKey : keys[0]
  const modeFor = (key: string): CardMode =>
    view === "all" ? (folded.has(key) ? "stacked" : "all") : !noneOpen && key === active ? "open" : "stacked"
  // The stacked card just above the open one ends its pile in full, leaving
  // the same gap as below, so the open card floats between the two stacks.
  const aboveOpen = view === "all" || noneOpen ? null : keys[keys.indexOf(active) - 1]
  // With every card open, a folded one stands on its own.
  const alone = view === "all"
  const byKey = new Map(entry.prompts.map((p) => [promptKey(p), p]))

  return (
    <div data-testid="day-page" data-view={view}>
      {/* Cards reach halfway into the page gutter: they carry their own padding. */}
      <div className={`-mx-3 md:-mx-4 ${view === "all" ? "space-y-4" : "flex flex-col"}`}>
        {keys.map((key) => {
          const p = byKey.get(key)
          return p ? (
            <PromptCard
              key={key}
              prompt={p}
              mode={modeFor(key)}
              endsPile={key === aboveOpen}
              alone={alone}
              isToday={isToday}
              onOpen={() => onOpen(key)}
              onClose={() => onClose(key)}
              onActivate={() => onActivate(key)}
              onRemove={() => onRemove(p)}
              onRegenerate={() => onRegenerate(p)}
              onPause={(days, answered) => onPause(p, days, answered)}
              onDone={(done, at) => onDone(p.id, done, at)}
            />
          ) : (
            <NotesCard
              key={key}
              date={date}
              initial={entry.notes}
              mode={modeFor(key)}
              endsPile={key === aboveOpen}
              alone={alone}
              onOpen={() => onOpen(key)}
              onClose={() => onClose(key)}
              onActivate={() => onActivate(key)}
            />
          )
        })}
      </div>
    </div>
  )
}

// Cards keep their order. The open card stays in its place, floating between
// two piles: the stacked cards above it (each overlapped by the next) and the
// ones below it. The last card of each pile is only as tall as its one line.
function openCardClass(mode: CardMode) {
  return mode === "open"
    ? "day-card relative mb-5 px-[22px] pt-6 pb-6 motion-safe:animate-[rise_380ms_ease-out]"
    : "day-card px-[22px] pt-[22px] pb-5 motion-safe:animate-[settle_400ms_ease-out]"
}

function StackedCard({ cardKey, label, lead, status, endsPile, alone, onOpen, testId, kind, done }: {
  cardKey: string
  endsPile?: boolean
  alone?: boolean
  label: string
  // The small circle before the first line.
  lead?: ReactNode
  status?: string
  onOpen: () => void
  testId: string
  kind?: string
  done?: boolean
}) {
  return (
    <button type="button" onClick={onOpen} className={`day-card-stacked ${alone ? "mb-0! h-auto pb-[18px]" : endsPile ? "mb-5 h-auto pb-[18px]" : ""}`} data-card-key={cardKey} data-testid={testId} data-kind={kind} data-state="stacked" data-done={done || undefined}>
      {lead && <span className="mt-[7px] shrink-0">{lead}</span>}
      <span className="min-w-0 flex-1 truncate font-serif text-[17px] text-soft">{label}</span>
      {status && <span className="sr-only">{status}</span>}
    </button>
  )
}

// A folded question's small circle: empty, written in (a few words, not
// counted yet), or that hour's mark once it counts. Open cards have none, so
// the question and the answer share one edge.
function AnswerCircle({ done, written, popping }: { done: boolean; written: boolean; popping: boolean }) {
  const { period } = useHorizon()
  return (
    <span className="rn-box rn-box-sm" data-box aria-hidden>
      {done ? (
        <span className={popping ? "rn-tok rn-pop" : "rn-tok"}>
          <Mark period={period} size={SMALL_MARK} />
        </span>
      ) : (
        <span className={`rn-ring ${written ? "rn-ring-written" : ""}`} />
      )}
    </span>
  )
}

const SMALL_MARK = 15

// Decides when a question counts as answered, and sends its mark up to the
// line when it does (see the rules above ANSWER_WORDS).
function useAnswerDone({ prompt, response, mode, onDone }: { prompt: EntryPrompt; response: string; mode: CardMode; onDone: (done: boolean, at?: string | null) => void }) {
  const horizon = useHorizon()
  const key = promptKey(prompt)
  const enough = wordCount(response) >= ANSWER_WORDS
  const live = useRef({ done: prompt.done, response, horizon, onDone })
  live.current = { done: prompt.done, response, horizon, onDone }

  const finish = useRef((animate: boolean) => {
    const { done, response, horizon, onDone } = live.current
    if (done || wordCount(response) < ANSWER_WORDS) return
    live.current.done = true
    // From its folded circle; a question that counts while open (no circle)
    // just lands on the line.
    const box = document.querySelector<HTMLElement>(`[data-card-key="${key}"] [data-box]`)
    if (animate) horizon.send(key, box)
    onDone(true)
    api
      .patch<{ done: boolean; completed_at: string | null }>(`/api/entry_prompts/${prompt.id}`, { entry_prompt: { response, done: true } }, { keepalive: true })
      .then((saved) => live.current.onDone(saved.done, saved.completed_at))
      .catch(() => live.current.onDone(false))
  }).current

  // A pause in the writing.
  useEffect(() => {
    if (prompt.done || !enough || mode === "stacked") return
    const t = window.setTimeout(() => finish(true), PAUSE_MS)
    return () => window.clearTimeout(t)
  }, [response, prompt.done, enough, mode, finish])

  // Folding it, or opening another question.
  const lastMode = useRef(mode)
  useEffect(() => {
    if (lastMode.current !== "stacked" && mode === "stacked") finish(true)
    lastMode.current = mode
  }, [mode, finish])

  // Leaving the app, or this page.
  useEffect(() => {
    const away = () => document.visibilityState === "hidden" && finish(false)
    const hide = () => finish(false)
    document.addEventListener("visibilitychange", away)
    window.addEventListener("pagehide", hide)
    return () => {
      document.removeEventListener("visibilitychange", away)
      window.removeEventListener("pagehide", hide)
      finish(false)
    }
  }, [finish])

  // Erasing the answer takes its mark back off the line.
  useEffect(() => {
    if (prompt.done && !response.trim()) {
      live.current.done = false
      onDone(false)
      horizon.undone()
    }
  }, [prompt.done, response, onDone, horizon])

  return { done: prompt.done, written: enough, popping: horizon.flying.has(key) }
}

/** A question the user added to the page with +, whose words they can edit. */
function isOwnQuestion(prompt: EntryPrompt) {
  return prompt.kind === "custom" && prompt.source !== "chatgpt"
}

function PromptCard({ prompt, mode, endsPile, alone, isToday, onOpen, onClose, onActivate, onRemove, onRegenerate, onPause, onDone }: {
  prompt: EntryPrompt
  mode: CardMode
  endsPile: boolean
  alone: boolean
  isToday: boolean
  onOpen: () => void
  onClose: () => void
  onActivate: () => void
  onRemove: () => void
  onRegenerate: () => void
  onPause: (days: number, answered: boolean) => void
  onDone: (done: boolean, at?: string | null) => void
}) {
  const [response, setResponse] = useState(prompt.response)
  const [body, setBody] = useState(prompt.body)
  const [menuOpen, setMenuOpen] = useState(false)
  const [pausing, setPausing] = useState(false)
  // The question's message, read in a sheet.
  const sheet = useReadingSheet<true>()
  const bodyRef = useRef<HTMLTextAreaElement>(null)
  // A question the user added with + has editable words; one ChatGPT added
  // (add_todays_questions) reads like any other question.
  const ownQuestion = isOwnQuestion(prompt)

  const answer = useAnswerDone({ prompt, response, mode, onDone })
  const circle = <AnswerCircle {...answer} />

  useAutosave(`prompt-${prompt.id}-response`, response, (v, { keepalive }) =>
    api.patch(`/api/entry_prompts/${prompt.id}`, { entry_prompt: { response: v } }, { keepalive }),
  )
  useAutosave(`prompt-${prompt.id}-body`, body, (v, { keepalive }) =>
    ownQuestion
      ? api.patch(`/api/entry_prompts/${prompt.id}`, { entry_prompt: { body: v } }, { keepalive })
      : Promise.resolve(),
  )


  const confirmIfAnswered = (message: string, then: () => void) => () => {
    if (!response.trim() || window.confirm(message)) then()
  }
  const waitingForChatgpt = prompt.status === "pending" && prompt.source === "chatgpt"
  const actions: SheetAction[] = []
  if (waitingForChatgpt) {
    actions.push({ label: "Don't wait, write one now", onSelect: onRegenerate, testId: "write-now" })
  } else if (prompt.kind === "random" && prompt.status !== "pending") {
    actions.push({ label: "Ask for a different question", onSelect: onRegenerate, testId: "regenerate-prompt" })
  }
  // A question from Settings can be paused from today's page.
  if (isToday && prompt.template_id) {
    actions.push({ label: "Pause for a few days", onSelect: () => setPausing(true), testId: "pause-prompt" })
  }
  actions.push({
    label: isToday ? "Remove from today's page" : "Remove from this page",
    destructive: true,
    testId: "remove-prompt",
    onSelect: confirmIfAnswered("Remove this question and what you wrote?", onRemove),
  })

  const note = prompt.kind === "random" || (prompt.kind === "custom" && !ownQuestion) ? (
    <span className="inline-flex items-center gap-2 text-dusk">
      <Sparkle className="size-3" /> {prompt.source === "chatgpt" ? "Written for you by ChatGPT" : "Written for you today"}
    </span>
  ) : ownQuestion ? (
    <span className="text-soft">Your question</span>
  ) : null

  if (mode === "stacked") {
    const label = waitingForChatgpt
      ? "ChatGPT hasn't written this one yet."
      : prompt.status === "pending"
        ? "Finding a question for you…"
        : prompt.status === "failed"
          ? "No question came through this time."
          : (ownQuestion ? body : prompt.body) || "Your own question"
    return (
      <StackedCard
        cardKey={promptKey(prompt)}
        endsPile={endsPile}
        alone={alone}
        label={label}
        lead={circle}
        done={answer.done}
        status={answer.done ? "Answered" : "Not answered yet"}
        onOpen={onOpen}
        testId="prompt-card"
        kind={prompt.kind}
      />
    )
  }

  const questionSize = "text-[23px]"

  return (
    <section className={openCardClass(mode)} data-card-key={promptKey(prompt)} data-testid="prompt-card" data-kind={prompt.kind} data-state={mode} data-done={answer.done || undefined} onFocusCapture={onActivate}>
      {note && <p className="mb-2 text-[13px]">{note}</p>}
      <div className="flex items-start gap-2">
        <div className="min-w-0 flex-1">
          {waitingForChatgpt ? (
            <div data-testid="prompt-waiting">
              <p className="font-serif text-[18px] leading-snug text-soft">ChatGPT hasn't written this one yet.</p>
              <p className="mt-2 text-[14px] text-soft">It will appear here when it does.</p>
            </div>
          ) : prompt.status === "pending" ? (
            <div aria-busy="true" data-testid="prompt-pending">
              <div className="shimmer mt-1.5 h-4 w-11/12 rounded-full" />
              <div className="shimmer mt-3 h-4 w-2/3 rounded-full" />
              <p className="mt-3 text-[14px] text-soft">Finding a question for you…</p>
            </div>
          ) : prompt.status === "failed" ? (
            <div data-testid="prompt-failed">
              <p className="font-serif text-[18px] text-soft">No question came through this time.</p>
              <button type="button" onClick={onRegenerate} className="btn-quiet mt-1 -ml-3">
                <Refresh /> Try again
              </button>
            </div>
          ) : ownQuestion ? (
            <AutoTextarea
              ref={bodyRef}
              value={body}
              onChange={setBody}
              minRows={1}
              placeholder="What would you like to reflect on?"
              aria-label="Prompt"
              data-focus-target={body.trim() ? undefined : ""}
              className={`writing ${questionSize} leading-snug text-soft`}
            />
          ) : (
            <h2 className={`font-serif ${questionSize} leading-snug font-normal text-soft`} data-testid="prompt-body">
              <QuestionButton onClose={onClose}>{prompt.body}</QuestionButton>
            </h2>
          )}
          {prompt.status === "ready" && prompt.message && (
            <button
              type="button"
              onClick={(e) => sheet.open(true, e.currentTarget)}
              data-testid="prompt-read"
              className="-ml-2.5 mt-1.5 inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-[14px] text-sage active:bg-sage-wash"
            >
              <PageMark className="h-[15px] w-[13px] opacity-80" /> Read more
            </button>
          )}
        </div>
        <button type="button" aria-label="Prompt options" onClick={() => setMenuOpen(true)} className="-mt-1 -mr-2.5 rounded-full p-2.5 text-soft/70 active:bg-sage-wash">
          <Dots />
        </button>
      </div>

      {prompt.status === "ready" && (
        <AutoTextarea
          value={response}
          onChange={setResponse}
          minRows={mode === "open" ? 7 : 2}
          placeholder="Write whatever comes…"
          aria-label={`Response to: ${prompt.body || "your prompt"}`}
          data-testid="prompt-response"
          data-focus-target={ownQuestion && !body.trim() ? undefined : ""}
          className="writing mt-4"
        />
      )}

      <ActionSheet open={menuOpen} onClose={() => setMenuOpen(false)} actions={actions} />
      <ActionSheet
        open={pausing}
        onClose={() => setPausing(false)}
        title={
          <span data-testid="pause-prompt-title">
            Leave this question off your pages for a while.{" "}
            {response.trim() ? "What you wrote today stays." : "You can resume it any time in Settings."}
          </span>
        }
        actions={PAUSE_CHOICES.map(([label, days]) => ({
          label,
          testId: `pause-prompt-${days}`,
          onSelect: () => onPause(days, !!response.trim()),
        }))}
      />
      {sheet.reading && prompt.message && (
        <ReadingSheet
          id={`prompt-sheet-${prompt.id}`}
          title={prompt.body}
          titleClassName="font-serif"
          text={prompt.message}
          closing={sheet.closing}
          onClose={sheet.close}
          testId="prompt"
        />
      )}
    </section>
  )
}

// How long a question can be paused for from its card (Settings can set any
// number of days).
const PAUSE_CHOICES: [string, number][] = [
  ["For 1 day", 1],
  ["For 3 days", 3],
  ["For a week", 7],
  ["For two weeks", 14],
  ["For a month", 30],
]

const NOTES_QUESTION = "Anything else on your mind?"

function NotesCard({ date, initial, mode, endsPile, alone, onOpen, onClose, onActivate }: {
  date: string
  initial: string
  mode: CardMode
  endsPile: boolean
  alone: boolean
  onOpen: () => void
  onClose: () => void
  onActivate: () => void
}) {
  const [notes, setNotes] = useState(initial)
  useAutosave(`notes-${date}`, notes, (v, { keepalive }) => api.patch(`/api/entries/${date}`, { entry: { notes: v } }, { keepalive }))

  if (mode === "stacked") {
    // It doesn't count on the line; its circle just fills once there's something written.
    const written = !!notes.trim()
    return (
      <StackedCard
        cardKey={NOTES_KEY}
        endsPile={endsPile}
        alone={alone}
        label={NOTES_QUESTION}
        lead={<span className={`block size-[9px] rounded-full ${written ? "bg-sage" : "border-[1.5px] border-faint"}`} aria-hidden />}
        status={written ? "Written in" : undefined}
        onOpen={onOpen}
        testId="notes-card"
      />
    )
  }

  return (
    <section className={openCardClass(mode)} data-card-key={NOTES_KEY} data-testid="notes-card" data-state={mode} onFocusCapture={onActivate}>
      <h2 className="font-serif text-[23px] leading-snug font-normal text-soft">
        <QuestionButton onClose={onClose}>{NOTES_QUESTION}</QuestionButton>
      </h2>
      <AutoTextarea
        value={notes}
        onChange={setNotes}
        minRows={mode === "open" ? 7 : 2}
        className="writing mt-4"
        placeholder="Write freely…"
        aria-label="General thoughts"
        data-testid="notes"
        data-focus-target=""
      />
    </section>
  )
}

function Empty({ title, body, action }: { title: string; body?: string; action?: { label: string; onClick: () => void } }) {
  return (
    <div className="mt-10">
      <p className="font-serif text-[22px] font-light text-ink">{title}</p>
      {body && <p className="mt-2 text-[15px] text-soft">{body}</p>}
      {action && (
        <button type="button" onClick={action.onClick} className="btn-primary mt-8 w-auto px-7">
          {action.label}
        </button>
      )}
    </div>
  )
}

function PageSkeleton() {
  return (
    <div className="space-y-14" aria-busy="true">
      {[0, 1, 2].map((i) => (
        <div key={i}>
          <div className="shimmer h-4 w-3/4 rounded-full" />
          <div className="shimmer mt-5 h-3 w-full rounded-full opacity-60" />
          <div className="shimmer mt-3 h-3 w-5/6 rounded-full opacity-60" />
        </div>
      ))}
    </div>
  )
}

// Focuses an invisible field during a tap so iOS raises the keyboard; the
// caller moves focus to the real field once it exists, then removes this.
function holdKeyboard() {
  const el = document.createElement("textarea")
  el.setAttribute("aria-hidden", "true")
  el.tabIndex = -1
  Object.assign(el.style, { position: "fixed", top: "0", left: "0", width: "1px", height: "1px", opacity: "0", fontSize: "16px", border: "0", padding: "0" })
  document.body.appendChild(el)
  el.focus({ preventScroll: true })
  return el
}

// An open card's question: tapping it folds the card back to its one line.
function QuestionButton({ onClose, children }: { onClose: () => void; children: ReactNode }) {
  return (
    <button type="button" onClick={onClose} aria-expanded="true" data-testid="question" className="w-full cursor-pointer text-left">
      {children}
    </button>
  )
}
