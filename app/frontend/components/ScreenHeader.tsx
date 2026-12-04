import type { ReactNode } from "react"

// A quiet, compact page heading: a line of context with any controls beside
// it, then a light book-face title on a single line (the full width, so even
// "Wednesday, September 30" fits a phone). It scrolls away with the page.
export function ScreenHeader({ kicker, title, right }: { kicker?: ReactNode; title: ReactNode; right?: ReactNode }) {
  return (
    <header className="safe-top relative">
      <div className="pt-4 pb-5">
        <div className="flex min-h-11 items-center justify-between gap-3">
          <p className="min-w-0 truncate text-[15px] text-soft">{kicker}</p>
          {right && <div className="-mr-2.5 flex shrink-0 items-center gap-0.5">{right}</div>}
        </div>
        <h1 className="truncate font-serif text-[26px] leading-tight font-light tracking-[-0.01em] text-ink">{title}</h1>
      </div>
    </header>
  )
}
