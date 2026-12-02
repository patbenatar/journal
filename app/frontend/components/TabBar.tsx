import { useEffect, useState, type ReactNode } from "react"
import { navigate, usePathname } from "../lib/router"
import { BookIcon, PenIcon, SlidersIcon } from "./Icons"

// Bottom tab bar. Hidden while typing so the keyboard gets the whole screen.
export function TabBar() {
  const path = usePathname()
  const typing = useTyping()
  const active = path === "/" || path.startsWith("/day/") ? "today" : path.startsWith("/history") ? "history" : "settings"

  return (
    <nav
      className={`fixed inset-x-0 bottom-0 z-20 border-t border-line bg-paper/90 backdrop-blur-xl transition-transform duration-200 ${typing ? "translate-y-full" : ""}`}
      aria-label="Main"
    >
      <div className="app-shell safe-bottom grid grid-cols-3">
        <Tab label="Today" active={active === "today"} onClick={() => navigate("/")} icon={<PenIcon />} />
        <Tab label="Past" active={active === "history"} onClick={() => navigate("/history")} icon={<BookIcon />} />
        <Tab label="Settings" active={active === "settings"} onClick={() => navigate("/settings")} icon={<SlidersIcon />} />
      </div>
    </nav>
  )
}

function Tab({ label, active, onClick, icon }: { label: string; active: boolean; onClick: () => void; icon: ReactNode }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-current={active ? "page" : undefined}
      className={`flex flex-col items-center gap-0.5 pt-2 pb-1.5 text-[11px] font-medium ${active ? "text-accent" : "text-muted"}`}
    >
      {icon}
      {label}
    </button>
  )
}

function useTyping() {
  const [typing, setTyping] = useState(false)
  useEffect(() => {
    const isField = (el: EventTarget | null) =>
      el instanceof HTMLTextAreaElement || (el instanceof HTMLInputElement && !["checkbox", "button", "submit", "date"].includes(el.type))
    const onIn = (e: FocusEvent) => setTyping(isField(e.target))
    const onOut = () => setTyping(false)
    document.addEventListener("focusin", onIn)
    document.addEventListener("focusout", onOut)
    return () => {
      document.removeEventListener("focusin", onIn)
      document.removeEventListener("focusout", onOut)
    }
  }, [])
  return typing
}
