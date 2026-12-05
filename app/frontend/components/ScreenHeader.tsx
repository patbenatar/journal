import { useLayoutEffect, useRef, type ReactNode } from "react"

const TITLE_MAX = 26
const TITLE_MIN = 19

// A quiet, compact page heading: an optional line of context, then the title
// and any controls on one line. The title never wraps: it steps its size down
// (26px → 19px) until it fits beside the controls.
export function ScreenHeader({ kicker, title, right }: { kicker?: ReactNode; title: ReactNode; right?: ReactNode }) {
  return (
    <header className="safe-top relative">
      <div className="pt-4 pb-4">
        {kicker && <p className="mb-1 text-[15px] text-soft">{kicker}</p>}
        <div className="flex min-h-11 items-center justify-between gap-3">
          <FitTitle>{title}</FitTitle>
          {right && <div className="-mr-2.5 flex shrink-0 items-center gap-0.5">{right}</div>}
        </div>
      </div>
    </header>
  )
}

function FitTitle({ children }: { children: ReactNode }) {
  const ref = useRef<HTMLHeadingElement>(null)

  useLayoutEffect(() => {
    const h = ref.current
    if (!h) return
    const fit = () => {
      let size = TITLE_MAX
      h.style.fontSize = `${size}px`
      while (h.scrollWidth > h.clientWidth && size > TITLE_MIN) {
        size -= 1
        h.style.fontSize = `${size}px`
      }
    }
    fit()
    const ro = new ResizeObserver(fit)
    ro.observe(h)
    document.fonts?.ready.then(fit)
    return () => ro.disconnect()
  })

  return (
    <h1
      ref={ref}
      className="min-w-0 flex-1 overflow-hidden font-serif leading-tight font-light tracking-[-0.01em] text-ellipsis whitespace-nowrap text-ink"
      style={{ fontSize: TITLE_MAX }}
    >
      {children}
    </h1>
  )
}
