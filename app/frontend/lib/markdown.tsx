import { Fragment, type ReactNode } from "react"

// A small Markdown reader for a renewal's message: headings (#, ##, ###),
// bulleted and numbered lists, > quotes, paragraphs (a single line break
// stays a line break, the way Notes text reads), **bold**, *italic* and
// [links](https://…). Built as React elements, never as HTML, so nothing in
// the text can run.

type Block =
  | { kind: "h"; level: number; text: string }
  | { kind: "ul" | "ol"; items: string[] }
  | { kind: "quote"; lines: string[] }
  | { kind: "p"; lines: string[] }

const BULLET = /^\s*[-*+•]\s+(.*)$/
const NUMBER = /^\s*\d{1,3}[.)]\s+(.*)$/

export function parseMarkdown(text: string): Block[] {
  const blocks: Block[] = []
  const last = () => blocks[blocks.length - 1]
  let open = false // whether the last block takes more lines
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trimEnd()
    let m: RegExpMatchArray | null
    if (!line.trim()) {
      open = false
    } else if ((m = line.match(/^\s*(#{1,3})\s+(.*)$/))) {
      blocks.push({ kind: "h", level: m[1].length, text: m[2] })
      open = false
    } else if ((m = line.match(BULLET)) || (m = line.match(NUMBER))) {
      const kind = BULLET.test(line) ? "ul" : "ol"
      const b = last()
      if (open && b?.kind === kind) b.items.push(m[1])
      else blocks.push({ kind, items: [m[1]] })
      open = true
    } else if ((m = line.match(/^\s*>\s?(.*)$/))) {
      const b = last()
      if (open && b?.kind === "quote") b.lines.push(m[1])
      else blocks.push({ kind: "quote", lines: [m[1]] })
      open = true
    } else {
      const b = last()
      if (open && b?.kind === "p") b.lines.push(line.trim())
      else blocks.push({ kind: "p", lines: [line.trim()] })
      open = true
    }
  }
  return blocks
}

const INLINE = /\*\*(.+?)\*\*|__(.+?)__|\*(?!\s)(.+?)\*|_(?!\s)(.+?)_|\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g

function inline(text: string): ReactNode[] {
  const out: ReactNode[] = []
  let at = 0
  for (const m of text.matchAll(INLINE)) {
    if (m.index! > at) out.push(text.slice(at, m.index))
    const k = out.length
    if (m[1] ?? m[2]) out.push(<strong key={k}>{inline(m[1] ?? m[2])}</strong>)
    else if (m[3] ?? m[4]) out.push(<em key={k}>{inline(m[3] ?? m[4])}</em>)
    else out.push(<a key={k} href={m[6]} target="_blank" rel="noreferrer">{m[5]}</a>)
    at = m.index! + m[0].length
  }
  if (at < text.length) out.push(text.slice(at))
  return out
}

const lines = (ls: string[]) => ls.map((l, i) => <Fragment key={i}>{i > 0 && <br />}{inline(l)}</Fragment>)

export function Markdown({ text }: { text: string }) {
  return (
    <>
      {parseMarkdown(text).map((b, i) => {
        switch (b.kind) {
          case "h": {
            const H = (["h2", "h3", "h4"] as const)[b.level - 1]
            return <H key={i}>{inline(b.text)}</H>
          }
          case "ul":
          case "ol": {
            const L = b.kind
            return <L key={i}>{b.items.map((item, j) => <li key={j}>{inline(item)}</li>)}</L>
          }
          case "quote":
            return <blockquote key={i}>{lines(b.lines)}</blockquote>
          case "p":
            return <p key={i}>{lines(b.lines)}</p>
        }
      })}
    </>
  )
}
