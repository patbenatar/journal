import { useEffect, useRef, useState } from "react"
import { useAutosave } from "../lib/useAutosave"
import { AutoTextarea } from "./AutoTextarea"
import { ChevronDown, ChevronRight, Plus } from "./Icons"

// Settings: a message (Markdown) to read from the day page, under a renewal
// or a question. Hidden behind "Add a message" until there is one.
export function MessageField({ saveKey, initial, save, hint, placeholder, className = "" }: {
  saveKey: string
  initial: string
  save: (v: string, opts: { keepalive: boolean }) => Promise<unknown>
  hint: string
  placeholder: string
  className?: string
}) {
  const [message, setMessage] = useState(initial)
  const [open, setOpen] = useState(false)
  const ref = useRef<HTMLTextAreaElement>(null)
  useAutosave(saveKey, message, save)
  useEffect(() => {
    if (open && !message) ref.current?.focus()
  }, [open])

  if (!open && !message.trim()) {
    return (
      <button type="button" onClick={() => setOpen(true)} data-testid="add-message" className={`btn-quiet -ml-3 text-[13px] ${className}`}>
        <Plus className="size-3.5" /> Add a message
      </button>
    )
  }

  return (
    <div className={className} data-testid="message-setting">
      <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        aria-expanded={open}
        data-testid="toggle-message"
        className="-ml-3 inline-flex items-center gap-1 rounded-full px-3 py-1.5 text-[13px] text-soft active:bg-sage-wash"
      >
        {open ? <ChevronDown className="size-3.5" /> : <ChevronRight className="size-3.5" />}
        Message
      </button>
      {open && (
        <div className="pb-1">
          <p className="mb-1.5 text-[13px] text-soft">{hint} Markdown works: # headings, - lists, **bold**, &gt; quotes.</p>
          <AutoTextarea
            ref={ref}
            value={message}
            onChange={setMessage}
            minRows={4}
            placeholder={placeholder}
            aria-label="Message"
            className="writing rounded-xl bg-base px-3 py-2 text-[16px] leading-relaxed"
          />
        </div>
      )}
    </div>
  )
}
