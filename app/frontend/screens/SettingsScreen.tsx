import { useEffect, useRef, useState } from "react"
import { api, type Connection, type Me, type PromptTemplate } from "../lib/api"
import { useAutosave } from "../lib/useAutosave"
import { AutoTextarea } from "../components/AutoTextarea"
import { ChevronDown, ChevronUp, Plus, Sparkle, Trash } from "../components/Icons"
import { ScreenHeader } from "../components/ScreenHeader"
import { MessageField } from "../components/MessageField"
import { PauseField } from "../components/PauseField"
import { RenewalsSettings } from "./RenewalsSettings"

const SCHEDULED_TASK =
  "Every morning, use my Journal app: call get_todays_questions, then write one fresh journaling question for each open slot, following that slot's instructions and drawing on what you know about me and what I've been working through lately. Don't repeat recent questions. Save them with submit_todays_questions, then reply with one word: Done."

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
    <div className="relative">
      <div className="app-shell app-gutter relative pb-40">
      <ScreenHeader kicker="Make it yours" title="Settings" />

      <Section
        first
        title="Questions for every day"
        hint="These appear on every page, just as you write them."
      >
        <TemplateList
          items={section("fixed")}
          placeholder="For example: What am I grateful for today?"
          focusId={focusId}
          onBody={setBody}
          onMove={move}
          onRemove={remove}
          testId="fixed-templates"
        />
        <AddRow label="Add a question" onClick={() => add("fixed")} testId="add-fixed" />
      </Section>

      <Section
        title={<span className="inline-flex items-center gap-2">Fresh questions <Sparkle className="size-3 text-dusk" /></span>}
        hint="Each morning, a new question is written for each of these. Describe what you'd like it to explore."
      >
        <TemplateList
          items={section("random")}
          placeholder="For example: noticing how I'm handling stress at work"
          focusId={focusId}
          onBody={setBody}
          onMove={move}
          onRemove={remove}
          testId="random-templates"
        />
        <AddRow label="Add a fresh question" onClick={() => add("random")} testId="add-random" />
        {!me.ai_configured && (
          <p className="mt-2 px-1 text-[13px] text-soft">Fresh questions are coming from a built-in list until AI is set up on the server.</p>
        )}
      </Section>

      <p className="mt-4 px-1 text-[13px] leading-relaxed text-soft">
        Changes start with your next new page. To add something to today, use “Add your own question” on today's page.
      </p>

      <RenewalsSettings Section={Section} />

      <QuestionWriter me={me} onMeChange={onMeChange} />

      <AboutYou me={me} onMeChange={onMeChange} />

      <Section title="Account">
        <div className="group-surface divide-y divide-line">
          <div className="px-5 py-4 text-[15px]">
            <div className="text-[13px] text-soft">Signed in as</div>
            <div className="truncate">{me.email}</div>
          </div>
          <a href="/users/edit" className="block px-5 py-4 text-[15px] text-sage">Change email or password</a>
          <button
            type="button"
            className="block w-full px-5 py-4 text-left text-[15px] text-rose"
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
    </div>
  )
}

function hourLabel(h: number) {
  return `${h % 12 || 12}${h < 12 ? "am" : "pm"}`
}

function useCopy() {
  const [copied, setCopied] = useState<string | null>(null)
  const copy = async (key: string, text: string) => {
    try {
      await navigator.clipboard.writeText(text)
      setCopied(key)
      window.setTimeout(() => setCopied(null), 2000)
    } catch {
      /* clipboard unavailable */
    }
  }
  return { copied, copy }
}

function QuestionWriter({ me, onMeChange }: { me: Me; onMeChange: (me: Me) => void }) {
  const deadline = hourLabel(me.chatgpt_deadline_hour)
  const choose = async (source: Me["fresh_question_source"]) => {
    if (source === me.fresh_question_source) return
    onMeChange({ ...me, fresh_question_source: source })
    const updated = await api.patch<Me>("/api/me", { user: { fresh_question_source: source } })
    onMeChange({ ...updated, personal_context: me.personal_context })
  }
  const options: { value: Me["fresh_question_source"]; label: string; hint: string }[] = [
    { value: "app", label: "This app", hint: "Written as soon as your page opens." },
    { value: "chatgpt", label: "Your ChatGPT", hint: `Written each morning by a ChatGPT scheduled task, using what it remembers about you. If nothing arrives by ${deadline}, this app writes them.` },
  ]

  return (
    <Section title="Who writes fresh questions" hint="ChatGPT can write them using what it already knows about you.">
      <div className="group-surface divide-y divide-line" role="radiogroup" aria-label="Who writes fresh questions" data-testid="question-writer">
        {options.map((o) => (
          <label key={o.value} className="flex cursor-pointer items-start gap-4 px-5 py-4">
            <input
              type="radio"
              name="fresh_question_source"
              value={o.value}
              checked={me.fresh_question_source === o.value}
              onChange={() => choose(o.value)}
              className="mt-1 size-4 shrink-0 accent-[var(--sage)]"
            />
            <span className="text-[15px]">
              {o.label}
              <span className="mt-0.5 block text-[13px] leading-relaxed text-soft">{o.hint}</span>
            </span>
          </label>
        ))}
      </div>
      {me.fresh_question_source === "chatgpt" && <ChatgptSetup me={me} onMeChange={onMeChange} deadline={deadline} />}
    </Section>
  )
}

