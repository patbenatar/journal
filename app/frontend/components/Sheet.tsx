import { useEffect, type ReactNode } from "react"

export type SheetAction = { label: string; onSelect: () => void; destructive?: boolean; testId?: string }

// iOS-style action sheet.
export function ActionSheet({ open, title, actions, onClose }: {
  open: boolean
  title?: ReactNode
  actions: SheetAction[]
  onClose: () => void
}) {
  useEffect(() => {
    if (!open) return
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && onClose()
    window.addEventListener("keydown", onKey)
    return () => window.removeEventListener("keydown", onKey)
  }, [open, onClose])

  if (!open) return null
  return (
    <div className="fixed inset-0 z-40 flex items-end" role="dialog" aria-modal="true">
      <button type="button" aria-label="Close" className="absolute inset-0 bg-black/30 animate-[fade_150ms_ease-out]" onClick={onClose} />
      <div className="app-shell relative px-3 pb-3 safe-bottom animate-[rise_200ms_ease-out]">
        <div className="overflow-hidden rounded-2xl bg-card shadow-xl">
          {title && <div className="border-b border-line px-4 py-3 text-center text-[13px] text-muted">{title}</div>}
          {actions.map((a) => (
            <button
              key={a.label}
              type="button"
              data-testid={a.testId}
              onClick={() => {
                onClose()
                a.onSelect()
              }}
              className={`block w-full border-b border-line px-4 py-3.5 text-center text-[17px] last:border-b-0 active:bg-line/50 ${a.destructive ? "text-red-600 dark:text-red-400" : "text-accent"}`}
            >
              {a.label}
            </button>
          ))}
        </div>
        <button type="button" onClick={onClose} className="mt-2 block w-full rounded-2xl bg-card py-3.5 text-[17px] font-semibold text-accent shadow-xl active:bg-line/50">
          Cancel
        </button>
      </div>
    </div>
  )
}
