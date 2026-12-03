import type { ReactNode } from "react"

// A quiet page heading: a small line of context above a light, book-face title.
// It scrolls away with the page — no sticky chrome.
export function ScreenHeader({ kicker, title, right }: { kicker?: ReactNode; title: ReactNode; right?: ReactNode }) {
  return (
    <header className="safe-top relative">
      <div className="flex items-end justify-between gap-3 pt-14 pb-8">
        <div className="min-w-0">
          {kicker && <p className="mb-1.5 text-[15px] text-soft">{kicker}</p>}
          <h1 className="font-serif text-[34px] leading-[1.15] font-light tracking-[-0.01em] text-ink">{title}</h1>
        </div>
        {right && <div className="flex shrink-0 items-center gap-0.5 pb-1">{right}</div>}
      </div>
    </header>
  )
}
