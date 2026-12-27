import { useState } from "react"
import { useAutosave } from "../lib/useAutosave"
import { addDays, monthDay, parseIso, todayIso, weekday } from "../lib/dates"
import { Minus, PauseIcon, Plus } from "./Icons"

export const MAX_PAUSE_DAYS = 60
const FIRST_PAUSE = 3

// Settings: pause a question or renewal for a few days. Until `pausedUntil`
// (the first day it's back) today's page leaves it out, unless it's already
// answered or done; it's still there for ChatGPT. Resuming brings it back to
// today's page at once.
export function PauseField({ saveKey, initial, save, what }: {
  saveKey: string
  initial: string | null
  save: (pausedUntil: string | null, opts: { keepalive: boolean }) => Promise<unknown>
  what: string
}) {
  // ("" while it isn't paused, for the autosave.)
  const [value, setValue] = useState(initial ?? "")
  useAutosave(saveKey, value, (v, opts) => save(v || null, opts))
  const pausedUntil = value || null
  const onChange = (v: string | null) => setValue(v ?? "")
  const [choosing, setChoosing] = useState(false)
  const [days, setDays] = useState(FIRST_PAUSE)
  const today = todayIso()
  const left = pausedUntil ? Math.round((parseIso(pausedUntil).getTime() - parseIso(today).getTime()) / 86_400_000) : 0

  if (pausedUntil && left > 0) {
    return (
      <div className="mt-1.5 rounded-xl bg-base px-3 py-2 text-[13px] text-soft" data-testid="pause-setting">
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
          <Days label="Paused for" days={left} onDays={(n) => onChange(addDays(today, n))} />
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

  if (choosing) {
    return (
      <div className="mt-1.5 rounded-xl bg-base px-3 py-2 text-[13px] text-soft" data-testid="pause-setting">
        <p>Leave this {what} off your pages for a while. Anything you've already written stays.</p>
        <div className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1">
          <Days label="Pause for" days={days} onDays={setDays} />
          <div className="ml-auto flex">
            <button type="button" onClick={() => setChoosing(false)} className="btn-quiet text-[13px] text-soft">Cancel</button>
            <button
              type="button"
              data-testid="pause-confirm"
              onClick={() => {
                setChoosing(false)
                onChange(addDays(today, days))
              }}
              className="btn-quiet -mr-2 text-[13px]"
            >
              Pause
            </button>
          </div>
        </div>
      </div>
    )
  }

  return (
    <button
      type="button"
      onClick={() => {
        setDays(FIRST_PAUSE)
        setChoosing(true)
      }}
      data-testid="pause"
      className="btn-quiet -ml-3 text-[13px]"
    >
      <PauseIcon className="size-3.5" /> Pause for a few days
    </button>
  )
}

function Days({ label, days, onDays }: { label: string; days: number; onDays: (n: number) => void }) {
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
