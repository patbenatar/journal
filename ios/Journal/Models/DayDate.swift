import Foundation

/// A calendar day as the API names it ("2026-12-06"). Kept as a plain
/// year/month/day so no time zone can shift it to the day before.
struct DayDate: Hashable, Comparable, Sendable, Identifiable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    init?(_ iso: String) {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        (year, month, day) = (parts[0], parts[1], parts[2])
    }

    init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        (year, month, day) = (c.year!, c.month!, c.day!)
    }

    var id: String { iso }
    var description: String { iso }
    var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Noon on this day in the current calendar (safe from DST edges).
    var date: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func adding(days: Int) -> DayDate {
        DayDate(Calendar.current.date(byAdding: .day, value: days, to: date)!)
    }

    /// Whole days from this one to `other` (negative if it's earlier).
    func days(until other: DayDate) -> Int {
        Calendar.current.dateComponents([.day], from: date, to: other.date).day ?? 0
    }

    static func < (a: DayDate, b: DayDate) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    /// "Sunday, December 6"
    var title: String { date.formatted(.dateTime.weekday(.wide).month(.wide).day()) }
    /// "December 2026"
    var monthTitle: String { date.formatted(.dateTime.month(.wide).year()) }
    /// "Sun"
    var shortWeekday: String { date.formatted(.dateTime.weekday(.abbreviated)) }
}
