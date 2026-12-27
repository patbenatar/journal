import { useEffect, useRef, useState } from "react"
import { api } from "../lib/api"
import { useAutosave } from "../lib/useAutosave"
import { AutoTextarea } from "./AutoTextarea"
import { ChevronDown, ChevronRight, Close, Plus } from "./Icons"

// A renewal's ideas (Settings → Renewals): each time the renewal comes up,
// one of them comes with it, picked at random. One idea per field; Enter
// starts the next, Backspace in an empty one removes it, and pasting several
// lines (a list from Notes) splits them into one idea each.

type Idea = { key: number; text: string }

let nextKey = 1
const toIdeas = (texts: string[]): Idea[] => texts.map((text) => ({ key: nextKey++, text }))

// List markers a pasted list may carry: "- ", "1. ", "2) ", "[ ] ", and
// bullets ("*", "•"…) even with no space after them. A dash needs its space,
// so an idea that starts with one keeps it.
const MARKER = /^\s*(?:(?:[-–—]|\d{1,3}[.)]|\[[ xX]?\])\s+|[*•‣◦▪☐☑✓✔]+\s*)/

export function splitIdeas(text: string): string[] {
  return text
    .split(/\r?\n/)
    .map((line) => line.replace(MARKER, "").trim())
    .filter(Boolean)
}

export function RenewalIdeas({ renewalId, initial, onChange, alwaysOpen = false }: {
  renewalId: number
  initial: string[]
  onChange?: (ideas: string[]) => void
  // On the renewal's own page there's room: the list shows, with no toggle.
  alwaysOpen?: boolean
}) {
  const [ideas, setIdeas] = useState<Idea[]>(() => toIdeas(initial))
  const [toggled, setOpen] = useState(false)
  const open = alwaysOpen || toggled
  const [focus, setFocus] = useState<{ key: number; at?: number } | null>(null)
  const fields = useRef(new Map<number, HTMLTextAreaElement>())

  const texts = ideas.map((i) => i.text)
  useAutosave(`renewal-${renewalId}-ideas`, JSON.stringify(texts), (v, { keepalive }) =>
    api.patch(`/api/renewals/${renewalId}`, { renewal: { inspirations: JSON.parse(v) } }, { keepalive }),
  )
  const count = texts.filter((t) => t.trim()).length
  const joined = JSON.stringify(texts)
  useEffect(() => onChange?.(texts), [joined])

  useEffect(() => {
    if (!focus) return
    const el = fields.current.get(focus.key)
    if (!el) return
    el.focus()
    const at = focus.at ?? el.value.length
    el.setSelectionRange(at, at)
    setFocus(null)
  }, [focus, ideas])

  const set = (key: number, text: string) => setIdeas((list) => list.map((i) => (i.key === key ? { ...i, text } : i)))

  const add = () => {
    const idea = { key: nextKey++, text: "" }
    setIdeas((list) => [...list, idea])
    setOpen(true)
    setFocus({ key: idea.key })
  }

  const remove = (key: number, focusPrevious = false) => {
    const i = ideas.findIndex((x) => x.key === key)
    setIdeas((list) => list.filter((x) => x.key !== key))
    if (focusPrevious && i > 0) setFocus({ key: ideas[i - 1].key })
  }

  const onPaste = (idea: Idea, e: React.ClipboardEvent<HTMLTextAreaElement>) => {
    const pasted = e.clipboardData.getData("text")
    if (!/\r?\n/.test(pasted.trim())) return
    const lines = splitIdeas(pasted)
    if (lines.length === 0) return
    e.preventDefault()
    const t = e.currentTarget
    const before = idea.text.slice(0, t.selectionStart)
    const after = idea.text.slice(t.selectionEnd)
    const parts = [...lines]
    parts[0] = before + parts[0]
    parts[parts.length - 1] = parts[parts.length - 1] + after
    const [first, ...rest] = parts
    const added = toIdeas(rest)
    setIdeas((list) => {
      const i = list.findIndex((x) => x.key === idea.key)
      return [...list.slice(0, i), { ...idea, text: first }, ...added, ...list.slice(i + 1)]
    })
    const last = added.at(-1) ?? idea
    setFocus({ key: last.key, at: (rest.length ? lines.at(-1)! : before + lines[0]).length })
  }

  const onKeyDown = (idea: Idea, e: React.KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.nativeEvent.isComposing) return
    if (e.key === "Enter" && !e.shiftKey) {
      e.preventDefault()
      const t = e.currentTarget
      const before = idea.text.slice(0, t.selectionStart)
      const after = idea.text.slice(t.selectionEnd)
      const next = { key: nextKey++, text: after }
      setIdeas((list) => {
        const i = list.findIndex((x) => x.key === idea.key)
        return [...list.slice(0, i), { ...idea, text: before }, next, ...list.slice(i + 1)]
      })
      setFocus({ key: next.key, at: 0 })
    } else if (e.key === "Backspace" && idea.text === "") {
      e.preventDefault()
      remove(idea.key, true)
    }
  }

  if (ideas.length === 0 && !alwaysOpen) {
    return (
      <button type="button" onClick={add} data-testid="add-idea" className="btn-quiet mt-1 -ml-3 text-[13px]">
        <Plus className="size-3.5" /> Add ideas
      </button>
    )
  }

  return (
    <div className="mt-1" data-testid="renewal-ideas">
      {!alwaysOpen && <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        aria-expanded={open}
        data-testid="toggle-ideas"
        className="-ml-3 inline-flex items-center gap-1 rounded-full px-3 py-1.5 text-[13px] text-soft active:bg-sage-wash"
      >
        {open ? <ChevronDown className="size-3.5" /> : <ChevronRight className="size-3.5" />}
        {count === 1 ? "1 idea" : `${count} ideas`}
      </button>}
      {open && (
        <div className="pb-1">
          {!alwaysOpen && <p className="mb-1.5 text-[13px] text-soft">One comes with it each time, picked at random. Paste a list to add many at once.</p>}
          <ul className="space-y-0.5">
            {ideas.map((idea) => (
              <li key={idea.key} className="flex items-start gap-1" data-testid="idea">
                <span aria-hidden className="mt-[13px] size-1 shrink-0 rounded-full bg-faint" />
                <AutoTextarea
                  ref={(el) => {
                    if (el) fields.current.set(idea.key, el)
                    else fields.current.delete(idea.key)
                  }}
                  value={idea.text}
                  onChange={(text) => set(idea.key, text)}
                  onPaste={(e) => onPaste(idea, e)}
                  onKeyDown={(e) => onKeyDown(idea, e)}
                  minRows={1}
                  enterKeyHint="next"
                  placeholder="An idea"
                  aria-label="Idea"
                  className="writing flex-1 py-1 pl-2 text-[16px] leading-snug"
                />
                <button type="button" aria-label="Remove idea" onClick={() => remove(idea.key)} className="rounded-full p-1.5 text-soft/70 active:bg-sage-wash">
                  <Close className="size-4" />
                </button>
              </li>
            ))}
          </ul>
          <button type="button" onClick={add} data-testid="add-idea" className="btn-quiet mt-1 -ml-3 text-[13px]">
            <Plus className="size-3.5" /> Add an idea
          </button>
        </div>
      )}
    </div>
  )
}
