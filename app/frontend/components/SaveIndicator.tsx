import { useEffect, useState } from "react"
import { useSaveStatus } from "../lib/saveStatus"
import { Check } from "./Icons"

// The "no save button" reassurance. It floats quietly at the top center (the
// header keeps its controls at the right):
// "Saving" while typing, then "Saved" with a check for a moment before it
// fades away, so it never nags. A failed save stays visible until it goes
// through.
const SAVED_VISIBLE_MS = 1000
export function SaveIndicator() {
  const status = useSaveStatus()
  const [gone, setGone] = useState(false)

  useEffect(() => {
    setGone(false)
    if (status !== "saved") return
    const t = window.setTimeout(() => setGone(true), SAVED_VISIBLE_MS)
    return () => window.clearTimeout(t)
  }, [status])

  if (status === "idle") return <span data-testid="save-status" data-status="idle" className="hidden" />

  const label = status === "saving" ? "Saving" : status === "saved" ? "Saved" : "Not saved yet, retrying"
  return (
    <div className="pointer-events-none fixed inset-x-0 top-0 z-30">
      <div className="app-shell app-gutter safe-top flex justify-center">
        <span
          data-testid="save-status"
          data-status={status}
          role="status"
          aria-live="polite"
          className={`mt-3 inline-flex items-center gap-1.5 rounded-full bg-base/80 px-3 py-1 text-[13px] backdrop-blur transition-opacity duration-500 ${
            status === "error" ? "text-rose" : "text-soft"
          } ${gone ? "opacity-0" : "opacity-100"}`}
        >
          {status === "saved" && <Check className="size-3.5 text-sage" />}
          {status === "saving" && <span className="size-1.5 animate-pulse rounded-full bg-sage/70" />}
          {label}
        </span>
      </div>
    </div>
  )
}
