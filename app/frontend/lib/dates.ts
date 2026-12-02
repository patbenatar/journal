// Calendar days are plain "YYYY-MM-DD" strings in the device's local time.

export function isoDate(d: Date): string {
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, "0")
  const day = String(d.getDate()).padStart(2, "0")
  return `${y}-${m}-${day}`
}

export function todayIso(): string {
  return isoDate(new Date())
}

export function parseIso(iso: string): Date {
  const [y, m, d] = iso.split("-").map(Number)
  return new Date(y, m - 1, d)
}

export function addDays(iso: string, n: number): string {
  const d = parseIso(iso)
  d.setDate(d.getDate() + n)
  return isoDate(d)
}

export function weekday(iso: string): string {
  return parseIso(iso).toLocaleDateString(undefined, { weekday: "long" })
}

export function monthDay(iso: string): string {
  return parseIso(iso).toLocaleDateString(undefined, { month: "long", day: "numeric" })
}

export function monthYear(iso: string): string {
  return parseIso(iso).toLocaleDateString(undefined, { month: "long", year: "numeric" })
}

export function isValidIso(s: string): boolean {
  return /^\d{4}-\d{2}-\d{2}$/.test(s) && isoDate(parseIso(s)) === s
}

export function relativeLabel(iso: string): string | null {
  const today = todayIso()
  if (iso === today) return "Today"
  if (iso === addDays(today, -1)) return "Yesterday"
  return null
}
