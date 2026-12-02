import { useEffect, useRef, useState } from "react"
import { api, type Me, type PromptTemplate } from "../lib/api"
import { useAutosave } from "../lib/useAutosave"
import { AutoTextarea } from "../components/AutoTextarea"
import { ChevronDown, ChevronUp, Plus, Sparkle, Trash } from "../components/Icons"
import { ScreenHeader } from "../components/ScreenHeader"

const CHATGPT_ASK =
  "For my journaling app: summarize what you know about what I've been dealing with lately — themes from therapy, stresses, goals, relationships, and what I'm working on. Write it as notes in the second person, under 300 words."

export function SettingsScreen({ me, onMeChange }: { me: Me; onMeChange: (me: Me) => void }) {
  const [templates, setTemplates] = useState<PromptTemplate[] | null>(null)
  const [focusId, setFocusId] = useState<number | null>(null)

  useEffect(() => {
    api.get<{ prompt_templates: PromptTemplate[] }>("/api/prompt_templates").then((r) => setTemplates(r.prompt_templates))
  }, [])

  const add = async (kind: PromptTemplate["kind"]) => {
    const t = await api.post<PromptTemplate>("/api/prompt_templates", { prompt_template: { kind, body: "" } })
    setTemplates((ts) => [...(ts ?? []), t])
    setFocusId(t.id)
  }

  const remove = async (t: PromptTemplate) => {
    if (t.body.trim() && !window.confirm("Remove this prompt from your daily pages?")) return
    setTemplates((ts) => ts!.filter((x) => x.id !== t.id))
    await api.del(`/api/prompt_templates/${t.id}`)
  }

  const move = async (t: PromptTemplate, delta: -1 | 1) => {
    const ofKind = templates!.filter((x) => x.kind === t.kind)
    const i = ofKind.findIndex((x) => x.id === t.id)
    const j = i + delta
    if (j < 0 || j >= ofKind.length) return
    ;[ofKind[i], ofKind[j]] = [ofKind[j], ofKind[i]]
    const others = templates!.filter((x) => x.kind !== t.kind)
    setTemplates([...others, ...ofKind])
    await api.post("/api/prompt_templates/reorder", { ids: ofKind.map((x) => x.id) })
  }

  const setBody = (id: number, body: string) =>
    setTemplates((ts) => ts!.map((x) => (x.id === id ? { ...x, body } : x)))

  const section = (kind: PromptTemplate["kind"]) =>
    (templates ?? []).filter((t) => t.kind === kind)

  return (
    <div className="app-shell app-gutter pb-32">
      <ScreenHeader eyebrow={<span>Journal</span>} title="Settings" />

      <Section
        title="Every day"
        hint="These prompts appear on every page, word for word."
      >
        <TemplateList
          items={section("fixed")}
          placeholder="e.g. What am I grateful for today?"
          focusId={focusId}
          onBody={setBody}
          onMove={move}
          onRemove={remove}
          testId="fixed-templates"
        />
        <AddRow label="Add a daily prompt" onClick={() => add("fixed")} testId="add-fixed" />
      </Section>

      <Section
        title={<span className="inline-flex items-center gap-1.5">Fresh each day <Sparkle className="size-3.5 text-ai" /></span>}
        hint="Each day, a new prompt is written for each of these. Describe what you'd like it to be about."
      >
        <TemplateList
          items={section("random")}
          placeholder="e.g. Something that helps me notice how I'm handling stress at work"
          focusId={focusId}
          onBody={setBody}
          onMove={move}
          onRemove={remove}
          testId="random-templates"
        />
        <AddRow label="Add a fresh prompt" onClick={() => add("random")} testId="add-random" />
        {!me.ai_configured && (
          <p className="mt-2 px-1 text-xs text-warn">AI isn't set up on the server yet, so fresh prompts come from a built-in list.</p>
        )}
      </Section>

      <p className="mt-3 px-1 text-xs text-muted">
        Changes apply to new pages. Today's page keeps its prompts — use “Add a prompt” there for extras.
      </p>

      <AboutYou me={me} onMeChange={onMeChange} />

      <Section title="Account">
        <div className="card divide-y divide-line">
          <div className="px-4 py-3 text-[15px]">
            <div className="text-xs text-muted">Signed in as</div>
            <div className="truncate">{me.email}</div>
          </div>
          <a href="/users/edit" className="block px-4 py-3 text-[15px] text-accent">Change email or password</a>
          <button
            type="button"
            className="block w-full px-4 py-3 text-left text-[15px] text-red-600 dark:text-red-400"
            onClick={async () => {
              await fetch("/users/sign_out", {
                method: "DELETE",
                credentials: "same-origin",
                headers: { "X-CSRF-Token": me.csrf_token },
              })
              window.location.href = "/users/sign_in"
            }}
          >
            Sign out
          </button>
        </div>
      </Section>
    </div>
  )
}