function ChatgptSetup({ me, onMeChange, deadline }: { me: Me; onMeChange: (me: Me) => void; deadline: string }) {
  const { copied, copy } = useCopy()
  const disconnect = async (c: Connection) => {
    if (!window.confirm(`Disconnect ${c.name}? It won't be able to write your questions until you connect it again.`)) return
    onMeChange({ ...me, connections: me.connections.filter((x) => x.id !== c.id) })
    await api.del(`/api/connections/${c.id}`)
  }
  const lastUsed = (c: Connection) =>
    c.last_used_at
      ? `Last used ${new Date(c.last_used_at).toLocaleString(undefined, { weekday: "long", hour: "numeric", minute: "2-digit" })}`
      : "Connected, not used yet"

  return (
    <div className="mt-3 space-y-3">
      {me.connections.length > 0 ? (
        <ul className="group-surface divide-y divide-line" data-testid="connections">
          {me.connections.map((c) => (
            <li key={c.id} className="flex items-center justify-between gap-4 px-5 py-4">
              <span className="min-w-0 text-[15px]">
                {c.name}
                <span className="mt-0.5 block text-[13px] text-soft">{lastUsed(c)}</span>
              </span>
              <button type="button" onClick={() => disconnect(c)} className="btn-quiet -mr-2 shrink-0 text-rose active:bg-rose/10">Disconnect</button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="px-1 text-[14px] text-soft" data-testid="not-connected">ChatGPT isn't connected yet.</p>
      )}

      <div className="rounded-[22px] bg-dusk-wash px-5 py-4 text-[14px] leading-relaxed text-ink" data-testid="chatgpt-setup">
        <p className="font-normal">Set up ChatGPT</p>
        <ol className="mt-2 list-decimal space-y-3 pl-5 text-soft marker:text-dusk">
          <li>In ChatGPT on the web, open Settings › Apps › Advanced settings and turn on developer mode.</li>
          <li>
            Choose Create app, name it Journal, use this address, and pick OAuth for authentication.
            <span className="mt-1.5 block font-normal break-all text-ink" data-testid="mcp-url">{me.mcp_url}</span>
            <button type="button" onClick={() => copy("url", me.mcp_url)} className="btn-quiet -ml-3 text-dusk active:bg-dusk/10">{copied === "url" ? "Copied" : "Copy address"}</button>
          </li>
          <li>Sign in to your journal when ChatGPT asks, and choose Allow.</li>
          <li>
            Create a scheduled task that runs every morning before {deadline}, with this message:
            <span className="mt-1.5 block font-serif text-ink italic">“{SCHEDULED_TASK}”</span>
            <button type="button" onClick={() => copy("task", SCHEDULED_TASK)} className="btn-quiet -ml-3 text-dusk active:bg-dusk/10">{copied === "task" ? "Copied" : "Copy message"}</button>
          </li>
        </ol>
      </div>
    </div>
  )
}

function AboutYou({ me, onMeChange }: { me: Me; onMeChange: (me: Me) => void }) {
  const [context, setContext] = useState(me.personal_context)
  const { copied, copy } = useCopy()
  useAutosave("personal-context", context, async (v, { keepalive }) => {
    const updated = await api.patch<Me>("/api/me", { user: { personal_context: v } }, { keepalive })
    onMeChange({ ...updated, personal_context: v })
  })

  const toggleRecent = async (value: boolean) => {
    onMeChange({ ...me, use_recent_entries_for_prompts: value })
    const updated = await api.patch<Me>("/api/me", { user: { use_recent_entries_for_prompts: value } })
    onMeChange({ ...updated, personal_context: context })
  }

  return (
    <Section
      title="About you"
      hint="A private note about what you're working through. It shapes your fresh questions and is never shown anywhere else."
    >
      <div className="group-surface px-5 py-4">
        <AutoTextarea
          value={context}
          onChange={setContext}
          minRows={5}
          placeholder="e.g. I'm working on boundaries with my manager, sleeping badly, and trying to be more present with my kids."
          aria-label="About you"
          data-testid="personal-context"
          className="writing text-[17px]"
        />
      </div>
      <div className="mt-3 rounded-[22px] bg-dusk-wash px-5 py-4 text-[14px] leading-relaxed text-ink">
        <p className="font-normal">Bring over what ChatGPT knows</p>
        <p className="mt-1 text-soft">Ask ChatGPT this, then paste its answer above. Refresh it every week or two.</p>
        <p className="mt-3 font-serif italic">“{CHATGPT_ASK}”</p>
        <button type="button" onClick={() => copy("ask", CHATGPT_ASK)} className="btn-quiet mt-1 -ml-3 text-dusk active:bg-dusk/10">{copied === "ask" ? "Copied" : "Copy question"}</button>
      </div>
      <label className="group-surface mt-3 flex items-center justify-between gap-4 px-5 py-4">
        <span className="text-[15px]">
          Use my recent pages too
          <span className="mt-0.5 block text-[13px] text-soft">Your last two weeks of writing helps shape new questions.</span>
        </span>
        <input
          type="checkbox"
          role="switch"
          checked={me.use_recent_entries_for_prompts}
          onChange={(e) => toggleRecent(e.target.checked)}
          className="peer sr-only"
          data-testid="use-recent"
        />
        <span aria-hidden className="relative h-7 w-12 shrink-0 rounded-full bg-line transition peer-checked:bg-sage after:absolute after:top-0.5 after:left-0.5 after:size-6 after:rounded-full after:bg-white after:shadow after:transition peer-checked:after:translate-x-5" />
      </label>
    </Section>
  )
}

function Section({ title, hint, first, children }: { title: React.ReactNode; hint?: string; first?: boolean; children: React.ReactNode }) {
  return (
    <section className={first ? "" : "mt-14"}>
      <h2 className="px-1 font-serif text-[21px] font-normal text-ink">{title}</h2>
      {hint && <p className="mt-1.5 mb-4 px-1 text-[14px] leading-relaxed text-soft">{hint}</p>}
      {!hint && <div className="mb-4" />}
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
    <ul className="group-surface divide-y divide-line" data-testid={props.testId}>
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
    <li className="flex items-start gap-1 py-3 pr-2 pl-5" data-testid="template-row">
      <div className="min-w-0 flex-1">
        <AutoTextarea
          ref={ref}
          value={template.body}
          onChange={(v) => onBody(template.id, v)}
          minRows={1}
          placeholder={placeholder}
          aria-label={template.kind === "fixed" ? "Daily prompt" : "Fresh prompt instructions"}
          className="writing w-full py-1 text-[17px] leading-snug"
        />
        {/* Everyday questions can carry more to read; ChatGPT writes fresh ones' own. */}
        {template.kind === "fixed" && (
          <MessageField
            saveKey={`template-${template.id}-message`}
            initial={template.message}
            save={(v, { keepalive }) => api.patch(`/api/prompt_templates/${template.id}`, { prompt_template: { message: v } }, { keepalive })}
            hint="Opens from the question on your day page."
            placeholder="More to read with this question"
            className="mt-0.5"
          />
        )}
        <PauseField
          saveKey={`template-${template.id}-pause`}
          initial={template.paused_until}
          save={(v, { keepalive }) => api.patch(`/api/prompt_templates/${template.id}`, { prompt_template: { paused_until: v } }, { keepalive })}
          what="question"
        />
      </div>
      <div className="flex shrink-0 items-center text-soft/70">
        <button type="button" aria-label="Move up" disabled={first} onClick={() => onMove(template, -1)} className="rounded-full p-1.5 disabled:opacity-25 active:bg-sage-wash"><ChevronUp /></button>
        <button type="button" aria-label="Move down" disabled={last} onClick={() => onMove(template, 1)} className="rounded-full p-1.5 disabled:opacity-25 active:bg-sage-wash"><ChevronDown /></button>
        <button type="button" aria-label="Remove" onClick={() => onRemove(template)} className="rounded-full p-1.5 active:bg-sage-wash"><Trash /></button>
      </div>
    </li>
  )
}

function AddRow({ label, onClick, testId }: { label: string; onClick: () => void; testId: string }) {
  return (
    <button type="button" onClick={onClick} data-testid={testId} className="btn-quiet mt-2 -ml-1">
      <Plus className="size-4" /> {label}
    </button>
  )
}
