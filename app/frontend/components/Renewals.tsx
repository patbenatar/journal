import { useState } from "react"
import { api, type EntryRenewal } from "../lib/api"
import { BOX, Mark, useHorizon } from "./Horizon"

// Daily renewals on a day's page: the ones still to do, and the finished ones
// too while the line is open. Ticking one sends its mark up to the horizon
// line (components/Horizon.tsx) and folds the row away.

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

  const complete = async (r: EntryRenewal, row: HTMLElement) => {
    if (r.done || flying.has(renewalKey(r))) return
    save(r, true)
    const box = row.querySelector<HTMLElement>("[data-box]")
    const landed = box
      ? horizon.send(renewalKey(r), box, { hideSource: !expanded, onLift: expanded ? undefined : () => setLeaving((s) => new Set(s).add(r.id)) })
      : Promise.resolve()
    setDone(r.id, true)
    await landed
    setLeaving((s) => without(s, r.id))
  }

  const undo = (r: EntryRenewal) => {
    if (flying.size) return
    setDone(r.id, false)
    horizon.undone()
    save(r, false)
  }

  if (renewals.length === 0) return null

  const rows = renewals.filter((r) => expanded || !r.done || flying.has(renewalKey(r)) || leaving.has(r.id))
  if (rows.length === 0) return null

  return (
    <div className="rn-list" data-testid="renewals">
      {rows.map((r) => {
        const inFlight = flying.has(renewalKey(r))
        return (
          <button
            key={r.id}
            type="button"
            className={`rn-row ${r.inspiration ? "rn-has-idea" : ""} ${leaving.has(r.id) ? "rn-leaving" : ""}`}
            data-testid="renewal"
            data-done={r.done || undefined}
            aria-label={`${r.done ? `${r.name}, done. Undo` : `Mark done: ${r.name}`}${r.inspiration ? `. ${r.inspiration}` : ""}`}
            onClick={(e) => (r.done ? !inFlight && undo(r) : complete(r, e.currentTarget))}
          >
            <span className="rn-clip">
              <span className="rn-in">
                <span className="rn-box" data-box>
                  {r.done ? (
                    <span className={inFlight ? "rn-tok rn-pop" : "rn-tok"}>
                      <Mark period={period} size={BOX} />
                    </span>
                  ) : (
                    <span className="rn-ring" />
                  )}
                </span>
                <span className="rn-text">
                  <span className="rn-name">
                    {r.name}
                    {r.every_n_days > 1 && <Occasional />}
                  </span>
                  {r.inspiration && <span className="rn-idea" data-testid="renewal-idea">{r.inspiration}</span>}
                </span>
              </span>
            </span>
          </button>
        )
      })}
    </div>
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
