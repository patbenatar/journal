import { useCallback, useEffect, useRef, useState } from "react"
import { api, ApiError, type Entry, type EntryPrompt } from "../lib/api"
import { addDays, monthDay, relativeLabel, todayIso, weekday } from "../lib/dates"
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
  const hasPending = state.kind === "ready" && state.entry.prompts.some((p) => p.status === "pending")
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
    }, POLL_MS)
    return () => window.clearInterval(t)
  }, [hasPending, date])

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
    updatePrompts((ps) => ps.map((p) => (p.id === prompt.id ? { ...p, status: "pending", body: "" } : p)))
    try {
      await api.post(`/api/entry_prompts/${prompt.id}/regenerate`)
    } catch {
      updatePrompts((ps) => ps.map((p) => (p.id === prompt.id ? prompt : p)))
    }
  }

  const prev = addDays(date, -1)
  const next = addDays(date, 1)
  const goTo = (d: string) => navigate(d === today ? "/" : dayPath(d))

  return (
    <div className="app-shell app-gutter pb-32">
      <ScreenHeader
        eyebrow={<span>{relativeLabel(date) ? `${relativeLabel(date)} · ${weekday(date)}` : weekday(date)}</span>}
        title={<span data-testid="day-title">{monthDay(date)}</span>}
        right={
          <>
            <button type="button" aria-label="Previous day" onClick={() => goTo(prev)} className="rounded-full p-2 text-muted active:bg-line/60">
              <ChevronLeft />
            </button>
            <button
              type="button"
              aria-label="Next day"
              onClick={() => goTo(next)}
              disabled={next > today}
              className="rounded-full p-2 text-muted active:bg-line/60 disabled:opacity-30"
            >
              <ChevronRight />
            </button>
          </>
        }
      />

      {date !== today && !isFuture && (
        <button type="button" onClick={() => navigate("/")} className="btn-quiet -ml-3 mb-2 text-accent">
          Back to today
        </button>
      )}

      {isFuture ? (
        <Empty title="This day hasn't happened yet." action={{ label: "Go to today", onClick: () => navigate("/") }} />
      ) : state.kind === "loading" ? (
        <PageSkeleton />
      ) : state.kind === "error" ? (
        <Empty title="Couldn't load this page." action={{ label: "Try again", onClick: load }} />
      ) : state.kind === "missing" ? (
        <Empty title="No page for this day." body="Start one to write about it now." action={{ label: "Start a page", onClick: startPage }} />
      ) : (
        <div className="mt-2 space-y-3" data-testid="day-page">
          {state.entry.prompts.map((p) => (
            <PromptCard
              key={p.id}
              prompt={p}
              autoFocus={focusId === p.id}
              onRemove={() => removePrompt(p)}
              onRegenerate={() => regenerate(p)}
            />
          ))}

          <button
            type="button"
            onClick={addPrompt}
            data-testid="add-prompt"
            className="flex w-full items-center justify-center gap-2 rounded-2xl border border-dashed border-line py-3.5 text-[15px] font-medium text-muted active:bg-line/40"
          >
            <Plus /> Add a prompt
          </button>

          <NotesCard date={date} initial={state.entry.notes} />
        </div>
      )}
    </div>
  )
}

