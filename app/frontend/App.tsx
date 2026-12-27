import { useEffect, useState } from "react"
import { api, setCsrfToken, type Me } from "./lib/api"
import { todayIso } from "./lib/dates"
import { navigate, parse, usePathname } from "./lib/router"
import { SaveIndicator } from "./components/SaveIndicator"
import { NavMenu } from "./components/NavMenu"
import { DayScreen } from "./screens/DayScreen"
import { HistoryScreen } from "./screens/HistoryScreen"
import { SettingsScreen } from "./screens/SettingsScreen"
import { QuestionDetail, RenewalDetail } from "./screens/SettingsDetail"

export function App() {
  const [me, setMe] = useState<Me | null>(null)
  const [bootError, setBootError] = useState(false)
  const today = useToday()
  const route = parse(usePathname())

  // Boot: load the account and keep its time zone in step with this device,
  // so the server's idea of "today" matches the user's.
  useEffect(() => {
    ;(async () => {
      try {
        let current = await api.get<Me>("/api/me")
        setCsrfToken(current.csrf_token)
        const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
        if (zone && zone !== current.time_zone) {
          current = { ...current, ...(await api.patch<Me>("/api/me", { user: { time_zone: zone } })) }
        }
        setMe(current)
      } catch {
        setBootError(true)
      }
    })()
  }, [])

  if (bootError) {
    return (
      <div className="app-shell app-gutter safe-top pt-28">
        <p className="font-serif text-[22px] font-light">Your journal didn't load.</p>
        <p className="mt-2 text-[15px] text-soft">Check your connection, then try again.</p>
        <button type="button" className="btn-primary mt-8 w-auto px-7" onClick={() => window.location.reload()}>Try again</button>
      </div>
    )
  }
  if (!me) return null

  let screen
  switch (route.name) {
    case "today":
      screen = <DayScreen key={today} date={today} />
      break
    case "day":
      screen = <DayScreen key={route.date} date={route.date} />
      break
    case "history":
      screen = <HistoryScreen />
      break
    case "settings":
      screen = <SettingsScreen me={me} onMeChange={setMe} />
      break
    case "settingsQuestion":
      screen = <QuestionDetail key={route.id} id={route.id} />
      break
    case "settingsRenewal":
      screen = <RenewalDetail key={route.id} id={route.id} />
      break
    default:
      navigate("/", { replace: true })
      screen = null
  }

  return (
    <>
      <SaveIndicator />
      {screen}
      <NavMenu />
    </>
  )
}

// Re-evaluates "today" when the app returns to the foreground (a home-screen
// app can stay open across midnight).
function useToday() {
  const [today, setToday] = useState(todayIso())
  useEffect(() => {
    const check = () => setToday(todayIso())
    document.addEventListener("visibilitychange", check)
    const t = window.setInterval(check, 60_000)
    return () => {
      document.removeEventListener("visibilitychange", check)
      window.clearInterval(t)
    }
  }, [])
  return today
}
