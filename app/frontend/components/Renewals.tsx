import { useEffect, useId, useLayoutEffect, useRef, useState } from "react"
import { api, type EntryRenewal } from "../lib/api"

// Daily renewals on a day's page: one line holding the label and a horizon
// line that works as the day's progress bar, then the renewals still to do.
// Finishing one turns its circle into a mark from that hour's sky (a rising
// sun at dawn, a flower by day, an aura at dusk, a star at night), which
// glides up to the next place on the line. When the last one lands, the
// hour's larger mark rises at the end of the line.

export type Period = "dawn" | "day" | "dusk" | "night"

export function periodAt(d: Date): Period {
  const h = d.getHours() + d.getMinutes() / 60
  if (h >= 4.5 && h < 8.5) return "dawn"
  if (h >= 8.5 && h < 18.5) return "day"
  if (h >= 18.5 && h < 20.5) return "dusk"
  return "night"
}

// Today follows the sky outside; a past day keeps the sky of when its last
// renewal was done.
function usePeriod(isToday: boolean, renewals: EntryRenewal[]): Period {
  const [now, setNow] = useState(() => new Date())
  useEffect(() => {
    if (!isToday) return
    const t = window.setInterval(() => setNow(new Date()), 60_000)
    return () => window.clearInterval(t)
  }, [isToday])
  if (isToday) return periodAt(now)
  const last = renewals.map((r) => r.completed_at).filter((x): x is string => !!x).sort().at(-1)
  return last ? periodAt(new Date(last)) : "day"
}

const EXPANDED_KEY = "journal.renewalsExpanded"
function useExpanded(): [boolean, (v: boolean) => void] {
  const [expanded, setExpanded] = useState(() => {
    try {
      return localStorage.getItem(EXPANDED_KEY) === "1"
    } catch {
      return false
    }
  })
  const update = (v: boolean) => {
    setExpanded(v)
    try {
      localStorage.setItem(EXPANDED_KEY, v ? "1" : "0")
    } catch {
      /* private mode */
    }
  }
  return [expanded, update]
}

const reduceMotion = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches
// The marks and the finale (at 92%) share the line in equal steps, however many there are.
const slotX = (k: number, n: number) => (92 * (k + 1)) / (n + 1)
const litWidth = (d: number, n: number) => (d === 0 ? 0 : d === n ? 100 : slotX(d - 1, n))
const FLIGHT_MS = 700
const BOX = 22
const SLOT = 18