function PromptCard({ prompt, autoFocus, onRemove, onRegenerate }: {
  prompt: EntryPrompt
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
  const actions: SheetAction[] = []
  if (prompt.kind === "random" && prompt.status !== "pending") {
    actions.push({ label: "Give me a different prompt", onSelect: onRegenerate, testId: "regenerate-prompt" })
  }
  actions.push({
    label: "Remove from this page",
    destructive: true,
    testId: "remove-prompt",
    onSelect: confirmIfAnswered("Remove this prompt and what you wrote?", onRemove),
  })

  const label = prompt.kind === "random" ? (
    <span className="inline-flex items-center gap-1 text-ai"><Sparkle /> Fresh today</span>
  ) : prompt.kind === "custom" ? (
    <span className="text-muted">Added</span>
  ) : null

  return (
    <article className="card px-4 pt-3.5 pb-3" data-testid="prompt-card" data-kind={prompt.kind}>
      <div className="flex items-start gap-2">
        <div className="min-w-0 flex-1">
          {label && <p className="mb-1 text-[11px] font-semibold tracking-wider uppercase">{label}</p>}
          {prompt.status === "pending" ? (
            <div aria-busy="true" data-testid="prompt-pending">
              <div className="shimmer mt-1 h-4 w-11/12 rounded" />
              <div className="shimmer mt-2 h-4 w-2/3 rounded" />
              <p className="mt-2 text-[13px] text-muted">Writing a prompt for you…</p>
            </div>
          ) : prompt.status === "failed" ? (
            <div data-testid="prompt-failed">
              <p className="text-[15px] text-muted">Couldn't come up with a prompt this time.</p>
              <button type="button" onClick={onRegenerate} className="btn-quiet -ml-3 mt-1 text-accent">
                <Refresh /> Try again
              </button>
            </div>
          ) : prompt.kind === "custom" ? (
            <AutoTextarea
              ref={bodyRef}
              value={body}
              onChange={setBody}
              minRows={1}
              placeholder="What do you want to write about?"
              aria-label="Prompt"
              className="writing text-[19px] leading-snug font-semibold"
            />
          ) : (
            <h2 className="font-serif text-[19px] leading-snug font-semibold text-ink" data-testid="prompt-body">{prompt.body}</h2>
          )}
        </div>
        <button type="button" aria-label="Prompt options" onClick={() => setMenuOpen(true)} className="-mt-1 -mr-2 rounded-full p-2 text-faint active:bg-line/60">
          <Dots />
        </button>
      </div>

      {prompt.status === "ready" && (
        <div className="mt-2.5 border-t border-line/70 pt-2.5">
          <AutoTextarea
            value={response}
            onChange={setResponse}
            placeholder="Write here…"
            aria-label={`Response to: ${prompt.body || "your prompt"}`}
            data-testid="prompt-response"
          />
        </div>
      )}

      <ActionSheet open={menuOpen} onClose={() => setMenuOpen(false)} actions={actions} />
    </article>
  )
}

function NotesCard({ date, initial }: { date: string; initial: string }) {
  const [notes, setNotes] = useState(initial)
  useAutosave(`notes-${date}`, notes, (v, { keepalive }) => api.patch(`/api/entries/${date}`, { entry: { notes: v } }, { keepalive }))

  return (
    <section className="card px-4 pt-3.5 pb-4" data-testid="notes-card">
      <h2 className="mb-2 text-[11px] font-semibold tracking-wider text-muted uppercase">General thoughts</h2>
      <AutoTextarea
        value={notes}
        onChange={setNotes}
        minRows={5}
        placeholder="Anything else on your mind today…"
        aria-label="General thoughts"
        data-testid="notes"
      />
    </section>
  )
}

function Empty({ title, body, action }: { title: string; body?: string; action?: { label: string; onClick: () => void } }) {
  return (
    <div className="mt-16 text-center">
      <p className="font-serif text-xl text-ink">{title}</p>
      {body && <p className="mt-1 text-[15px] text-muted">{body}</p>}
      {action && (
        <button type="button" onClick={action.onClick} className="btn-primary mt-6 w-auto px-6">
          {action.label}
        </button>
      )}
    </div>
  )
}

function PageSkeleton() {
  return (
    <div className="mt-2 space-y-3" aria-busy="true">
      {[0, 1, 2].map((i) => (
        <div key={i} className="card px-4 py-4">
          <div className="shimmer h-4 w-3/4 rounded" />
          <div className="shimmer mt-4 h-12 w-full rounded" />
        </div>
      ))}
    </div>
  )
}
