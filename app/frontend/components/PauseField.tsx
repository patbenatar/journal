import { useState } from "react"
import { useAutosave } from "../lib/useAutosave"
import { addDays, monthDay, parseIso, todayIso, weekday } from "../lib/dates"
import { Minus, PauseIcon, Plus } from "./Icons"

export const MAX_PAUSE_DAYS = 60
export const FIRST_PAUSE = 3

// Settings: pause a question or renewal for a few days. One tap pauses it
// (for FIRST_PAUSE days) and saves; the days can then be changed, each
// change saved as it's made. Until `pausedUntil` (the first day it's back)
// today's page leaves it out, unless it's already answered or done; it's
// still there for ChatGPT. Resuming brings it back to today's page at once.
export function PauseField({ saveKey, initial, save, onChange: changed }: {
  saveKey: string
  initial: string | null
  save: (pausedUntil: string | null, opts: { keepalive: boolean }) => Promise<unknown>
  onChange?: (pausedUntil: string | null) => void
}) {
  // ("" while it isn't paused, for the autosave.)
  const [value, setValue] = useState(initial ?? "")
  useAutosave(saveKey, value, (v, opts) => save(v || null, opts))
  const pausedUntil = value || null
  const onChange = (v: string | null) => {
    setValue(v ?? "")
    changed?.(v)
  }
  const today = todayIso()
  const left = pausedUntil ? Math.round((parseIso(pausedUntil).getTime() - parseIso(today).getTime()) / 86_400_000) : 0

  if (pausedUntil && left > 0) {
    return (
      <div className="mt-1.5 rounded-xl bg-base px-3 py-2 text-[13px] text-soft" data-testid="pause-setting">
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
          <PauseDays label="Paused for" days={left} onDays={(n) => onChange(addDays(today, n))} />
          <button type="button" onClick={() => onChange(null)} data-testid="resume" className="btn-quiet -mr-2 ml-auto text-[13px]">
            Resume now
          </button>
        </div>
        <p className="mt-0.5" data-testid="paused-until">
          Back on {weekday(pausedUntil)}, {monthDay(pausedUntil)}.
        </p>
      </div>
    )
  }

  return (
    <button
      type="button"
      onClick={() => onChange(addDays(today, FIRST_PAUSE))}
      data-testid="pause"
      className="btn-quiet -ml-3 text-[13px]"
    >
      <PauseIcon className="size-3.5" /> Pause for a few days
    </button>
  )
}

export function PauseDays({ label, days, onDays }: { label: string; days: number; onDays: (n: number) => void }) {
  return (
    <div className="flex items-center gap-1">
      <span>{label}</span>
      <button type="button" aria-label="Fewer days" disabled={days <= 1} onClick={() => onDays(days - 1)} className="rounded-full p-1.5 text-sage disabled:opacity-30 active:bg-sage-wash"><Minus /></button>
      <span className="min-w-5 text-center text-[15px] text-ink tabular-nums" data-testid="pause-days">{days}</span>
      <button type="button" aria-label="More days" disabled={days >= MAX_PAUSE_DAYS} onClick={() => onDays(days + 1)} className="rounded-full p-1.5 text-sage disabled:opacity-30 active:bg-sage-wash"><Plus className="size-4" /></button>
      <span>{days === 1 ? "day" : "days"}</span>
    </div>
  )
}
