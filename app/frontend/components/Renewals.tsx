import { useState } from "react"
import { api, type EntryRenewal } from "../lib/api"
import { BOX, Mark, useHorizon, type Period } from "./Horizon"
import { PageMark, ReadingSheet, useReadingSheet } from "./ReadingSheet"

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
  const sheet = useReadingSheet<number>()
  const { reading, closing } = sheet
  const openSheet = (r: EntryRenewal, from: HTMLElement) => sheet.open(r.id, from)
  const closeSheet = sheet.close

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
              {r.message && <PageMark testId="renewal-has-message" />}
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

// The renewal's message over the page. Its title has the row's own circle,
// so it's finished the same way.
function MessageSheet({ renewal: r, period, inFlight, closing, onToggle, onClose }: {
  renewal: EntryRenewal
  period: Period
  inFlight: boolean
  closing: boolean
  onToggle: (box: HTMLElement) => void
  onClose: () => void
}) {
  return (
    <ReadingSheet
      id={`rn-sheet-${r.id}`}
      title={r.name}
      subtitle={r.inspiration}
      text={r.message ?? ""}
      closing={closing}
      onClose={onClose}
      testId="renewal"
      period={period}
      lead={
        <button
          type="button"
          className="rn-box rn-box-btn"
          data-box
          aria-label={r.done ? `${r.name}, done. Undo` : `Mark done: ${r.name}`}
          data-testid="renewal-sheet-done"
          onClick={(e) => onToggle(e.currentTarget)}
        >
          <RenewalBox done={r.done} inFlight={inFlight} period={period} />
        </button>
      }
    />
  )
}

function without<T>(s: ReadonlySet<T>, v: T): ReadonlySet<T> {
  const next = new Set(s)
  next.delete(v)
  return next
}

function Occasional() {
  return (
    <svg className="rn-occ" viewBox="0 0 10 10" role="img" aria-label="now and then">
      <path d="M5 0 C5.6 3.4 6.6 4.4 10 5 C6.6 5.6 5.6 6.6 5 10 C4.4 6.6 3.4 5.6 0 5 C3.4 4.4 4.4 3.4 5 0Z" fill="currentColor" />
    </svg>
  )
}
