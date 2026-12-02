// Debounced autosave for one field.
//
// * Saves `value` DELAY ms after the last change; never more than one request
//   in flight per field — edits made meanwhile are sent right after.
// * Failures retry with backoff (and immediately when the device comes back
//   online); the indicator shows "Not saved" until it succeeds.
// * When the app is backgrounded/closed, pending edits are flushed at once
//   with `keepalive` so iOS doesn't drop them.
import { useEffect, useRef } from "react"
import { registerFlusher, saveStatus } from "./saveStatus"

type Save = (value: string, opts: { keepalive: boolean }) => Promise<unknown>

const DELAY = 600
const MAX_BACKOFF = 30_000

export function useAutosave(key: string, value: string, save: Save) {
  const latest = useRef(value)
  const saved = useRef(value)
  const saveFn = useRef(save)
  const inFlight = useRef(false)
  const timer = useRef<number | undefined>(undefined)
  const backoff = useRef(2000)

  latest.current = value
  saveFn.current = save

  const run = useRef((keepalive = false) => {})
  run.current = (keepalive = false) => {
    window.clearTimeout(timer.current)
    if (latest.current === saved.current) {
      saveStatus.clear(key)
      return
    }
    if (inFlight.current) return // the in-flight save re-checks when it finishes
    const sending = latest.current
    inFlight.current = true
    saveStatus.set(key, "saving")
    saveFn.current(sending, { keepalive })
      .then(() => {
        saved.current = sending
        backoff.current = 2000
        inFlight.current = false
        if (latest.current !== saved.current) {
          run.current()
        } else {
          saveStatus.clear(key, { saved: true })
        }
      })
      .catch(() => {
        inFlight.current = false
        saveStatus.set(key, "error")
        timer.current = window.setTimeout(() => run.current(), backoff.current)
        backoff.current = Math.min(backoff.current * 2, MAX_BACKOFF)
      })
  }

  // Debounce on every change.
  useEffect(() => {
    if (value === saved.current) return
    saveStatus.set(key, "dirty")
    window.clearTimeout(timer.current)
    timer.current = window.setTimeout(() => run.current(), DELAY)
  }, [key, value])

  // Flush on background / unmount; retry when connectivity returns.
  useEffect(() => {
    const flush = () => run.current(true)
    const unregister = registerFlusher(flush)
    window.addEventListener("online", flush)
    return () => {
      unregister()
      window.removeEventListener("online", flush)
      flush()
    }
  }, [key])
}
