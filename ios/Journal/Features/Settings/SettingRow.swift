import SwiftUI

/// Where Settings can go: a question's or renewal's own page, and the
/// screens those open (web: /settings/questions/:id, /settings/renewals/:id).
enum SettingsRoute: Hashable {
    case template(Int)
    case renewal(Int)
    case templateMessage(Int)
    case renewalMessage(Int)
    case renewalIdeas(Int)
}

/// A row's one line of state, as a short sentence (never a dotted list):
/// web: lib/settingsStore.ts.
struct SettingState: Equatable {
    let icon: String
    let text: String
    let paused: Bool

    /// Paused on `today`: `until` is the first day it's back.
    static func pausedUntil(_ until: String?, today: DayDate) -> DayDate? {
        until.flatMap(DayDate.init).flatMap { $0 > today ? $0 : nil }
    }

    static func of(_ t: PromptTemplate, today: DayDate) -> SettingState? {
        if let back = pausedUntil(t.pausedUntil, today: today) {
            return SettingState(icon: "pause", text: "Paused until \(back.title)", paused: true)
        }
        if t.kind == .fixed, !(t.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return SettingState(icon: "doc.text", text: "With a message", paused: false)
        }
        return nil
    }

    static func of(_ r: Renewal, today: DayDate) -> SettingState? {
        if let back = pausedUntil(r.pausedUntil, today: today) {
            return SettingState(icon: "pause", text: "Paused until \(back.title)", paused: true)
        }
        let ideas = r.inspirations.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        var extras: [String] = []
        if ideas > 0 { extras.append(ideas == 1 ? "1 idea" : "\(ideas) ideas") }
        if !r.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { extras.append("a message") }
        let with = extras.isEmpty ? "" : ", with " + extras.joined(separator: " and ")
        if r.everyNDays <= 1 {
            return extras.isEmpty ? nil : SettingState(icon: "repeat", text: "Every day\(with)", paused: false)
        }
        var when = ""
        if let next = r.upcoming.first.flatMap(DayDate.init) {
            if next == today {
                when = ", due today"
            } else if next <= today.adding(days: 6) {
                when = ", next on \(next.date.formatted(.dateTime.weekday(.wide)))"
            } else {
                when = ", next on \(next.title)"
            }
        }
        return SettingState(icon: "repeat", text: "Every \(r.everyNDays) days\(when)\(with)", paused: false)
    }
}

/// One question or renewal in the Settings list: its words and at most one
/// line of state; the row opens its own page. A paused one rests: its words
/// step down to soft.
struct SettingRowLabel: View {
    let text: String
    let placeholder: String
    let state: SettingState?
    var fresh = false

    var body: some View {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 4) {
            Text(words.isEmpty ? placeholder : words)
                .font(.serif(17))
                .italic(words.isEmpty)
                .foregroundStyle(words.isEmpty || state?.paused == true ? Color.soft : Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let state {
                Label(state.text, systemImage: state.icon)
                    .font(.system(size: 13))
                    .foregroundStyle(state.paused ? Color.sage : fresh ? Color.dusk : Color.soft)
                    .labelStyle(StateLabelStyle())
            }
        }
        .padding(.vertical, 4)
    }
}

private struct StateLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon.font(.system(size: 11, weight: .medium)).accessibilityHidden(true)
            configuration.title
        }
    }
}
