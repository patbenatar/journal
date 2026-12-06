import { useEffect, useState, type ReactNode } from "react"
import { navigate, usePathname } from "../lib/router"
import { BookIcon, Close, Dots, PenIcon, SlidersIcon } from "./Icons"

type Place = { key: "today" | "history" | "settings"; label: string; path: string; icon: ReactNode }

const PLACES: Place[] = [
  { key: "today", label: "Today", path: "/", icon: <PenIcon className="size-5" /> },
  { key: "history", label: "Past days", path: "/history", icon: <BookIcon className="size-5" /> },
  { key: "settings", label: "Settings", path: "/settings", icon: <SlidersIcon className="size-5" /> },
]

// A small round button in the bottom corner that opens a menu of the other
// places (Today is where the app lives; Past days and Settings are rare
// visits). Steps aside while typing so the keyboard gets the whole screen.
export function NavMenu() {
  const path = usePathname()
  const typing = useTyping()
  const [open, setOpen] = useState(false)
  const here = path === "/" ? "today" : path.startsWith("/history") ? "history" : path.startsWith("/settings") ? "settings" : null
  const places = PLACES.filter((p) => p.key !== here)

  useEffect(() => setOpen(false), [path])
  useEffect(() => {
    if (!open) return
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && setOpen(false)
    document.addEventListener("keydown", onKey)
    return () => document.removeEventListener("keydown", onKey)
  }, [open])

  return (
    <>
      {open && (
        <button
          type="button"
          aria-label="Close menu"
          tabIndex={-1}
          onClick={() => setOpen(false)}
          className="fixed inset-0 z-20 bg-black/10 motion-safe:animate-[fade_200ms_ease-out]"
        />
      )}
      <nav
        aria-label="Main"
        className={`pointer-events-none fixed inset-x-0 bottom-0 z-30 transition duration-300 ease-out ${typing && !open ? "translate-y-8 opacity-0" : ""}`}
      >
        <div className="app-shell app-gutter safe-bottom">
          <div className="relative flex justify-end pb-5">
            {open && (
              <div
                data-testid="nav-menu"
                className="pointer-events-auto absolute right-0 bottom-[84px] flex w-52 flex-col rounded-[22px] bg-surface p-1.5 shadow-[0_1px_2px_rgb(39_55_57/0.06),0_16px_40px_rgb(39_55_57/0.14)] motion-safe:animate-[settle_220ms_ease-out]"
              >
                {places.map((p) => (
                  <button
                    key={p.key}
                    type="button"
                    onClick={() => navigate(p.path)}
                    className="flex h-[50px] items-center gap-3.5 rounded-2xl px-3.5 text-left text-[16px] text-ink active:bg-sage-wash"
                  >
                    <span className="text-sage">{p.icon}</span>
                    {p.label}
                  </button>
                ))}
              </div>
            )}
            <button
              type="button"
              aria-label={open ? "Close menu" : "Menu"}
              aria-expanded={open}
              data-testid="nav-pebble"
              tabIndex={typing && !open ? -1 : undefined}
              onClick={() => setOpen((o) => !o)}
              className={`flex size-[52px] items-center justify-center rounded-full border border-line/80 bg-surface/90 text-soft shadow-[0_6px_20px_rgb(39_55_57/0.10)] backdrop-blur-xl ${typing && !open ? "" : "pointer-events-auto"}`}
            >
              {open ? <Close /> : <Dots className="size-6" />}
            </button>
          </div>
        </div>
      </nav>
    </>
  )
}

function useTyping() {
  const [typing, setTyping] = useState(false)
  useEffect(() => {
    const isField = (el: EventTarget | null) =>
      el instanceof HTMLTextAreaElement || (el instanceof HTMLInputElement && !["checkbox", "radio", "button", "submit", "date"].includes(el.type))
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