export function Renewals({ initial, isToday }: { initial: EntryRenewal[]; isToday: boolean }) {
  const [renewals, setRenewals] = useState(initial)
  const [expanded, setExpanded] = useExpanded()
  // Renewals between their tap and their landing on the line.
  const [flying, setFlying] = useState<ReadonlySet<number>>(new Set())
  // Rows folding away (the list shows only what's left).
  const [leaving, setLeaving] = useState<ReadonlySet<number>>(new Set())
  const [landedAt, setLandedAt] = useState<{ slot: number; key: number } | null>(null)
  const [finale, setFinale] = useState<"static" | "play">("static")
  const period = usePeriod(isToday, renewals)
  const root = useRef<HTMLElement>(null)
  const flyingRef = useRef(0)

  const n = renewals.length
  const landed = renewals.filter((r) => r.done && !flying.has(r.id)).length
  const allDone = n > 0 && landed === n

  const setDone = (id: number, done: boolean, completed_at: string | null = null) =>
    setRenewals((rs) => rs.map((r) => (r.id === id ? { ...r, done, completed_at: done ? (completed_at ?? r.completed_at ?? new Date().toISOString()) : null } : r)))

  const save = async (r: EntryRenewal, done: boolean) => {
    try {
      const saved = await api.patch<EntryRenewal>(`/api/entry_renewals/${r.id}`, { entry_renewal: { done } })
      setDone(r.id, saved.done, saved.completed_at)
    } catch {
      setDone(r.id, !done)
      setLeaving((s) => without(s, r.id))
    }
  }

  const complete = async (r: EntryRenewal, row: HTMLElement) => {
    if (r.done || flying.has(r.id)) return
    const slotIndex = landed + flyingRef.current
    save(r, true)
    const willFinish = slotIndex === n - 1
    if (reduceMotion()) {
      setDone(r.id, true)
      if (willFinish) setFinale("play")
      return
    }
    flyingRef.current += 1
    setFlying((s) => new Set(s).add(r.id))
    setDone(r.id, true)
    // Let the mark pop into the circle, then send a copy up to the line.
    await wait(300)
    const box = row.querySelector<HTMLElement>("[data-box]")
    const slot = root.current?.querySelector<HTMLElement>(`[data-slot="${slotIndex}"]`)
    const mark = box?.querySelector("svg")
    if (box && slot && mark) {
      const stayOpen = expanded
      if (!stayOpen) box.style.visibility = "hidden"
      if (!stayOpen) window.setTimeout(() => setLeaving((s) => new Set(s).add(r.id)), 120)
      await glide(mark, period, box.getBoundingClientRect(), slot.getBoundingClientRect())
    }
    flyingRef.current -= 1
    setFlying((s) => without(s, r.id))
    setLeaving((s) => without(s, r.id))
    setLandedAt({ slot: slotIndex, key: Date.now() })
    if (willFinish) setFinale("play")
  }

  const undo = (r: EntryRenewal) => {
    if (flying.size) return
    setDone(r.id, false)
    setFinale("static")
    save(r, false)
  }

  if (n === 0) return null

  const rows = renewals.filter((r) => expanded || !r.done || flying.has(r.id) || leaving.has(r.id))

  return (
    <section ref={root} className="rn mb-5" data-period={period} data-testid="renewals" data-all-done={allDone || undefined}>
      <div className="flex h-10 items-center gap-4">
        <button
          type="button"
          className="rn-head"
          aria-expanded={expanded}
          aria-label={expanded ? "Renewals, showing all. Show only what's left" : "Renewals. Show all, including finished ones"}
          data-testid="renewals-toggle"
          onClick={() => setExpanded(!expanded)}
        >
          Renewals
          <svg width="11" height="11" viewBox="0 0 12 12" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" aria-hidden>
            <path d="M3 4.5 6 7.5 9 4.5" />
          </svg>
        </button>
        <div className="rn-hz" role="img" aria-label={`${landed} of ${n} renewals done`} data-testid="renewals-progress">
          <div className="rn-track">
            <div className="rn-lit" style={{ width: `${litWidth(landed, n)}%` }} />
          </div>
          {renewals.map((_, k) => (
            <div key={k} className="rn-slot" data-slot={k} data-filled={k < landed || undefined} style={{ left: `${slotX(k, n)}%` }}>
              {k < landed ? (
                <span key={landedAt?.slot === k ? landedAt.key : "still"} className={landedAt?.slot === k ? "rn-land" : undefined}>
                  <Mark period={period} size={SLOT} />
                  {landedAt?.slot === k && <span className="rn-ripple" />}
                </span>
              ) : (
                <span className="rn-empty" />
              )}
            </div>
          ))}
          {allDone && <Finale key={`${period}-${finale}`} period={period} animate={finale === "play"} n={n} />}
        </div>
      </div>

      <div className="rn-list" data-testid="renewals-list">
        {rows.map((r) => {
          const done = r.done && !flying.has(r.id)
          return (
            <button
              key={r.id}
              type="button"
              className={`rn-row ${leaving.has(r.id) ? "rn-leaving" : ""}`}
              data-testid="renewal"
              data-done={r.done || undefined}
              aria-label={r.done ? `${r.name}, done. Undo` : `Mark done: ${r.name}`}
              onClick={(e) => (r.done ? !flying.has(r.id) && undo(r) : complete(r, e.currentTarget))}
            >
              <span className="rn-box" data-box>
                {r.done ? (
                  <span className={done ? "rn-tok" : "rn-tok rn-pop"}>
                    <Mark period={period} size={BOX} />
                  </span>
                ) : (
                  <span className="rn-ring" />
                )}
              </span>
              <span className="rn-name">
                {r.name}
                {r.every_n_days > 1 && <Occasional />}
              </span>
            </button>
          )
        })}
      </div>
    </section>
  )
}

function without<T>(s: ReadonlySet<T>, v: T): ReadonlySet<T> {
  const next = new Set(s)
  next.delete(v)
  return next
}

