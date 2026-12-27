import type { ReactNode } from "react"
import { navigate } from "../lib/router"
import type { StateLine } from "../lib/settingsStore"
import { ChevronDown, ChevronRight, ChevronUp, Close, MessageIcon, PauseIcon, RepeatIcon } from "./Icons"

// Settings: a list of questions or renewals, each a quiet row.
export function SettingList({ testId, children }: { testId: string; children: ReactNode[] }) {
  if (children.length === 0) return <div data-testid={testId} />
  return (
    <ul className="group-surface divide-y divide-line" data-testid={testId}>
      {children}
    </ul>
  )
}

const ICONS = { pause: PauseIcon, message: MessageIcon, repeat: RepeatIcon }

// One question or renewal in Settings: its words and at most one line of
// state under them (a short sentence), with a chevron. The whole row opens
// its own page, where every control lives. A paused one rests: its words
// step down to soft. While the list is being reordered, the row is just its
// words, a remove button and up/down.
export function SettingRow({ href, text, placeholder, state, paused, fresh, reordering, first, last, onMove, onRemove, testId }: {
  href: string
  text: string
  placeholder: string
  state: StateLine
  paused: boolean
  fresh?: boolean
  reordering: boolean
  first: boolean
  last: boolean
  onMove: (d: -1 | 1) => void
  onRemove: () => void
  testId: string
}) {
  const words = text.trim()
  const label = words || placeholder

  if (reordering) {
    return (
      <li className="flex items-center gap-1 py-2 pr-2 pl-2" data-testid={testId}>
        <button type="button" aria-label={`Remove ${label}`} onClick={onRemove} className="flex size-11 shrink-0 items-center justify-center rounded-full text-rose active:bg-sage-wash">
          <span className="flex size-[22px] items-center justify-center rounded-full border-[1.5px] border-current"><Close className="size-3" /></span>
        </button>
        <span className={`min-w-0 flex-1 truncate font-serif text-[17px] ${words ? "text-ink" : "text-soft italic"}`}>{label}</span>
        <button type="button" aria-label={`Move ${label} up`} disabled={first} onClick={() => onMove(-1)} className="flex size-11 items-center justify-center rounded-full text-soft disabled:opacity-25 active:bg-sage-wash"><ChevronUp className="size-5" /></button>
        <button type="button" aria-label={`Move ${label} down`} disabled={last} onClick={() => onMove(1)} className="flex size-11 items-center justify-center rounded-full text-soft disabled:opacity-25 active:bg-sage-wash"><ChevronDown className="size-5" /></button>
      </li>
    )
  }

  const Icon = state ? ICONS[state.icon] : null
  return (
    <li data-testid={testId} data-paused={paused || undefined}>
      <a
        href={href}
        onClick={(e) => {
          if (e.metaKey || e.ctrlKey || e.shiftKey) return
          e.preventDefault()
          navigate(href, { state: { from: "settings" } })
        }}
        className="flex items-center gap-3 py-3.5 pr-4 pl-5 active:bg-sage-wash/60"
      >
        <span className="min-w-0 flex-1">
          <span className={`block font-serif text-[17px] leading-snug ${!words ? "text-soft italic" : paused ? "text-soft" : "text-ink"}`} data-testid="setting-text">
            {label}
          </span>
          {state && Icon && (
            <span className={`mt-1 flex items-start gap-1.5 text-[13px] leading-snug ${state.icon === "pause" ? "text-sage" : fresh ? "text-dusk" : "text-soft"}`} data-testid="setting-state">
              <Icon className="mt-px size-3.5 shrink-0" />
              <span>{state.text}</span>
            </span>
          )}
        </span>
        <ChevronRight className="size-4 shrink-0 text-soft" />
      </a>
    </li>
  )
}
