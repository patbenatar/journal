import { forwardRef, useEffect, useImperativeHandle, useLayoutEffect, useRef, type TextareaHTMLAttributes } from "react"

type Props = Omit<TextareaHTMLAttributes<HTMLTextAreaElement>, "onChange" | "value"> & {
  value: string
  onChange: (value: string) => void
  minRows?: number
}

// A textarea that grows with its content, so the page scrolls — not the box.
export const AutoTextarea = forwardRef<HTMLTextAreaElement, Props>(function AutoTextarea(
  { value, onChange, minRows = 2, className = "writing", ...rest },
  ref,
) {
  const el = useRef<HTMLTextAreaElement>(null)
  useImperativeHandle(ref, () => el.current!)

  // Fit the height to the text without moving the page. Growing never needs
  // the box collapsed first; a full re-measure does, and collapsing it for a
  // moment shortens the page, so the browser clamps the scroll position and
  // the writer gets thrown up the page — restore it if that happened.
  const fit = (full: boolean) => {
    const t = el.current
    if (!t) return
    if (!full && t.scrollHeight > t.clientHeight) {
      t.style.height = `${t.scrollHeight}px`
      return
    }
    const y = window.scrollY
    t.style.height = "auto"
    t.style.height = `${t.scrollHeight}px`
    if (window.scrollY !== y) window.scrollTo(0, y)
  }

  // Typing: grow cheaply; deleting falls through to a full re-measure.
  useLayoutEffect(() => fit(false), [value])
  // A new size or minimum (e.g. a card switching views) needs a full re-measure.
  useLayoutEffect(() => fit(true), [minRows, className])
  // So does a change of width (rotation, layout changes).
  useEffect(() => {
    const t = el.current
    if (!t) return
    let width = t.clientWidth
    const ro = new ResizeObserver(() => {
      if (t.clientWidth === width) return
      width = t.clientWidth
      fit(true)
    })
    ro.observe(t)
    return () => ro.disconnect()
  }, [])

  return (
    <textarea
      ref={el}
      rows={minRows}
      value={value}
      onChange={(e) => onChange(e.target.value)}
      className={className}
      autoCapitalize="sentences"
      {...rest}
    />
  )
})
