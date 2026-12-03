// Time of day drives the horizon glow and the greeting.
export type Phase = "dawn" | "day" | "dusk" | "night"

export function phase(d = new Date()): Phase {
  const h = d.getHours()
  if (h >= 5 && h < 10) return "dawn"
  if (h >= 10 && h < 17) return "day"
  if (h >= 17 && h < 21) return "dusk"
  return "night"
}

export function greeting(d = new Date()): string {
  const h = d.getHours()
  if (h >= 4 && h < 12) return "Good morning"
  if (h >= 12 && h < 17) return "Good afternoon"
  return "Good evening"
}

// Keeps <html data-time> current so the CSS horizon follows the clock.
export function syncPhase() {
  const apply = () => (document.documentElement.dataset.time = phase())
  apply()
  window.setInterval(apply, 60_000)
  document.addEventListener("visibilitychange", apply)
}
