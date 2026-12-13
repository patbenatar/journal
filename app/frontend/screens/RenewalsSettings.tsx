import { useEffect, useRef, useState } from "react"
import { api, type Renewal } from "../lib/api"
import { parseIso, todayIso } from "../lib/dates"
import { useAutosave } from "../lib/useAutosave"
import { AutoTextarea } from "../components/AutoTextarea"
import { RenewalIdeas } from "../components/RenewalIdeas"
import { ChevronDown, ChevronRight, ChevronUp, Minus, Plus, Trash } from "../components/Icons"

// Settings → Renewals: small things to do for yourself, every day or now and
// then (once in every few days, on a day picked for you). Today's page
// follows these right away; past pages keep what they had.
export function RenewalsSettings({ Section }: { Section: (p: { title: React.ReactNode; hint?: string; children: React.ReactNode }) => React.ReactNode }) {
  const [renewals, setRenewals] = useState<Renewal[] | null>(null)
  const [focusId, setFocusId] = useState<number | null>(null)

  useEffect(() => {
    api.get<{ renewals: Renewal[] }>("/api/renewals").then((r) => setRenewals(r.renewals))
  }, [])

  const replace = (r: Renewal) => setRenewals((rs) => rs!.map((x) => (x.id === r.id ? { ...r, name: x.name } : x)))

  const add = async () => {
    const r = await api.post<Renewal>("/api/renewals", { renewal: { name: "" } })
    setRenewals((rs) => [...(rs ?? []), r])
    setFocusId(r.id)
  }

  const remove = async (r: Renewal) => {
    if (r.name.trim() && !window.confirm(`Remove “${r.name.trim()}” from your renewals?`)) return
    setRenewals((rs) => rs!.filter((x) => x.id !== r.id))
    await api.del(`/api/renewals/${r.id}`)
  }

  const move = async (r: Renewal, delta: -1 | 1) => {
    const list = [...renewals!]
    const i = list.findIndex((x) => x.id === r.id)
    const j = i + delta
    if (j < 0 || j >= list.length) return
    ;[list[i], list[j]] = [list[j], list[i]]
    setRenewals(list)
    await api.post("/api/renewals/reorder", { ids: list.map((x) => x.id) })
  }

  const setEvery = async (r: Renewal, every: number) => {
    setRenewals((rs) => rs!.map((x) => (x.id === r.id ? { ...x, every_n_days: every } : x)))
    replace(await api.patch<Renewal>(`/api/renewals/${r.id}`, { renewal: { every_n_days: every } }))
  }

  const list = renewals ?? []
  return (
    <Section title="Renewals" hint="Small things you do for yourself. Tick them off at the top of each day's page.">
      {list.length > 0 && (
        <ul className="group-surface divide-y divide-line" data-testid="renewal-settings">
          {list.map((r, i) => (
            <RenewalRow
              key={r.id}
              renewal={r}
              first={i === 0}
              last={i === list.length - 1}
              focus={focusId === r.id}
              onName={(name) => setRenewals((rs) => rs!.map((x) => (x.id === r.id ? { ...x, name } : x)))}
              onEvery={(n) => setEvery(r, n)}
              onMove={(d) => move(r, d)}
              onRemove={() => remove(r)}
            />
          ))}
        </ul>
      )}
      <button type="button" onClick={add} data-testid="add-renewal" className="btn-quiet mt-2 -ml-1">
        <Plus className="size-4" /> Add a renewal
      </button>
    </Section>
  )
}

const MAX_EVERY = 30

