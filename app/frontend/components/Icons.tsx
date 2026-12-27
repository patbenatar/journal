// Inline stroke icons (24px grid, currentColor).
type P = { className?: string }
const base = {
  fill: "none",
  stroke: "currentColor",
  strokeWidth: 1.5,
  strokeLinecap: "round" as const,
  strokeLinejoin: "round" as const,
  viewBox: "0 0 24 24",
  "aria-hidden": true,
}

export const PenIcon = ({ className = "size-6" }: P) => (
  <svg {...base} className={className}><path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4Z" /><path d="m13.5 6.5 4 4" /></svg>
)
export const BookIcon = ({ className = "size-6" }: P) => (
  <svg {...base} className={className}><path d="M4 5.5A2.5 2.5 0 0 1 6.5 3H20v15H6.5A2.5 2.5 0 0 0 4 20.5v-15Z" /><path d="M4 20.5A2.5 2.5 0 0 0 6.5 23H20v-5" /></svg>
)
export const SlidersIcon = ({ className = "size-6" }: P) => (
  <svg {...base} className={className}><path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12M20 18h0" /><circle cx="16" cy="6" r="2" /><circle cx="10" cy="12" r="2" /><circle cx="18" cy="18" r="2" /></svg>
)
export const ChevronLeft = ({ className = "size-5" }: P) => (
  <svg {...base} className={className}><path d="m15 5-7 7 7 7" /></svg>
)
export const ChevronRight = ({ className = "size-5" }: P) => (
  <svg {...base} className={className}><path d="m9 5 7 7-7 7" /></svg>
)
export const ChevronUp = ({ className = "size-4" }: P) => (
  <svg {...base} className={className}><path d="m6 15 6-6 6 6" /></svg>
)
export const ChevronDown = ({ className = "size-4" }: P) => (
  <svg {...base} className={className}><path d="m6 9 6 6 6-6" /></svg>
)
export const Dots = ({ className = "size-5" }: P) => (
  <svg {...base} className={className}><circle cx="5" cy="12" r="1" fill="currentColor" /><circle cx="12" cy="12" r="1" fill="currentColor" /><circle cx="19" cy="12" r="1" fill="currentColor" /></svg>
)
export const Plus = ({ className = "size-5" }: P) => (
  <svg {...base} className={className}><path d="M12 5v14M5 12h14" /></svg>
)
export const Trash = ({ className = "size-4" }: P) => (
  <svg {...base} className={className}><path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3" /></svg>
)
export const Check = ({ className = "size-3.5" }: P) => (
  <svg {...base} strokeWidth={2.4} className={className}><path d="m5 12 5 5 9-10" /></svg>
)
export const Sparkle = ({ className = "size-3.5" }: P) => (
  <svg viewBox="0 0 24 24" aria-hidden className={className} fill="currentColor"><path d="M12 2.5c.5 4.6 2.9 7 7.5 7.5-4.6.5-7 2.9-7.5 7.5-.5-4.6-2.9-7-7.5-7.5 4.6-.5 7-2.9 7.5-7.5Z" /><path d="M19 15.5c.2 1.8 1.2 2.8 3 3-1.8.2-2.8 1.2-3 3-.2-1.8-1.2-2.8-3-3 1.8-.2 2.8-1.2 3-3Z" /></svg>
)
export const Refresh = ({ className = "size-4" }: P) => (
  <svg {...base} className={className}><path d="M20 11a8 8 0 1 0-2.3 5.7M20 5v6h-6" /></svg>
)
// Expand every card / settle back to one.
export const ExpandAll = ({ className = "size-5" }: P) => (
  <svg {...base} className={className}><path d="m8 7 4-4 4 4M8 17l4 4 4-4M5 12h14" /></svg>
)
export const CollapseAll = ({ className = "size-5" }: P) => (
  <svg {...base} className={className}><path d="m8 3 4 4 4-4M8 21l4-4 4 4M5 12h14" /></svg>
)
export const Close = ({ className = "size-5" }: P) => (
  <svg {...base} className={className}><path d="M6 6l12 12M18 6 6 18" /></svg>
)
export const Minus = ({ className = "size-4" }: P) => (
  <svg {...base} className={className}><path d="M5 12h14" /></svg>
)
export const PauseIcon = ({ className = "size-5" }: P) => (
  <svg {...base} className={className}><path d="M9 6v12M15 6v12" /></svg>
)
export const RepeatIcon = ({ className = "size-4" }: P) => (
  <svg {...base} className={className}><path d="M17 3l3 3-3 3" /><path d="M4 11V9a3 3 0 0 1 3-3h13" /><path d="M7 21l-3-3 3-3" /><path d="M20 13v2a3 3 0 0 1-3 3H4" /></svg>
)
export const MessageIcon = ({ className = "size-4" }: P) => (
  <svg {...base} className={className}><path d="M7 3h7l5 5v13H7a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2Z" /><path d="M14 3v5h5M9 13h6M9 17h4" /></svg>
)