const wait = (ms: number) => new Promise((r) => window.setTimeout(r, ms))

// A copy of the mark glides on an arc from its circle to its place on the
// line, with a short trail, swelling at the top and settling to the line's size.
async function glide(mark: SVGSVGElement, period: Period, from: DOMRect, to: DOMRect) {
  const p0 = { x: from.left + from.width / 2, y: from.top + from.height / 2 }
  const p2 = { x: to.left + to.width / 2, y: to.top + to.height / 2 }
  const p1 = { x: (p0.x + p2.x) / 2 + (p2.x - p0.x) * 0.15, y: Math.min(p0.y, p2.y) - 54 }
  const ease = (t: number) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2)
  const end = SLOT / BOX
  const frames = Array.from({ length: 21 }, (_, i) => {
    const s = i / 20
    const t = ease(s)
    const u = 1 - t
    const x = u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x
    const y = u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y
    const scale = 1 + (end - 1) * s + Math.sin(s * Math.PI) * 0.3
    return { transform: `translate(${x - BOX / 2}px, ${y - BOX / 2}px) scale(${scale})`, offset: s }
  })
  const make = (opacity: number, blur: number) => {
    const f = document.createElement("div")
    // Outside the section, so it carries the period's colours itself.
    f.className = "rn rn-flyer"
    f.dataset.period = period
    f.setAttribute("aria-hidden", "true")
    f.appendChild(mark.cloneNode(true))
    f.style.opacity = String(opacity)
    if (blur) f.style.filter = `blur(${blur}px)`
    f.style.transform = frames[0].transform
    document.body.appendChild(f)
    return f
  }
  const trail = [1, 2, 3, 4].map((i) => make(0.5 - i * 0.1, i * 0.4))
  trail.forEach((f, i) =>
    f.animate(frames, { duration: FLIGHT_MS, delay: (i + 1) * 28, fill: "both" }).finished.finally(() => f.remove()),
  )
  const main = make(1, 0)
  try {
    await main.animate(frames, { duration: FLIGHT_MS, fill: "forwards" }).finished
  } finally {
    main.remove()
  }
}

// The marks are drawn in a 24×24 box centred on the origin; their colours
// come from the period's tokens (application.css, .rn[data-period]).
export function Mark({ period, size }: { period: Period; size: number }) {
  const box = { width: size, height: size, viewBox: "-12 -12 24 24", "aria-hidden": true, className: "rn-mark" } as const
  switch (period) {
    case "dawn":
      return (
        <svg {...box}>
          {Array.from({ length: 7 }, (_, k) => {
            const a = Math.PI + (k * Math.PI) / 6
            return <line key={k} x1={Math.cos(a) * 7.6} y1={Math.sin(a) * 7.6} x2={Math.cos(a) * 10.4} y2={Math.sin(a) * 10.4} style={{ stroke: "var(--mk-3)" }} strokeWidth="1.4" strokeLinecap="round" />
          })}
          <circle r="5.6" style={{ fill: "var(--mk-1)" }} />
          <circle cx="-1.3" cy="-1.4" r="3" style={{ fill: "var(--mk-2)" }} opacity=".9" />
        </svg>
      )
    case "day":
      return (
        <svg {...box}>
          {Array.from({ length: 5 }, (_, k) => (
            <ellipse key={k} cx="0" cy="-5.2" rx="3.3" ry="4.8" transform={`rotate(${k * 72})`} style={{ fill: "var(--mk-1)", stroke: "var(--mk-3)" }} strokeWidth=".8" />
          ))}
          <circle r="2.9" style={{ fill: "var(--mk-2)" }} />
        </svg>
      )
    case "dusk":
      return (
        <svg {...box}>
          <circle r="10" style={{ fill: "var(--mk-3)" }} />
          <circle r="6.8" fill="none" style={{ stroke: "var(--mk-2)" }} strokeWidth=".9" opacity=".8" />
          <circle r="4" style={{ fill: "var(--mk-1)" }} />
          <circle cx="-1" cy="-1.1" r="1.6" fill="#fff" opacity=".6" />
        </svg>
      )
    case "night":
      return (
        <svg {...box}>
          <path d="M0 -10 C1 -2.6 2.6 -1 10 0 C2.6 1 1 2.6 0 10 C-1 2.6 -2.6 1 -10 0 C-2.6 -1 -1 -2.6 0 -10Z" style={{ fill: "var(--mk-1)" }} />
          <circle r="1.7" fill="#fff" opacity=".85" />
        </svg>
      )
  }
}