function RenewalRow({ renewal, first, last, focus, onName, onEvery, onMove, onRemove }: {
  renewal: Renewal
  first: boolean
  last: boolean
  focus: boolean
  onName: (name: string) => void
  onEvery: (n: number) => void
  onMove: (d: -1 | 1) => void
  onRemove: () => void
}) {
  const ref = useRef<HTMLTextAreaElement>(null)
  useAutosave(`renewal-${renewal.id}`, renewal.name, (v, { keepalive }) =>
    api.patch(`/api/renewals/${renewal.id}`, { renewal: { name: v } }, { keepalive }),
  )
  useEffect(() => {
    if (focus) ref.current?.focus()
  }, [focus])

  const every = renewal.every_n_days
  const sometimes = every > 1
  // Remember the last rhythm so switching back and forth keeps it.
  const lastEvery = useRef(sometimes ? every : 3)
  if (sometimes) lastEvery.current = every
  const next = renewal.upcoming[0]

  return (
    <li className="py-3 pr-2 pl-5" data-testid="renewal-setting">
      <div className="flex items-start gap-1">
        <AutoTextarea
          ref={ref}
          value={renewal.name}
          onChange={onName}
          minRows={1}
          placeholder="For example: Walk outside"
          aria-label="Renewal"
          className="writing flex-1 py-1 text-[17px] leading-snug"
        />
        <div className="flex shrink-0 items-center text-soft/70">
          <button type="button" aria-label="Move up" disabled={first} onClick={() => onMove(-1)} className="rounded-full p-1.5 disabled:opacity-25 active:bg-sage-wash"><ChevronUp /></button>
          <button type="button" aria-label="Move down" disabled={last} onClick={() => onMove(1)} className="rounded-full p-1.5 disabled:opacity-25 active:bg-sage-wash"><ChevronDown /></button>
          <button type="button" aria-label="Remove" onClick={onRemove} className="rounded-full p-1.5 active:bg-sage-wash"><Trash /></button>
        </div>
      </div>
      <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-2 pr-3">
        <div className="inline-flex rounded-full bg-base p-0.5 text-[13px]" role="radiogroup" aria-label="How often">
          {([[false, "Every day"], [true, "Now and then"]] as const).map(([value, label]) => (
            <button
              key={label}
              type="button"
              role="radio"
              aria-checked={sometimes === value}
              onClick={() => sometimes !== value && onEvery(value ? lastEvery.current : 1)}
              className={`rounded-full px-3 py-1.5 ${sometimes === value ? "bg-surface text-ink shadow-sm" : "text-soft"}`}
            >
              {label}
            </button>
          ))}
        </div>
        {sometimes && (
          <div className="flex items-center gap-1 text-[13px] text-soft">
            <span>Once every</span>
            <button type="button" aria-label="Fewer days" disabled={every <= 2} onClick={() => onEvery(every - 1)} className="rounded-full p-1.5 text-sage disabled:opacity-30 active:bg-sage-wash"><Minus /></button>
            <span className="min-w-5 text-center text-[15px] text-ink tabular-nums" data-testid="every-n-days">{every}</span>
            <button type="button" aria-label="More days" disabled={every >= MAX_EVERY} onClick={() => onEvery(every + 1)} className="rounded-full p-1.5 text-sage disabled:opacity-30 active:bg-sage-wash"><Plus className="size-4" /></button>
            <span>days</span>
          </div>
        )}
      </div>
      {sometimes && next && (
        <p className="mt-1.5 text-[13px] text-soft" data-testid="renewal-next">
          {next === todayIso() ? "Due today" : `Next on ${parseIso(next).toLocaleDateString(undefined, { weekday: "long", month: "long", day: "numeric" })}`}
        </p>
      )}
      <RenewalIdeas renewalId={renewal.id} initial={renewal.inspirations} />
      <RenewalMessage renewalId={renewal.id} initial={renewal.message} />
    </li>
  )
}

// A renewal's message: longer words to read (Markdown), opened from the
// renewal on the day page.
function RenewalMessage({ renewalId, initial }: { renewalId: number; initial: string }) {
  const [message, setMessage] = useState(initial)
  const [open, setOpen] = useState(false)
  const ref = useRef<HTMLTextAreaElement>(null)
  useAutosave(`renewal-${renewalId}-message`, message, (v, { keepalive }) =>
    api.patch(`/api/renewals/${renewalId}`, { renewal: { message: v } }, { keepalive }),
  )
  useEffect(() => {
    if (open && !message) ref.current?.focus()
  }, [open])

  if (!open && !message.trim()) {
    return (
      <button type="button" onClick={() => setOpen(true)} data-testid="add-message" className="btn-quiet mt-0.5 -ml-3 text-[13px]">
        <Plus className="size-3.5" /> Add a message
      </button>
    )
  }

  return (
    <div className="mt-0.5" data-testid="renewal-message-setting">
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
          <p className="mb-1.5 text-[13px] text-soft">Opens from the renewal on your day page. Markdown works: # headings, - lists, **bold**, &gt; quotes.</p>
          <AutoTextarea
            ref={ref}
            value={message}
            onChange={setMessage}
            minRows={4}
            placeholder="Words to read when it comes up"
            aria-label="Message"
            className="writing rounded-xl bg-base px-3 py-2 text-[16px] leading-relaxed"
          />
        </div>
      )}
    </div>
  )
}
