import { useEffect, useRef, useState } from "react"
import { api, type EntryRenewal } from "../lib/api"
import { Markdown } from "../lib/markdown"
import { BOX, Mark, useHorizon, type Period } from "./Horizon"
import { Close } from "./Icons"

// Daily renewals on a day's page: the ones still to do, and the finished ones
// too while the line is open. Ticking one sends its mark up to the horizon
// line (components/Horizon.tsx) and folds the row away.
//
// A renewal with a message (words to read, from Settings) opens it in a
// sheet when its row is tapped anywhere but its circle. The sheet's title
// carries the same circle: ticking it there sends the mark up to the line
// from the sheet as the sheet folds away.

export const renewalKey = (r: EntryRenewal) => `renewal-${r.id}`

export function Renewals({ renewals, onChange }: { renewals: EntryRenewal[]; onChange: (fn: (rs: EntryRenewal[]) => EntryRenewal[]) => void }) {
  const horizon = useHorizon()
  const { period, flying, expanded } = horizon
  // Rows folding away (the list shows only what's left).
  const [leaving, setLeaving] = useState<ReadonlySet<number>>(new Set())

  const setDone = (id: number, done: boolean, completed_at: string | null = null) =>
    onChange((rs) => rs.map((r) => (r.id === id ? { ...r, done, completed_at: done ? (completed_at ?? r.completed_at ?? new Date().toISOString()) : null } : r)))

  const save = async (r: EntryRenewal, done: boolean) => {
    try {
      const saved = await api.patch<EntryRenewal>(`/api/entry_renewals/${r.id}`, { entry_renewal: { done } })
      setDone(r.id, saved.done, saved.completed_at)
    } catch {
      setDone(r.id, !done)
      setLeaving((s) => without(s, r.id))
    }
  }

  // The renewal whose message is open, and whether its sheet is folding away.
  const [reading, setReading] = useState<number | null>(null)
  const [closing, setClosing] = useState(false)
  const opener = useRef<HTMLElement | null>(null)

  const openSheet = (r: EntryRenewal, from: HTMLElement) => {
    opener.current = from
    setClosing(false)
    setReading(r.id)
  }

  const closeSheet = () => {
    if (closing) return
    setClosing(true)
    window.setTimeout(() => {
      setReading(null)
      setClosing(false)
      opener.current?.focus({ preventScroll: true })
    }, 260)
  }

  const complete = async (r: EntryRenewal, box: HTMLElement | null, fromSheet = false) => {
    if (r.done || flying.has(renewalKey(r))) return
    save(r, true)
    const lift = () => {
      if (fromSheet) closeSheet()
      if (!expanded) setLeaving((s) => new Set(s).add(r.id))
    }
    const landed = box
      ? horizon.send(renewalKey(r), box, { hideSource: fromSheet || !expanded, onLift: fromSheet || !expanded ? lift : undefined })
      : Promise.resolve()
    setDone(r.id, true)
    await landed
    // With reduced motion nothing flies, so the sheet goes now.
    if (fromSheet) closeSheet()
    setLeaving((s) => without(s, r.id))
  }

  const undo = (r: EntryRenewal) => {
    if (flying.size) return
    setDone(r.id, false)
    horizon.undone()
    save(r, false)
  }

  const toggle = (r: EntryRenewal, box: HTMLElement | null, fromSheet = false) => {
    if (flying.has(renewalKey(r))) return
    if (r.done) undo(r)
    else complete(r, box, fromSheet)
  }

  const open = reading === null ? null : renewals.find((r) => r.id === reading) ?? null

  if (renewals.length === 0) return null

  const rows = renewals.filter((r) => expanded || !r.done || flying.has(renewalKey(r)) || leaving.has(r.id) || r.id === reading)
  if (rows.length === 0 && !open) return null

  return (
    <div className="rn-list" data-testid="renewals">
      {rows.map((r) => {
        const inFlight = flying.has(renewalKey(r))
        const box = <RenewalBox done={r.done} inFlight={inFlight} period={period} />
        const text = (
          <span className="rn-text">
            <span className="rn-name">
              {r.name}
              {r.every_n_days > 1 && <Occasional />}
              {r.message && <PageMark />}
            </span>
            {r.inspiration && <span className="rn-idea" data-testid="renewal-idea">{r.inspiration}</span>}
          </span>
        )
        const className = `rn-row ${r.inspiration ? "rn-has-idea" : ""} ${leaving.has(r.id) ? "rn-leaving" : ""}`
        const doneLabel = r.done ? `${r.name}, done. Undo` : `Mark done: ${r.name}`
        if (r.message) {
          // Anywhere but the circle opens the message.
          return (
            <div
              key={r.id}
              className={`${className} rn-has-message`}
              data-testid="renewal"
              data-done={r.done || undefined}
              onClick={(e) => openSheet(r, e.currentTarget.querySelector<HTMLElement>("[data-open]") ?? e.currentTarget)}
            >
              <span className="rn-clip">
                <span className="rn-in">
                  <button
                    type="button"
                    className="rn-box rn-box-btn"
                    data-box
                    aria-label={doneLabel}
                    data-testid="renewal-done"
                    onClick={(e) => {
                      e.stopPropagation()
                      toggle(r, e.currentTarget)
                    }}
                  >
                    {box}
                  </button>
                  <button
                    type="button"
                    className="rn-open"
                    data-open
                    aria-haspopup="dialog"
                    aria-label={`Read: ${r.name}${r.inspiration ? `. ${r.inspiration}` : ""}`}
                    data-testid="renewal-open"
                  >
                    {text}
                  </button>
                </span>
              </span>
            </div>
          )
        }
        return (
          <button
            key={r.id}
            type="button"
            className={className}
            data-testid="renewal"
            data-done={r.done || undefined}
            aria-label={`${doneLabel}${r.inspiration ? `. ${r.inspiration}` : ""}`}
            onClick={(e) => !inFlight && toggle(r, e.currentTarget.querySelector<HTMLElement>("[data-box]"))}
          >
            <span className="rn-clip">
              <span className="rn-in">
                <span className="rn-box" data-box>{box}</span>
                {text}
              </span>
            </span>
          </button>
        )
      })}
      {open && open.message && (
        <MessageSheet
          renewal={open}
          period={period}
          inFlight={flying.has(renewalKey(open))}
          closing={closing}
          onToggle={(box) => toggle(open, box, true)}
          onClose={closeSheet}
        />
      )}
    </div>
  )
}

