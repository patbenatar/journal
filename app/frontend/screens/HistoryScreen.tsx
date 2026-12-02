import { useEffect, useRef, useState } from "react"
import { api, type EntrySummary } from "../lib/api"
import { monthYear, parseIso, todayIso } from "../lib/dates"
import { dayPath, navigate } from "../lib/router"
import { ScreenHeader } from "../components/ScreenHeader"

type Page = { entries: EntrySummary[]; has_more: boolean }

export function HistoryScreen() {
  const [entries, setEntries] = useState<EntrySummary[] | null>(null)
  const [hasMore, setHasMore] = useState(false)
  const [loadingMore, setLoadingMore] = useState(false)
  const [error, setError] = useState(false)
  const datePicker = useRef<HTMLInputElement>(null)
  const today = todayIso()

  useEffect(() => {
    api.get<Page>("/api/entries")
      .then((p) => {
        setEntries(p.entries)
        setHasMore(p.has_more)
      })
      .catch(() => setError(true))
  }, [])

  const loadMore = async () => {
    if (!entries?.length) return
    setLoadingMore(true)
    try {
      const p = await api.get<Page>(`/api/entries?before=${entries[entries.length - 1].date}`)
      setEntries([...entries, ...p.entries])
      setHasMore(p.has_more)
    } finally {
      setLoadingMore(false)
    }
  }

  const open = (date: string) => navigate(date === today ? "/" : dayPath(date))

  // Group rows by month.
  const groups: { month: string; items: EntrySummary[] }[] = []
  for (const e of entries ?? []) {
    const month = monthYear(e.date)
    if (groups.at(-1)?.month !== month) groups.push({ month, items: [] })
    groups.at(-1)!.items.push(e)
  }

  return (
    <div className="app-shell app-gutter pb-32">
      <ScreenHeader
        eyebrow={<span>Journal</span>}
        title="Past pages"
        right={
          <label className="btn-quiet relative text-accent">
            Go to date
            <input
              ref={datePicker}
              type="date"
              max={today}
              aria-label="Go to date"
              className="absolute inset-0 opacity-0"
              onChange={(e) => e.target.value && open(e.target.value)}
            />
          </label>
        }
      />

      {error && <p className="mt-10 text-center text-muted">Couldn't load your pages.</p>}
      {entries === null && !error && <p className="mt-10 text-center text-muted">Loading…</p>}
      {entries?.length === 0 && (
        <div className="mt-16 text-center">
          <p className="font-serif text-xl">Nothing here yet.</p>
          <p className="mt-1 text-[15px] text-muted">Your pages will collect here, day by day.</p>
        </div>
      )}

      {groups.map((g) => (
        <section key={g.month} className="mt-4">
          <h2 className="mb-2 px-1 text-xs font-semibold tracking-wider text-muted uppercase">{g.month}</h2>
          <ul className="card divide-y divide-line overflow-hidden">
            {g.items.map((e) => (
              <li key={e.date}>
                <button type="button" onClick={() => open(e.date)} className="flex w-full gap-4 px-4 py-3.5 text-left active:bg-line/40" data-testid="history-row">
                  <div className="w-10 shrink-0 text-center">
                    <div className="font-serif text-2xl leading-none text-ink">{parseIso(e.date).getDate()}</div>
                    <div className="mt-1 text-[11px] font-medium text-muted uppercase">
                      {parseIso(e.date).toLocaleDateString(undefined, { weekday: "short" })}
                    </div>
                  </div>
                  <div className="min-w-0 flex-1">
                    <p className={`line-clamp-2 font-serif text-[15px] leading-snug ${e.excerpt ? "text-ink" : "text-faint italic"}`}>
                      {e.excerpt || "Nothing written yet"}
                    </p>
                    <p className="mt-1 text-xs text-muted">
                      {e.answered}/{e.total} prompts{e.has_notes ? " · thoughts" : ""}{e.words ? ` · ${e.words} words` : ""}
                    </p>
                  </div>
                </button>
              </li>
            ))}
          </ul>
        </section>
      ))}

      {hasMore && (
        <button type="button" onClick={loadMore} disabled={loadingMore} className="btn-quiet mx-auto mt-4 flex text-accent">
          {loadingMore ? "Loading…" : "Show older pages"}
        </button>
      )}
    </div>
  )
}
