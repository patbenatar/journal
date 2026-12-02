import { useSaveStatus } from "../lib/saveStatus"
import { Check } from "./Icons"

// The "no save button" reassurance: Saving… → Saved ✓, or a retry warning.
export function SaveIndicator() {
  const status = useSaveStatus()
  if (status === "idle") return <span data-testid="save-status" data-status="idle" />

  const label = status === "saving" ? "Saving…" : status === "saved" ? "Saved" : "Not saved — retrying"
  const tone = status === "error" ? "text-warn" : status === "saved" ? "text-ok" : "text-muted"
  return (
    <span
      data-testid="save-status"
      data-status={status}
      role="status"
      aria-live="polite"
      className={`inline-flex items-center gap-1 text-xs font-medium transition-colors ${tone}`}
    >
      {status === "saved" && <Check />}
      {status === "saving" && <span className="size-1.5 animate-pulse rounded-full bg-current" />}
      {label}
    </span>
  )
}