function RenewalBox({ done, inFlight, period }: { done: boolean; inFlight: boolean; period: Period }) {
  return done ? (
    <span className={inFlight ? "rn-tok rn-pop" : "rn-tok"}>
      <Mark period={period} size={BOX} />
    </span>
  ) : (
    <span className="rn-ring" />
  )
}

// The renewal's message over the page: a sheet rising from the bottom on a
// phone, a card in the middle on a wide screen. Its title has the row's own
// circle, so it's finished the same way.
function MessageSheet({ renewal: r, period, inFlight, closing, onToggle, onClose }: {
  renewal: EntryRenewal
  period: Period
  inFlight: boolean
  closing: boolean
  onToggle: (box: HTMLElement) => void
  onClose: () => void
}) {
  const box = useRef<HTMLButtonElement>(null)
  useEffect(() => {
    box.current?.focus({ preventScroll: true })
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && onClose()
    window.addEventListener("keydown", onKey)
    const html = document.documentElement
    const overflow = html.style.overflow
    html.style.overflow = "hidden"
    return () => {
      window.removeEventListener("keydown", onKey)
      html.style.overflow = overflow
    }
  }, [])

  return (
    <div className="rn-sheet-layer" data-closing={closing || undefined} onClick={(e) => e.stopPropagation()}>
      <button type="button" className="rn-scrim" aria-label="Close" tabIndex={-1} onClick={onClose} />
      <div className="rn-sheet" role="dialog" aria-modal="true" aria-labelledby={`rn-sheet-${r.id}`} data-testid="renewal-sheet">
        <div className="rn-sheet-head">
          <button
            ref={box}
            type="button"
            className="rn-box rn-box-btn"
            data-box
            aria-label={r.done ? `${r.name}, done. Undo` : `Mark done: ${r.name}`}
            data-testid="renewal-sheet-done"
            onClick={(e) => onToggle(e.currentTarget)}
          >
            <RenewalBox done={r.done} inFlight={inFlight} period={period} />
          </button>
          <div className="rn-sheet-title">
            <h2 id={`rn-sheet-${r.id}`}>{r.name}</h2>
            {r.inspiration && <p>{r.inspiration}</p>}
          </div>
          <button type="button" className="rn-sheet-close" aria-label="Close" data-testid="renewal-sheet-close" onClick={onClose}>
            <Close className="size-4" />
          </button>
        </div>
        <div className="rn-message" data-testid="renewal-message">
          <Markdown text={r.message ?? ""} />
        </div>
      </div>
    </div>
  )
}

function without<T>(s: ReadonlySet<T>, v: T): ReadonlySet<T> {
  const next = new Set(s)
  next.delete(v)
  return next
}

// A small page after the name: this renewal has words to read.
function PageMark() {
  return (
    <svg className="rn-page" viewBox="0 0 14 16" aria-hidden="true" data-testid="renewal-has-message">
      <path d="M2.5 1.5h6l3 3v10h-9z" fill="none" stroke="currentColor" strokeWidth="1.2" strokeLinejoin="round" />
      <path d="M5 8h4.5M5 10.8h4.5" stroke="currentColor" strokeWidth="1.2" strokeLinecap="round" />
    </svg>
  )
}

function Occasional() {
  return (
    <svg className="rn-occ" viewBox="0 0 10 10" role="img" aria-label="now and then">
      <path d="M5 0 C5.6 3.4 6.6 4.4 10 5 C6.6 5.6 5.6 6.6 5 10 C4.4 6.6 3.4 5.6 0 5 C3.4 4.4 4.4 3.4 5 0Z" fill="currentColor" />
    </svg>
  )
}
