// Settings' questions and renewals, shared by the list (SettingsScreen) and
// each one's own page (SettingsDetail), so a change made on its page shows in
// the list's state line on the way back, before any reload.
import { useSyncExternalStore } from "react"
import { api, type PromptTemplate, type Renewal } from "./api"
import { saveStatus } from "./saveStatus"
import { addDays, monthDay, todayIso, weekday } from "./dates"

type State = { templates: PromptTemplate[] | null; renewals: Renewal[] | null }

let state: State = { templates: null, renewals: null }
const listeners = new Set<() => void>()

function set(next: Partial<State>) {
  state = { ...state, ...next }
  listeners.forEach((l) => l())
}

function subscribe(l: () => void) {
  listeners.add(l)
  return () => listeners.delete(l)
}

export function useSettings(): State {
  return useSyncExternalStore(subscribe, () => state)
}

// Loads both lists from the server. Called when Settings or one of its pages
// opens; what's already here shows meanwhile. One with a change still on
// its way (just edited on its page) keeps the copy here.
export async function loadSettings() {
  const [t, r] = await Promise.all([
    api.get<{ prompt_templates: PromptTemplate[] }>("/api/prompt_templates"),
    api.get<{ renewals: Renewal[] }>("/api/renewals"),
  ])
  const keep = <T extends { id: number }>(incoming: T[], mine: T[] | null, prefix: string) =>
    incoming.map((x) => (saveStatus.pending(`${prefix}-${x.id}`) ? (mine?.find((m) => m.id === x.id) ?? x) : x))
  set({ templates: keep(t.prompt_templates, state.templates, "template"), renewals: keep(r.renewals, state.renewals, "renewal") })
}

export const setTemplates = (fn: (ts: PromptTemplate[]) => PromptTemplate[]) => set({ templates: fn(state.templates ?? []) })
export const setRenewals = (fn: (rs: Renewal[]) => Renewal[]) => set({ renewals: fn(state.renewals ?? []) })

export const updateTemplate = (id: number, patch: Partial<PromptTemplate>) =>
  setTemplates((ts) => ts.map((t) => (t.id === id ? { ...t, ...patch } : t)))
export const updateRenewal = (id: number, patch: Partial<Renewal>) =>
  setRenewals((rs) => rs.map((r) => (r.id === id ? { ...r, ...patch } : r)))

// Paused on today's page: paused_until is the first day it's back.
export function pausedUntil(until: string | null): string | null {
  return until && until > todayIso() ? until : null
}

// A day as a row says it: "Thursday" within the week, else "Thursday, January 5".
function dayLabel(iso: string): string {
  return iso <= addDays(todayIso(), 6) ? weekday(iso) : `${weekday(iso)}, ${monthDay(iso)}`
}

export type StateLine = { icon: "pause" | "message" | "repeat"; text: string } | null

// A row's one line of state, as a short sentence (never a dotted list).
export function templateState(t: PromptTemplate): StateLine {
  const until = pausedUntil(t.paused_until)
  if (until) return { icon: "pause", text: `Paused until ${weekday(until)}, ${monthDay(until)}` }
  if (t.kind === "fixed" && t.message.trim()) return { icon: "message", text: "With a message" }
  return null
}

export function renewalState(r: Renewal): StateLine {
  const until = pausedUntil(r.paused_until)
  if (until) return { icon: "pause", text: `Paused until ${weekday(until)}, ${monthDay(until)}` }
  const ideas = r.inspirations.filter((i) => i.trim()).length
  const extras = [ideas ? (ideas === 1 ? "1 idea" : `${ideas} ideas`) : null, r.message.trim() ? "a message" : null].filter(Boolean)
  const withExtras = extras.length ? `, with ${extras.join(" and ")}` : ""
  if (r.every_n_days <= 1) return extras.length ? { icon: "repeat", text: `Every day${withExtras}` } : null
  const next = r.upcoming[0]
  const when = next ? (next === todayIso() ? ", due today" : `, next on ${dayLabel(next)}`) : ""
  return { icon: "repeat", text: `Every ${r.every_n_days} days${when}${withExtras}` }
}

