import { useEffect, useRef, useState, type ReactNode } from "react"
import { createPortal } from "react-dom"
import { Markdown } from "../lib/markdown"
import { Close } from "./Icons"

// A message to read (Markdown) in a sheet: up from the bottom on a phone, a
// centred card on a wide screen. Used for a renewal's message (its title
// carries the renewal's circle, as `lead`) and a question's.

// Which sheet is open, and whether it's folding away; focus goes back to
// whatever opened it once it's gone.
export function useReadingSheet<T>() {
  const [reading, setReading] = useState<T | null>(null)
  const [closing, setClosing] = useState(false)
  const opener = useRef<HTMLElement | null>(null)

  const open = (item: T, from: HTMLElement) => {
    opener.current = from
    setClosing(false)
    setReading(item)
  }

  const close = () => {
    if (closing) return
    setClosing(true)
    window.setTimeout(() => {
      setReading(null)
      setClosing(false)
      opener.current?.focus({ preventScroll: true })
    }, 260)
  }

  return { reading, closing, open, close }
}

export function ReadingSheet({ id, title, subtitle, lead, text, closing, onClose, testId, titleClassName, period }: {
  id: string
  title: ReactNode
  subtitle?: ReactNode
  // Something before the title, focused first (a renewal's circle).
  lead?: ReactNode
  text: string
  closing: boolean
  onClose: () => void
  // Prefix for data-testid: `${testId}-sheet`, `-sheet-close`, `-message`.
  testId: string
  titleClassName?: string
  // The hour's colours for a renewal's circle (.rn[data-period]).
  period?: string
}) {
  const sheet = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const first = sheet.current?.querySelector<HTMLElement>("[data-sheet-lead] button, [data-sheet-close]")
    first?.focus({ preventScroll: true })
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && onClose()
    window.addEventListener("keydown", onKey)
    const html = document.documentElement
    const overflow = html.style.overflow
    html.style.overflow = "hidden"
    return () => {
      window.removeEventListener("keydown", onKey)
      html.style.overflow = overflow
    }
  }, [])

  // On the body, so a card's own transforms never hold it in place.
  return createPortal(
    <div className={period ? "rn rn-sheet-layer" : "rn-sheet-layer"} data-period={period} data-closing={closing || undefined} onClick={(e) => e.stopPropagation()}>
      <button type="button" className="rn-scrim" aria-label="Close" tabIndex={-1} onClick={onClose} />
      <div ref={sheet} className="rn-sheet" role="dialog" aria-modal="true" aria-labelledby={id} data-testid={`${testId}-sheet`}>
        <div className="rn-sheet-head">
          {lead && <div data-sheet-lead className="contents">{lead}</div>}
          <div className="rn-sheet-title">
            <h2 id={id} className={titleClassName}>{title}</h2>
            {subtitle && <p>{subtitle}</p>}
          </div>
          <button type="button" className="rn-sheet-close" aria-label="Close" data-sheet-close data-testid={`${testId}-sheet-close`} onClick={onClose}>
            <Close className="size-4" />
          </button>
        </div>
        <div className="rn-message" data-testid={`${testId}-message`}>
          <Markdown text={text} />
        </div>
      </div>
    </div>,
    document.body,
  )
}

// A small page: there are words to read.
export function PageMark({ className = "rn-page", testId }: { className?: string; testId?: string }) {
  return (
    <svg className={className} viewBox="0 0 14 16" aria-hidden="true" data-testid={testId}>
      <path d="M2.5 1.5h6l3 3v10h-9z" fill="none" stroke="currentColor" strokeWidth="1.2" strokeLinejoin="round" />
      <path d="M5 8h4.5M5 10.8h4.5" stroke="currentColor" strokeWidth="1.2" strokeLinecap="round" />
    </svg>
  )
}