function Occasional() {
  return (
    <svg className="rn-occ" viewBox="0 0 10 10" role="img" aria-label="now and then">
      <path d="M5 0 C5.6 3.4 6.6 4.4 10 5 C6.6 5.6 5.6 6.6 5 10 C4.4 6.6 3.4 5.6 0 5 C3.4 4.4 4.4 3.4 5 0Z" fill="currentColor" />
    </svg>
  )
}

// When every renewal is done: light runs along the line, each mark answers as
// it passes, and the hour's larger mark rises at the end of the line. A page
// that opens already finished shows it at rest.
function Finale({ period, animate, n }: { period: Period; animate: boolean; n: number }) {
  const ref = useRef<HTMLDivElement>(null)

  useLayoutEffect(() => {
    const fin = ref.current
    const hz = fin?.parentElement
    if (!fin || !hz || !animate || reduceMotion()) return
    const ease = "cubic-bezier(.2,.8,.2,1)"
    const anims: Animation[] = []
    const play = (el: Element | null, frames: Keyframe[], duration: number, opts: KeyframeAnimationOptions = {}) => {
      if (!el) return
      anims.push(el.animate(frames, { duration, easing: ease, fill: "both", ...opts }))
    }
    const sweep = hz.querySelector(".rn-sweep")
    play(sweep, [{ left: "0%", opacity: 0 }, { left: "12%", opacity: 1, offset: 0.12 }, { left: "92%", opacity: 1, offset: 0.9 }, { left: "100%", opacity: 0 }], 900, { easing: "ease-in-out", fill: "none" })
    hz.querySelectorAll(".rn-slot svg").forEach((s, k) =>
      play(s, [{ transform: "scale(1)" }, { transform: "scale(1.45)" }, { transform: "scale(1)" }], 380, { delay: 90 + k * (720 / Math.max(n, 1)), easing: "ease-out", fill: "none" }),
    )
    const d = 700
    if (period === "dawn") {
      play(fin.querySelector(".fin-rise"), [{ transform: "translateY(26px)" }, { transform: "none" }], 1400, { delay: d })
      play(fin.querySelector(".fin-rays"), [{ transform: "rotate(-60deg) scale(.4)", opacity: 0 }, { transform: "none", opacity: 1 }], 1500, { delay: d + 300 })
    } else if (period === "day") {
      play(fin.querySelector(".fin-stem"), [{ strokeDashoffset: 1 }, { strokeDashoffset: 0 }], 500, { delay: d })
      fin.querySelectorAll(".fin-petal").forEach((p, k) =>
        play(p, [{ opacity: 0, transform: `rotate(${k * 45 - 30}deg) scale(.2)` }, { opacity: 1, transform: `rotate(${k * 45}deg) scale(1)` }], 520, { delay: d + 500 + k * 80, easing: "cubic-bezier(.3,1.4,.5,1)" }),
      )
      play(fin.querySelector(".fin-center"), [{ transform: "scale(0)" }, { transform: "scale(1.3)" }, { transform: "scale(1)" }], 500, { delay: d + 1140 })
    } else if (period === "dusk") {
      play(fin.querySelector(".fin-rise"), [{ transform: "translateY(30px)" }, { transform: "none" }], 1400, { delay: d })
      play(fin.querySelector(".fin-halo"), [{ transform: "scale(1)", opacity: 1 }, { transform: "scale(1.9)", opacity: 0, offset: 0.6 }, { transform: "scale(1)", opacity: 0, offset: 0.61 }, { transform: "scale(1)", opacity: 1 }], 1600, { delay: d + 1400, easing: "ease-out" })
    } else {
      play(fin.querySelector(".fin-rise"), [{ transform: "translateY(30px)" }, { transform: "none" }], 1400, { delay: d })
      play(fin.querySelector(".fin-moon"), [{ transform: "rotate(-25deg)" }, { transform: "none" }], 1400, { delay: d })
      hz.querySelectorAll(".rn-slot svg").forEach((s, k) =>
        play(s, [{ transform: "scale(1) rotate(0)" }, { transform: "scale(1.3) rotate(45deg)" }, { transform: "scale(1) rotate(90deg)" }], 700, { delay: d + 1400 + k * 120, easing: "ease-in-out", fill: "none" }),
      )
    }
    return () => anims.forEach((a) => a.cancel())
  }, [animate, period, n])

  return (
    <>
      <div className="rn-sweep" aria-hidden />
      <div ref={ref} className="rn-fin" aria-hidden data-testid="renewals-finale">
        <FinaleArt period={period} />
      </div>
    </>
  )
}

