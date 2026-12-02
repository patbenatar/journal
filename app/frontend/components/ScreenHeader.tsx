import type { ReactNode } from "react"
import { SaveIndicator } from "./SaveIndicator"

// iOS-style large title with the save indicator tucked in the top line.
export function ScreenHeader({ eyebrow, title, right }: { eyebrow?: ReactNode; title: ReactNode; right?: ReactNode }) {
  return (
    <header className="safe-top sticky top-0 z-10 -mx-4 bg-paper/85 px-4 backdrop-blur-xl md:-mx-6 md:px-6">
      <div className="flex items-end justify-between gap-3 pt-4 pb-3">
        <div className="min-w-0">
          <div className="flex h-5 items-center gap-2 text-xs font-semibold tracking-wider text-muted uppercase">
            {eyebrow}
            <span className="normal-case tracking-normal"><SaveIndicator /></span>
          </div>
          <h1 className="truncate font-serif text-[32px] leading-tight text-ink">{title}</h1>
        </div>
        {right && <div className="flex shrink-0 items-center gap-1 pb-1">{right}</div>}
      </div>
    </header>
  )
}
