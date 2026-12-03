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
    <div className="relative">
      <div className="horizon" aria-hidden />
      <div className="app-shell app-gutter relative pb-40">
        <ScreenHeader
          kicker="Your pages"
          title="Looking back"
          right={
            <label className="btn-quiet relative">
              Go to a date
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

        {error && <p className="text-soft">Your pages didn't load. Check your connection, then reopen this tab.</p>}
        {entries === null && !error && <p className="text-soft">Gathering your pages…</p>}
        {entries?.length === 0 && (
          <div>
            <p className="font-serif text-[22px] font-light">Nothing here yet.</p>
            <p className="mt-2 text-[15px] text-soft">Each day you write will gather here.</p>
          </div>
        )}

        <div className="space-y-10">
          {groups.map((g) => (
            <section key={g.month}>
              <h2 className="mb-3 px-1 font-serif text-[17px] text-soft">{g.month}</h2>
              <ul className="group-surface divide-y divide-line overflow-hidden">
                {g.items.map((e) => (
                  <li key={e.date}>
                    <button type="button" onClick={() => open(e.date)} className="flex w-full gap-5 px-5 py-4 text-left active:bg-sage-wash" data-testid="history-row">
                      <div className="w-9 shrink-0 pt-0.5 text-center">
                        <div className="font-serif text-[26px] leading-none font-light text-ink">{parseIso(e.date).getDate()}</div>
                        <div className="mt-1.5 text-[12px] text-soft">
                          {parseIso(e.date).toLocaleDateString(undefined, { weekday: "short" })}
                        </div>
                      </div>
                      <div className="min-w-0 flex-1">
                        <p className={`line-clamp-2 font-serif text-[16px] leading-relaxed ${e.excerpt ? "text-ink" : "text-faint italic"}`}>
                          {e.excerpt || "Nothing written yet"}
                        </p>
                        <p className="mt-1.5 text-[13px] text-soft">{summaryLine(e)}</p>
                      </div>
                    </button>
                  </li>
                ))}
              </ul>
            </section>
          ))}
        </div>

        {hasMore && (
          <button type="button" onClick={loadMore} disabled={loadingMore} className="btn-quiet mx-auto mt-6 flex">
            {loadingMore ? "Gathering…" : "Show earlier pages"}
          </button>
        )}
      </div>
    </div>
  )
}

function summaryLine(e: EntrySummary): string {
  const parts = [`${e.answered} of ${e.total} answered`]
  if (e.words) parts.push(`${e.words} ${e.words === 1 ? "word" : "words"}`)
  return parts.join(", ")
}