function FinaleArt({ period }: { period: Period }) {
  const maskId = `crescent-${useId().replace(/:/g, "")}`
  switch (period) {
    case "dawn":
      return (
        <div className="fin-clip" style={{ left: -34, top: -40, width: 68, height: 40 }}>
          <div className="fin-rise" style={{ left: 34, top: 30 }}>
            <svg width="48" height="48" viewBox="-24 -24 48 48" style={{ left: -24, top: -24 }}>
              <g className="fin-rays">
                {Array.from({ length: 12 }, (_, k) => {
                  const a = (k * Math.PI) / 6
                  return <line key={k} x1={Math.cos(a) * 15} y1={Math.sin(a) * 15} x2={Math.cos(a) * 20} y2={Math.sin(a) * 20} style={{ stroke: "var(--mk-3)" }} strokeWidth="1.6" strokeLinecap="round" />
                })}
              </g>
              <circle r="11" style={{ fill: "var(--mk-1)" }} />
              <circle cx="-2.6" cy="-2.8" r="6" style={{ fill: "var(--mk-2)" }} opacity=".85" />
            </svg>
          </div>
        </div>
      )
    case "day":
      return (
        <svg className="fin-free" width="60" height="60" viewBox="-30 -46 60 60" style={{ left: -30, top: -46 }}>
          <path className="fin-stem" d="M0 0 C0 -8 -2 -12 0 -20" style={{ stroke: "var(--mk-line)" }} strokeWidth="1.4" fill="none" strokeLinecap="round" pathLength={1} strokeDasharray="1" />
          <g transform="translate(0 -26)">
            {Array.from({ length: 8 }, (_, k) => (
              <ellipse key={k} className="fin-petal" cx="0" cy="-8" rx="4.4" ry="7.4" transform={`rotate(${k * 45})`} style={{ fill: "var(--mk-1)", stroke: "var(--mk-3)" }} strokeWidth=".9" />
            ))}
            <circle className="fin-center" r="4.6" style={{ fill: "var(--mk-2)" }} />
          </g>
        </svg>
      )
    case "dusk":
      return (
        <div className="fin-clip" style={{ left: -36, top: -44, width: 72, height: 44 }}>
          <div className="fin-rise" style={{ left: 36, top: 22 }}>
            <svg width="56" height="56" viewBox="-28 -28 56 56" style={{ left: -28, top: -28 }}>
              <circle r="20" style={{ fill: "var(--mk-3)" }} />
              <circle className="fin-halo" r="14" fill="none" style={{ stroke: "var(--mk-2)" }} strokeWidth="1" />
              <circle r="9" style={{ fill: "var(--mk-1)" }} />
              <circle cx="3.6" cy="-2.4" r="7.6" style={{ fill: "var(--mk-3)" }} opacity=".9" />
            </svg>
          </div>
        </div>
      )
    case "night":
      return (
        <div className="fin-clip" style={{ left: -30, top: -44, width: 60, height: 44 }}>
          <div className="fin-rise" style={{ left: 30, top: 22 }}>
            <svg className="fin-moon" width="40" height="40" viewBox="-20 -20 40 40" style={{ left: -20, top: -20 }}>
              <defs>
                <mask id={maskId}>
                  <rect x="-20" y="-20" width="40" height="40" fill="#fff" />
                  <circle cx="5.5" cy="-4" r="10" fill="#000" />
                </mask>
              </defs>
              <circle r="12" mask={`url(#${maskId})`} style={{ fill: "var(--mk-2)" }} />
            </svg>
          </div>
        </div>
      )
  }
}
