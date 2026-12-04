import { useCallback, useEffect, useRef, useState } from "react"
import { api, ApiError, type Entry, type EntryPrompt } from "../lib/api"
import { addDays, monthDay, relativeLabel, todayIso, weekday } from "../lib/dates"
import { greeting } from "../lib/timeOfDay"
import { dayPath, navigate } from "../lib/router"
import { useAutosave } from "../lib/useAutosave"
import { AutoTextarea } from "../components/AutoTextarea"
import { ChevronLeft, ChevronRight, Dots, Plus, Refresh, Sparkle } from "../components/Icons"
import { ScreenHeader } from "../components/ScreenHeader"
import { ActionSheet, type SheetAction } from "../components/Sheet"

type State =
  | { kind: "loading" }
  | { kind: "missing" }
  | { kind: "error" }
  | { kind: "ready"; entry: Entry }

const POLL_MS = 2500
// Questions waiting on the user's ChatGPT scheduled task can take hours.
const SLOW_POLL_MS = 30_000

export function DayScreen({ date }: { date: string }) {
  const [state, setState] = useState<State>({ kind: "loading" })
  const [focusId, setFocusId] = useState<number | null>(null)
  const today = todayIso()
  const isFuture = date > today

  const load = useCallback(async () => {
    try {
      const entry = await api.get<Entry>(`/api/entries/${date}`)
      setState({ kind: "ready", entry })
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

  const startPage = async () => {
    setState({ kind: "loading" })
    try {
      setState({ kind: "ready", entry: await api.post<Entry>(`/api/entries/${date}`) })
    } catch {
      setState({ kind: "error" })
    }
  }

  const addPrompt = async () => {
    const created = await api.post<EntryPrompt>(`/api/entries/${date}/prompts`, { entry_prompt: { body: "" } })
    updatePrompts((ps) => [...ps, created])
    setFocusId(created.id)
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

  const prev = addDays(date, -1)
  const next = addDays(date, 1)
  const goTo = (d: string) => navigate(d === today ? "/" : dayPath(d))
  const kicker = date === today ? greeting() : relativeLabel(date) ?? "Looking back"

  return (
    <div className="relative">
      <div className="horizon" aria-hidden />
      <div className="app-shell app-gutter relative pb-40">
        <ScreenHeader
          kicker={kicker}
          title={<span data-testid="day-title">{weekday(date)}, {monthDay(date)}</span>}
          right={
            <>
              <button type="button" aria-label="Previous day" onClick={() => goTo(prev)} className="rounded-full p-2.5 text-soft active:bg-sage-wash">
                <ChevronLeft />
              </button>
              <button
                type="button"
                aria-label="Next day"
                onClick={() => goTo(next)}
                disabled={next > today}
                className="rounded-full p-2.5 text-soft active:bg-sage-wash disabled:opacity-25"
              >
                <ChevronRight />
              </button>
            </>
          }
        />

        {date !== today && !isFuture && (
          <button type="button" onClick={() => navigate("/")} className="btn-quiet -mt-5 mb-6 -ml-3">
            Return to today
          </button>
        )}

        {isFuture ? (
          <Empty title="This day hasn't arrived yet." action={{ label: "Return to today", onClick: () => navigate("/") }} />
        ) : state.kind === "loading" ? (
          <PageSkeleton />
        ) : state.kind === "error" ? (
          <Empty title="This page didn't load." body="Check your connection, then try again." action={{ label: "Try again", onClick: load }} />
        ) : state.kind === "missing" ? (
          <Empty title="You didn't write on this day." body="You can still start a page for it now." action={{ label: "Start a page", onClick: startPage }} />
        ) : (
          <div className="space-y-14 animate-[settle_500ms_ease-out]" data-testid="day-page">
            {state.entry.prompts.map((p) => (
              <PromptCard
                key={p.id}
                prompt={p}
                isToday={date === today}
                autoFocus={focusId === p.id}
                onRemove={() => removePrompt(p)}
                onRegenerate={() => regenerate(p)}
              />
            ))}

            <button type="button" onClick={addPrompt} data-testid="add-prompt" className="btn-quiet -mt-6 -ml-3">
              <Plus className="size-4" /> Add your own question
            </button>

            <NotesCard date={date} initial={state.entry.notes} />
          </div>
        )}
      </div>
    </div>
  )
}

function PromptCard({ prompt, isToday, autoFocus, onRemove, onRegenerate }: {
  prompt: EntryPrompt
  isToday: boolean
  autoFocus: boolean
  onRemove: () => void
  onRegenerate: () => void
}) {
  const [response, setResponse] = useState(prompt.response)
  const [body, setBody] = useState(prompt.body)
  const [menuOpen, setMenuOpen] = useState(false)
  const bodyRef = useRef<HTMLTextAreaElement>(null)

  useAutosave(`prompt-${prompt.id}-response`, response, (v, { keepalive }) =>
    api.patch(`/api/entry_prompts/${prompt.id}`, { entry_prompt: { response: v } }, { keepalive }),
  )
  useAutosave(`prompt-${prompt.id}-body`, body, (v, { keepalive }) =>
    prompt.kind === "custom"
      ? api.patch(`/api/entry_prompts/${prompt.id}`, { entry_prompt: { body: v } }, { keepalive })
      : Promise.resolve(),
  )

  useEffect(() => {
    if (autoFocus) bodyRef.current?.focus()
  }, [autoFocus])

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
  actions.push({
    label: isToday ? "Remove from today's page" : "Remove from this page",
    destructive: true,
    testId: "remove-prompt",
    onSelect: confirmIfAnswered("Remove this question and what you wrote?", onRemove),
  })

  const note = prompt.kind === "random" ? (
    <span className="inline-flex items-center gap-2 text-dusk">
      <Sparkle className="size-3" /> {prompt.source === "chatgpt" ? "Written for you by ChatGPT" : "Written for you today"}
    </span>
  ) : prompt.kind === "custom" ? (
    <span className="text-soft">Your question</span>
  ) : null

  return (
    <section data-testid="prompt-card" data-kind={prompt.kind}>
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
          ) : prompt.kind === "custom" ? (
            <AutoTextarea
              ref={bodyRef}
              value={body}
              onChange={setBody}
              minRows={1}
              placeholder="What would you like to reflect on?"
              aria-label="Prompt"
              className="writing text-[21px] leading-snug text-soft"
            />
          ) : (
            <h2 className="font-serif text-[21px] leading-snug font-normal text-soft" data-testid="prompt-body">{prompt.body}</h2>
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
          placeholder="Write whatever comes…"
          aria-label={`Response to: ${prompt.body || "your prompt"}`}
          data-testid="prompt-response"
          className="writing mt-4"
        />
      )}

      <ActionSheet open={menuOpen} onClose={() => setMenuOpen(false)} actions={actions} />
    </section>
  )
}

function NotesCard({ date, initial }: { date: string; initial: string }) {
  const [notes, setNotes] = useState(initial)
  useAutosave(`notes-${date}`, notes, (v, { keepalive }) => api.patch(`/api/entries/${date}`, { entry: { notes: v } }, { keepalive }))

  return (
    <section data-testid="notes-card">
      <h2 className="font-serif text-[21px] leading-snug font-normal text-soft">Anything else on your mind?</h2>
      <AutoTextarea
        value={notes}
        onChange={setNotes}
        minRows={4}
        className="writing mt-4"
        placeholder="Write freely…"
        aria-label="General thoughts"
        data-testid="notes"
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
