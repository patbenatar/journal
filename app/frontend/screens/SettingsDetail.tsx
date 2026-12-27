import { useEffect, useRef, useState, type ReactNode } from "react"
import { api, type PromptTemplate, type Renewal } from "../lib/api"
import { monthDay, todayIso, weekday } from "../lib/dates"
import { navigate } from "../lib/router"
import { loadSettings, setRenewals, setTemplates, updateRenewal, updateTemplate, useSettings } from "../lib/settingsStore"
import { useAutosave } from "../lib/useAutosave"
import { AutoTextarea } from "../components/AutoTextarea"
import { ChevronLeft, Minus, Plus, Sparkle } from "../components/Icons"
import { PauseField } from "../components/PauseField"
import { RenewalIdeas } from "../components/RenewalIdeas"

// A question's or renewal's own page in Settings: every control for it, in
// the order people reach for them (its words, pause, how often, ideas,
// message), with delete set apart at the bottom. Everything autosaves.

export async function removeTemplate(t: PromptTemplate): Promise<boolean> {
  if (t.body.trim() && !window.confirm("Remove this question from your daily pages?")) return false
  setTemplates((ts) => ts.filter((x) => x.id !== t.id))
  await api.del(`/api/prompt_templates/${t.id}`)
  return true
}

export async function removeRenewal(r: Renewal): Promise<boolean> {
  if (r.name.trim() && !window.confirm(`Remove “${r.name.trim()}” from your renewals?`)) return false
  setRenewals((rs) => rs.filter((x) => x.id !== r.id))
  await api.del(`/api/renewals/${r.id}`)
  return true
}

// Back to the list: the way it came, if it came from there (so the list
// keeps its place), else straight to it.
function back() {
  if ((window.history.state as { from?: string } | null)?.from === "settings") window.history.back()
  else navigate("/settings", { replace: true })
}

export function QuestionDetail({ id }: { id: number }) {
  const { templates } = useSettings()
  useEffect(() => {
    loadSettings().catch(() => {})
  }, [])
  const t = templates?.find((x) => x.id === id)
  if (!templates) return <DetailShell title="" />
  if (!t) return <Gone what="question" />
  return <QuestionPage key={t.id} template={t} />
}

