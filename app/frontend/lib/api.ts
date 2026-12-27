// Thin JSON client for the Rails API. Session-cookie auth + CSRF header.

export class ApiError extends Error {
  constructor(public status: number, public body: unknown) {
    super(`API ${status}`)
  }
}

let csrfToken = document.querySelector<HTMLMetaElement>('meta[name="csrf-token"]')?.content ?? ""

export function setCsrfToken(token: string) {
  csrfToken = token
}

type Options = { keepalive?: boolean; retried?: boolean }

async function request<T>(method: string, path: string, body?: unknown, opts: Options = {}): Promise<T> {
  const res = await fetch(path, {
    method,
    credentials: "same-origin",
    keepalive: opts.keepalive,
    headers: {
      Accept: "application/json",
      "Content-Type": "application/json",
      "X-CSRF-Token": csrfToken,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  })

  if (res.status === 401) {
    window.location.href = "/users/sign_in"
    throw new ApiError(401, null)
  }
  if (res.status === 204) return null as T

  const json = await res.json().catch(() => null)
  if (res.status === 422 && json?.error === "invalid_csrf" && !opts.retried) {
    // The page sat open long enough for its token to go stale; refresh it.
    const me = await request<{ csrf_token: string }>("GET", "/api/me")
    setCsrfToken(me.csrf_token)
    return request<T>(method, path, body, { ...opts, retried: true })
  }
  if (!res.ok) throw new ApiError(res.status, json)
  return json as T
}

export const api = {
  get: <T>(path: string) => request<T>("GET", path),
  post: <T>(path: string, body?: unknown) => request<T>("POST", path, body ?? {}),
  patch: <T>(path: string, body: unknown, opts?: Options) => request<T>("PATCH", path, body, opts),
  del: (path: string) => request<null>("DELETE", path),
}

// ---- Shapes (mirror app/presenters/entry_presenter.rb and the controllers) ----

export type Me = {
  email: string
  time_zone: string
  today: string
  personal_context: string
  use_recent_entries_for_prompts: boolean
  ai_configured: boolean
  fresh_question_source: "app" | "chatgpt"
  chatgpt_deadline_hour: number
  mcp_url: string
  connections: Connection[]
  csrf_token: string
}

export type Connection = {
  id: number
  name: string
  connected_at: string
  last_used_at: string | null
}

export type PromptKind = "fixed" | "random" | "custom"
export type EntryPrompt = {
  id: number
  kind: PromptKind
  status: "ready" | "pending" | "failed"
  source: string
  body: string
  // More to read about the question (Markdown); null when it has none.
  message: string | null
  response: string
  position: number
  // Counts on the day's horizon line (components/Horizon.tsx).
  done: boolean
  completed_at: string | null
  // The Settings question it came from (null for your own, or once deleted).
  template_id: number | null
}

export type Entry = {
  date: string
  notes: string
  updated_at: string
  prompts: EntryPrompt[]
  renewals: EntryRenewal[]
}

// A renewal on one day's page.
export type EntryRenewal = {
  id: number
  // The renewal in Settings it came from (null once that's deleted).
  renewal_id: number | null
  name: string
  // One of the renewal's ideas, picked for this day (null when it has none).
  inspiration: string | null
  // The renewal's message (Markdown), as it was that day; null when it has none.
  message: string | null
  every_n_days: number
  done: boolean
  completed_at: string | null
}

// One of the user's renewals (Settings). every_n_days 1 = every day; more =
// once in every that-many days. `upcoming` lists the next days it's due.
// `inspirations`: ideas, one of which comes with it each time it's due.
export type Renewal = {
  id: number
  name: string
  every_n_days: number
  position: number
  inspirations: string[]
  // Words to read (Markdown), opened from the renewal on the day page.
  message: string
  upcoming: string[]
  // Paused until this day (the first it's back): today's page leaves it out
  // unless it's done. Null when it isn't paused.
  paused_until: string | null
}

export type EntrySummary = {
  date: string
  answered: number
  total: number
  has_notes: boolean
  excerpt: string
  words: number
}

export type PromptTemplate = {
  id: number
  kind: "fixed" | "random"
  body: string
  message: string
  active: boolean
  position: number
  // Paused until this day (the first it's back): today's page leaves it out
  // unless it's answered. Null when it isn't paused.
  paused_until: string | null
}
