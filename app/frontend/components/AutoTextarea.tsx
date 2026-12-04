import { forwardRef, useImperativeHandle, useLayoutEffect, useRef, type TextareaHTMLAttributes } from "react"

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
  // the box collapsed first; shrinking does, and collapsing it for a moment
  // shortens the page, so the browser clamps the scroll position and the
  // writer gets thrown up the page. Restore it if that happened.
  useLayoutEffect(() => {
    const t = el.current
    if (!t) return
    if (t.scrollHeight > t.clientHeight) {
      t.style.height = `${t.scrollHeight}px`
      return
    }
    const y = window.scrollY
    t.style.height = "auto"
    t.style.height = `${t.scrollHeight}px`
    if (window.scrollY !== y) window.scrollTo(0, y)
  }, [value])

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