function QuestionPage({ template: t }: { template: PromptTemplate }) {
  const fixed = t.kind === "fixed"
  const ref = useRef<HTMLTextAreaElement>(null)
  useAutosave(`template-${t.id}`, t.body, (v, { keepalive }) =>
    api.patch(`/api/prompt_templates/${t.id}`, { prompt_template: { body: v } }, { keepalive }),
  )
  useEffect(() => {
    if (!t.body) ref.current?.focus()
  }, [])

  return (
    <DetailShell
      title={fixed ? "Question for every day" : <span className="inline-flex items-center gap-2 text-dusk">Fresh question <Sparkle className="size-3" /></span>}
    >
      <div className="group-surface px-5 py-4">
        <AutoTextarea
          ref={ref}
          value={t.body}
          onChange={(body) => updateTemplate(t.id, { body })}
          minRows={1}
          placeholder={fixed ? "For example: What am I grateful for today?" : "For example: noticing how I'm handling stress at work"}
          aria-label={fixed ? "Daily question" : "Fresh question instructions"}
          className="writing w-full text-[20px] leading-snug"
        />
      </div>
      {!fixed && <p className="mt-2 px-1 text-[13px] text-soft">Describe what you'd like it to explore. A new question is written from this each morning.</p>}

      <DetailSection title="Pause">
        <PauseField
          saveKey={`template-${t.id}-pause`}
          initial={t.paused_until}
          save={(v, { keepalive }) => api.patch(`/api/prompt_templates/${t.id}`, { prompt_template: { paused_until: v } }, { keepalive })}
          onChange={(paused_until) => updateTemplate(t.id, { paused_until })}
        />
      </DetailSection>

      {/* Everyday questions can carry more to read; ChatGPT writes fresh ones' own. */}
      {fixed && (
        <DetailSection title="Message" hint="Opens from the question on your day page.">
          <MessageEditor
            saveKey={`template-${t.id}-message`}
            value={t.message}
            onChange={(message) => updateTemplate(t.id, { message })}
            save={(v, { keepalive }) => api.patch(`/api/prompt_templates/${t.id}`, { prompt_template: { message: v } }, { keepalive })}
            placeholder="More to read with this question"
          />
        </DetailSection>
      )}

      <DeleteButton label="Delete this question" onClick={async () => (await removeTemplate(t)) && back()} />
    </DetailShell>
  )
}

export function RenewalDetail({ id }: { id: number }) {
  const { renewals } = useSettings()
  useEffect(() => {
    loadSettings().catch(() => {})
  }, [])
  const r = renewals?.find((x) => x.id === id)
  if (!renewals) return <DetailShell title="" />
  if (!r) return <Gone what="renewal" />
  return <RenewalPage key={r.id} renewal={r} />
}

const MAX_EVERY = 30

function RenewalPage({ renewal: r }: { renewal: Renewal }) {
  const ref = useRef<HTMLTextAreaElement>(null)
  useAutosave(`renewal-${r.id}`, r.name, (v, { keepalive }) =>
    api.patch(`/api/renewals/${r.id}`, { renewal: { name: v } }, { keepalive }),
  )
  useEffect(() => {
    if (!r.name) ref.current?.focus()
  }, [])

  const every = r.every_n_days
  const sometimes = every > 1
  // Remember the last rhythm so switching back and forth keeps it.
  const lastEvery = useRef(sometimes ? every : 3)
  if (sometimes) lastEvery.current = every
  const setEvery = async (n: number) => {
    updateRenewal(r.id, { every_n_days: n })
    const saved = await api.patch<Renewal>(`/api/renewals/${r.id}`, { renewal: { every_n_days: n } })
    updateRenewal(r.id, { every_n_days: saved.every_n_days, upcoming: saved.upcoming })
  }
  const next = r.upcoming[0]

  return (
    <DetailShell title="Renewal">
      <div className="group-surface px-5 py-4">
        <AutoTextarea
          ref={ref}
          value={r.name}
          onChange={(name) => updateRenewal(r.id, { name })}
          minRows={1}
          placeholder="For example: Walk outside"
          aria-label="Renewal"
          className="writing w-full text-[20px] leading-snug"
        />
      </div>

      <DetailSection title="Pause">
        <PauseField
          saveKey={`renewal-${r.id}-pause`}
          initial={r.paused_until}
          save={(v, { keepalive }) => api.patch(`/api/renewals/${r.id}`, { renewal: { paused_until: v } }, { keepalive })}
          onChange={(paused_until) => updateRenewal(r.id, { paused_until })}
        />
      </DetailSection>

      <DetailSection title="How often">
        <div className="inline-flex rounded-full bg-base p-0.5 text-[14px]" role="radiogroup" aria-label="How often">
          {([[false, "Every day"], [true, "Now and then"]] as const).map(([value, label]) => (
            <button
              key={label}
              type="button"
              role="radio"
              aria-checked={sometimes === value}
              onClick={() => sometimes !== value && setEvery(value ? lastEvery.current : 1)}
              className={`rounded-full px-4 py-2 ${sometimes === value ? "bg-surface text-ink shadow-sm" : "text-soft"}`}
            >
              {label}
            </button>
          ))}
        </div>
        {sometimes && (
          <>
            <div className="mt-3 flex items-center gap-1 text-[15px] text-soft">
              <span>Once every</span>
              <button type="button" aria-label="Fewer days" disabled={every <= 2} onClick={() => setEvery(every - 1)} className="rounded-full p-2 text-sage disabled:opacity-30 active:bg-sage-wash"><Minus /></button>
              <span className="min-w-5 text-center text-[16px] text-ink tabular-nums" data-testid="every-n-days">{every}</span>
              <button type="button" aria-label="More days" disabled={every >= MAX_EVERY} onClick={() => setEvery(every + 1)} className="rounded-full p-2 text-sage disabled:opacity-30 active:bg-sage-wash"><Plus className="size-4" /></button>
              <span>days</span>
            </div>
            {next && (
              <p className="mt-1 text-[13px] text-soft" data-testid="renewal-next">
                {next === todayIso() ? "Due today." : `Next on ${weekday(next)}, ${monthDay(next)}.`}
              </p>
            )}
          </>
        )}
      </DetailSection>

      <DetailSection title="Ideas" hint="One comes with it each time it lands on your page, picked at random. Paste a list to add many at once.">
        <RenewalIdeas renewalId={r.id} initial={r.inspirations} alwaysOpen onChange={(inspirations) => updateRenewal(r.id, { inspirations })} />
      </DetailSection>

      <DetailSection title="Message" hint="Opens from the renewal on your day page.">
        <MessageEditor
          saveKey={`renewal-${r.id}-message`}
          value={r.message}
          onChange={(message) => updateRenewal(r.id, { message })}
          save={(v, { keepalive }) => api.patch(`/api/renewals/${r.id}`, { renewal: { message: v } }, { keepalive })}
          placeholder="Words to read when it comes up"
        />
      </DetailSection>

      <DeleteButton label="Delete this renewal" onClick={async () => (await removeRenewal(r)) && back()} />
    </DetailShell>
  )
}

function DetailShell({ title, children }: { title: ReactNode; children?: ReactNode }) {
  return (
    <div className="relative">
      <div className="app-shell app-gutter relative pb-40">
        <header className="safe-top">
          <div className="flex min-h-11 items-center pt-4">
            <button type="button" onClick={back} data-testid="settings-back" className="-ml-2 inline-flex items-center gap-0.5 rounded-full py-2 pr-3 pl-1 text-[15px] text-sage active:bg-sage-wash">
              <ChevronLeft className="size-5" /> Settings
            </button>
          </div>
          <p className="mt-3 mb-3 px-1 text-[14px] text-soft" data-testid="setting-kind">{title}</p>
        </header>
        {children}
      </div>
    </div>
  )
}

function DetailSection({ title, hint, children }: { title: string; hint?: string; children: ReactNode }) {
  return (
    <section className="mt-8" data-testid={`setting-${title.toLowerCase().replace(/\s+/g, "-")}`}>
      <h2 className="px-1 text-[15px] font-normal text-ink">{title}</h2>
      {hint && <p className="mt-0.5 px-1 text-[13px] leading-relaxed text-soft">{hint}</p>}
      <div className="group-surface mt-2.5 px-5 py-3.5">{children}</div>
    </section>
  )
}

// A message (Markdown) to read from the day page.
function MessageEditor({ saveKey, value, onChange, save, placeholder }: {
  saveKey: string
  value: string
  onChange: (v: string) => void
  save: (v: string, opts: { keepalive: boolean }) => Promise<unknown>
  placeholder: string
}) {
  const [text, setText] = useState(value)
  useAutosave(saveKey, text, save)
  return (
    <>
      <AutoTextarea
        value={text}
        onChange={(v) => {
          setText(v)
          onChange(v)
        }}
        minRows={3}
        placeholder={placeholder}
        aria-label="Message"
        data-testid="message"
        className="writing w-full text-[16px] leading-relaxed"
      />
      <p className="mt-1 text-[12px] text-soft">Markdown works: # headings, - lists, **bold**, &gt; quotes.</p>
    </>
  )
}

function DeleteButton({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <div className="mt-12">
      <button type="button" onClick={onClick} data-testid="delete-setting" className="group-surface block w-full px-5 py-3.5 text-left text-[15px] text-rose active:bg-sage-wash">
        {label}
      </button>
    </div>
  )
}

function Gone({ what }: { what: string }) {
  return (
    <DetailShell title="">
      <p className="mt-6 px-1 font-serif text-[20px] text-ink">This {what} isn't here any more.</p>
      <p className="mt-2 px-1 text-[15px] text-soft">It may have been removed on another device.</p>
    </DetailShell>
  )
}
