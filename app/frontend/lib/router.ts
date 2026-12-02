// A tiny History-API router: the app only has a handful of screens.
import { useSyncExternalStore } from "react"
import { isValidIso } from "./dates"

export type Route =
  | { name: "today" }
  | { name: "day"; date: string }
  | { name: "history" }
  | { name: "settings" }
  | { name: "notFound" }

export function parse(pathname: string): Route {
  if (pathname === "/" || pathname === "") return { name: "today" }
  const day = pathname.match(/^\/day\/(\d{4}-\d{2}-\d{2})\/?$/)
  if (day && isValidIso(day[1])) return { name: "day", date: day[1] }
  if (pathname.replace(/\/$/, "") === "/history") return { name: "history" }
  if (pathname.replace(/\/$/, "") === "/settings") return { name: "settings" }
  return { name: "notFound" }
}

const EVENT = "journal:navigate"

export function navigate(path: string, { replace = false } = {}) {
  if (path === window.location.pathname) return
  if (replace) window.history.replaceState(null, "", path)
  else window.history.pushState(null, "", path)
  window.dispatchEvent(new Event(EVENT))
  window.scrollTo(0, 0)
}

function subscribe(cb: () => void) {
  window.addEventListener("popstate", cb)
  window.addEventListener(EVENT, cb)
  return () => {
    window.removeEventListener("popstate", cb)
    window.removeEventListener(EVENT, cb)
  }
}

export function usePathname(): string {
  return useSyncExternalStore(subscribe, () => window.location.pathname)
}

export function dayPath(date: string) {
  return `/day/${date}`
}
