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

  useLayoutEffect(() => {
    const t = el.current
    if (!t) return
    t.style.height = "auto"
    t.style.height = `${t.scrollHeight}px`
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