function AboutYou({ me, onMeChange }: { me: Me; onMeChange: (me: Me) => void }) {
  const [context, setContext] = useState(me.personal_context)
  const [copied, setCopied] = useState(false)
  useAutosave("personal-context", context, async (v, { keepalive }) => {
    const updated = await api.patch<Me>("/api/me", { user: { personal_context: v } }, { keepalive })
    onMeChange({ ...updated, personal_context: v })
  })

  const toggleRecent = async (value: boolean) => {
    onMeChange({ ...me, use_recent_entries_for_prompts: value })
    const updated = await api.patch<Me>("/api/me", { user: { use_recent_entries_for_prompts: value } })
    onMeChange({ ...updated, personal_context: context })
  }

  const copyAsk = async () => {
    try {
      await navigator.clipboard.writeText(CHATGPT_ASK)
      setCopied(true)
      window.setTimeout(() => setCopied(false), 2000)
    } catch {
      /* clipboard unavailable */
    }
  }

  return (
    <Section
      title="About you"
      hint="Private context that shapes your fresh prompts: what you're working through, what you want to focus on."
    >
      <div className="card px-4 py-3">
        <AutoTextarea
          value={context}
          onChange={setContext}
          minRows={5}
          placeholder="e.g. I'm working on boundaries with my manager, sleeping badly, and trying to be more present with my kids."
          aria-label="About you"
          data-testid="personal-context"
          className="writing text-[16px]"
        />
      </div>
      <div className="mt-2 rounded-2xl bg-ai-soft px-4 py-3 text-[13px] leading-relaxed text-ink">
        <p className="font-semibold">Bring over what ChatGPT knows</p>
        <p className="mt-1 text-muted">Ask ChatGPT this, then paste its answer above. Refresh it every week or two.</p>
        <p className="mt-2 font-serif italic">“{CHATGPT_ASK}”</p>
        <button type="button" onClick={copyAsk} className="btn-quiet -ml-3 mt-1 text-ai">{copied ? "Copied" : "Copy question"}</button>
      </div>
      <label className="card mt-2 flex items-center justify-between gap-4 px-4 py-3">
        <span className="text-[15px]">
          Use my recent pages too
          <span className="block text-xs text-muted">Your last two weeks of writing is sent along when prompts are written.</span>
        </span>
        <input
          type="checkbox"
          role="switch"
          checked={me.use_recent_entries_for_prompts}
          onChange={(e) => toggleRecent(e.target.checked)}
          className="peer sr-only"
          data-testid="use-recent"
        />
        <span aria-hidden className="relative h-7 w-12 shrink-0 rounded-full bg-line transition peer-checked:bg-ok after:absolute after:top-0.5 after:left-0.5 after:size-6 after:rounded-full after:bg-white after:shadow after:transition peer-checked:after:translate-x-5" />
      </label>
    </Section>
  )
}

function Section({ title, hint, children }: { title: React.ReactNode; hint?: string; children: React.ReactNode }) {
  return (
    <section className="mt-6">
      <h2 className="px-1 text-xs font-semibold tracking-wider text-muted uppercase">{title}</h2>
      {hint && <p className="mt-1 mb-2 px-1 text-[13px] text-muted">{hint}</p>}
      {!hint && <div className="mb-2" />}
      {children}
    </section>
  )
}

function TemplateList(props: {
  items: PromptTemplate[]
  placeholder: string
  focusId: number | null
  onBody: (id: number, body: string) => void
  onMove: (t: PromptTemplate, d: -1 | 1) => void
  onRemove: (t: PromptTemplate) => void
  testId: string
}) {
  if (props.items.length === 0) return <div data-testid={props.testId} />
  return (
    <ul className="card divide-y divide-line" data-testid={props.testId}>
      {props.items.map((t, i) => (
        <TemplateRow
          key={t.id}
          template={t}
          first={i === 0}
          last={i === props.items.length - 1}
          {...props}
        />
      ))}
    </ul>
  )
}

function TemplateRow({ template, first, last, placeholder, focusId, onBody, onMove, onRemove }: {
  template: PromptTemplate
  first: boolean
  last: boolean
  placeholder: string
  focusId: number | null
  onBody: (id: number, body: string) => void
  onMove: (t: PromptTemplate, d: -1 | 1) => void
  onRemove: (t: PromptTemplate) => void
}) {
  const ref = useRef<HTMLTextAreaElement>(null)
  useAutosave(`template-${template.id}`, template.body, (v, { keepalive }) =>
    api.patch(`/api/prompt_templates/${template.id}`, { prompt_template: { body: v } }, { keepalive }),
  )
  useEffect(() => {
    if (focusId === template.id) ref.current?.focus()
  }, [focusId, template.id])

  return (
    <li className="flex items-start gap-1 py-2.5 pr-1.5 pl-4" data-testid="template-row">
      <AutoTextarea
        ref={ref}
        value={template.body}
        onChange={(v) => onBody(template.id, v)}
        minRows={1}
        placeholder={placeholder}
        aria-label={template.kind === "fixed" ? "Daily prompt" : "Fresh prompt instructions"}
        className="writing flex-1 py-1 text-[16px] leading-snug"
      />
      <div className="flex shrink-0 items-center text-faint">
        <button type="button" aria-label="Move up" disabled={first} onClick={() => onMove(template, -1)} className="rounded-full p-1.5 disabled:opacity-30 active:bg-line/60"><ChevronUp /></button>
        <button type="button" aria-label="Move down" disabled={last} onClick={() => onMove(template, 1)} className="rounded-full p-1.5 disabled:opacity-30 active:bg-line/60"><ChevronDown /></button>
        <button type="button" aria-label="Remove" onClick={() => onRemove(template)} className="rounded-full p-1.5 active:bg-line/60"><Trash /></button>
      </div>
    </li>
  )
}

function AddRow({ label, onClick, testId }: { label: string; onClick: () => void; testId: string }) {
  return (
    <button type="button" onClick={onClick} data-testid={testId} className="btn-quiet mt-1.5 text-accent">
      <Plus className="size-4" /> {label}
    </button>
  )
}
