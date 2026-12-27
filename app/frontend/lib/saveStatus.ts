// One app-wide picture of autosave health, shown by <SaveIndicator>.
// Each autosaving field reports its state under its own key.
import { useSyncExternalStore } from "react"

export type FieldState = "dirty" | "saving" | "error"
export type Overall = "idle" | "saving" | "saved" | "error"

const fields = new Map<string, FieldState>()
const listeners = new Set<() => void>()
let everSaved = false
let snapshot: Overall = "idle"

function recompute() {
  const states = [...fields.values()]
  const next: Overall = states.includes("error")
    ? "error"
    : states.length > 0
      ? "saving"
      : everSaved
        ? "saved"
        : "idle"
  if (next !== snapshot) {
    snapshot = next
    listeners.forEach((l) => l())
  }
}

export const saveStatus = {
  set(key: string, state: FieldState) {
    fields.set(key, state)
    recompute()
  },
  clear(key: string, { saved = false } = {}) {
    fields.delete(key)
    if (saved) everSaved = true
    recompute()
  },
  hasUnsaved() {
    return fields.size > 0
  },
  // Whether the field saved under `key`, or any under `key-…`, still has
  // a change on its way.
  pending(key: string) {
    for (const k of fields.keys()) if (k === key || k.startsWith(`${key}-`)) return true
    return false
  },
}

export function useSaveStatus(): Overall {
  return useSyncExternalStore(
    (cb) => {
      listeners.add(cb)
      return () => listeners.delete(cb)
    },
    () => snapshot,
  )
}

// Flush hooks run when the app is backgrounded so nothing typed is lost.
const flushers = new Set<() => void>()
export function registerFlusher(fn: () => void) {
  flushers.add(fn)
  return () => flushers.delete(fn)
}
export function flushAll() {
  flushers.forEach((f) => f())
}

if (typeof window !== "undefined") {
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") flushAll()
  })
  window.addEventListener("pagehide", flushAll)
  window.addEventListener("beforeunload", (e) => {
    if (saveStatus.hasUnsaved()) {
      flushAll()
      e.preventDefault()
    }
  })
}
