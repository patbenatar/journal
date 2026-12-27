import { useEffect, useRef, useState } from "react"
import { api, type Connection, type Me, type PromptTemplate, type Renewal } from "../lib/api"
import { navigate } from "../lib/router"
import { useAutosave } from "../lib/useAutosave"
import { loadSettings, pausedUntil, renewalState, setRenewals, setTemplates, templateState, useSettings } from "../lib/settingsStore"
import { AutoTextarea } from "../components/AutoTextarea"
import { Plus, Sparkle } from "../components/Icons"
import { ScreenHeader } from "../components/ScreenHeader"
import { SettingList, SettingRow } from "../components/SettingRow"
import { removeRenewal, removeTemplate } from "./SettingsDetail"

const SCHEDULED_TASK =
  "Every morning, use my Journal app: call get_todays_questions, then write one fresh journaling question for each open slot, following that slot's instructions and drawing on what you know about me and what I've been working through lately. Don't repeat recent questions. Save them with submit_todays_questions, then reply with one word: Done."

const CHATGPT_ASK =
  "For my journaling app: summarize what you know about what I've been dealing with lately — themes from therapy, stresses, goals, relationships, and what I'm working on. Write it as notes in the second person, under 300 words."

export function SettingsScreen({ me, onMeChange }: { me: Me; onMeChange: (me: Me) => void }) {
  const { templates, renewals } = useSettings()
  const [reordering, setReordering] = useState<string | null>(null)

  useEffect(() => {
    loadSettings().catch(() => {})
  }, [])

  // A new one opens on its own page, ready for its words.
  const addTemplate = async (kind: PromptTemplate["kind"]) => {
    const t = await api.post<PromptTemplate>("/api/prompt_templates", { prompt_template: { kind, body: "" } })
    setTemplates((ts) => [...ts, t])
    navigate(`/settings/questions/${t.id}`, { state: { from: "settings" } })
  }
  const addRenewal = async () => {
    const r = await api.post<Renewal>("/api/renewals", { renewal: { name: "" } })
    setRenewals((rs) => [...rs, r])
    navigate(`/settings/renewals/${r.id}`, { state: { from: "settings" } })
  }

  const moveTemplate = async (t: PromptTemplate, delta: -1 | 1) => {
    const ofKind = (templates ?? []).filter((x) => x.kind === t.kind)
    const i = ofKind.findIndex((x) => x.id === t.id)
    const j = i + delta
    if (j < 0 || j >= ofKind.length) return
    ;[ofKind[i], ofKind[j]] = [ofKind[j], ofKind[i]]
    setTemplates((ts) => [...ts.filter((x) => x.kind !== t.kind), ...ofKind])
    await api.post("/api/prompt_templates/reorder", { ids: ofKind.map((x) => x.id) })
  }
  const moveRenewal = async (r: Renewal, delta: -1 | 1) => {
    const list = [...(renewals ?? [])]
    const i = list.findIndex((x) => x.id === r.id)
    const j = i + delta
    if (j < 0 || j >= list.length) return
    ;[list[i], list[j]] = [list[j], list[i]]
    setRenewals(() => list)
    await api.post("/api/renewals/reorder", { ids: list.map((x) => x.id) })
  }

  const ofKind = (kind: PromptTemplate["kind"]) => (templates ?? []).filter((t) => t.kind === kind)
  const reorderButton = (key: string, count: number) =>
    count > 1 || reordering === key ? (
      <button
        type="button"
        onClick={() => setReordering(reordering === key ? null : key)}
        data-testid={`reorder-${key}`}
        className="-mr-2 rounded-full px-3 py-1.5 text-[14px] text-sage active:bg-sage-wash"
      >
        {reordering === key ? "Done" : "Reorder"}
      </button>
    ) : null

  const templateSection = (kind: PromptTemplate["kind"], placeholder: string, testId: string) => (
    <SettingList testId={testId}>
      {ofKind(kind).map((t, i, list) => (
        <SettingRow
          key={t.id}
          href={`/settings/questions/${t.id}`}
          text={t.body}
          placeholder={placeholder}
          state={templateState(t)}
          paused={!!pausedUntil(t.paused_until)}
          fresh={kind === "random"}
          reordering={reordering === kind}
          first={i === 0}
          last={i === list.length - 1}
          onMove={(d) => moveTemplate(t, d)}
          onRemove={() => removeTemplate(t)}
          testId="template-row"
        />
      ))}
    </SettingList>
  )

  return (
    <div className="relative">
      <div className="app-shell app-gutter relative pb-40">
      <ScreenHeader kicker="Make it yours" title="Settings" />

      <Section
        first
        title="Questions for every day"
        hint="These appear on every page, just as you write them."
        action={reorderButton("fixed", ofKind("fixed").length)}
      >
        {templateSection("fixed", "A question with no words yet", "fixed-templates")}
        <AddRow label="Add a question" onClick={() => addTemplate("fixed")} testId="add-fixed" />
      </Section>

      <Section
        title={<span className="inline-flex items-center gap-2">Fresh questions <Sparkle className="size-3 text-dusk" /></span>}
        hint="Each morning, a new question is written for each of these."
        action={reorderButton("random", ofKind("random").length)}
      >
        {templateSection("random", "No instructions yet", "random-templates")}
        <AddRow label="Add a fresh question" onClick={() => addTemplate("random")} testId="add-random" />
        {!me.ai_configured && (
          <p className="mt-2 px-1 text-[13px] text-soft">Fresh questions are coming from a built-in list until AI is set up on the server.</p>
        )}
      </Section>

      <p className="mt-4 px-1 text-[13px] leading-relaxed text-soft">
        Changes start with your next new page. To add something to today, use “Add your own question” on today's page.
      </p>

      <Section
        title="Renewals"
        hint="Small things you do for yourself, ticked off at the top of each page."
        action={reorderButton("renewals", (renewals ?? []).length)}
      >
        <SettingList testId="renewal-settings">
          {(renewals ?? []).map((r, i, list) => (
            <SettingRow
              key={r.id}
              href={`/settings/renewals/${r.id}`}
              text={r.name}
              placeholder="A renewal with no name yet"
              state={renewalState(r)}
              paused={!!pausedUntil(r.paused_until)}
              reordering={reordering === "renewals"}
              first={i === 0}
              last={i === list.length - 1}
              onMove={(d) => moveRenewal(r, d)}
              onRemove={() => removeRenewal(r)}
              testId="renewal-setting"
            />
          ))}
        </SettingList>
        <AddRow label="Add a renewal" onClick={addRenewal} testId="add-renewal" />
      </Section>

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

function Section({ title, hint, first, action, children }: { title: React.ReactNode; hint?: string; first?: boolean; action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <section className={first ? "" : "mt-14"}>
      <div className="flex items-baseline justify-between gap-3 px-1">
        <h2 className="font-serif text-[21px] font-normal text-ink">{title}</h2>
        {action}
      </div>
      {hint && <p className="mt-1.5 mb-4 px-1 text-[14px] leading-relaxed text-soft">{hint}</p>}
      {!hint && <div className="mb-4" />}
      {children}
    </section>
  )
}

function AddRow({ label, onClick, testId }: { label: string; onClick: () => void; testId: string }) {
  return (
    <button type="button" onClick={onClick} data-testid={testId} className="btn-quiet mt-2 -ml-1">
      <Plus className="size-4" /> {label}
    </button>
  )
}
