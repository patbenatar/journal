import SwiftUI

/// Settings: pause a question or renewal for a few days. While it's paused
/// today's page leaves it out (unless it's already answered or done); it's
/// still there for ChatGPT. The days can be changed, or it can be resumed,
/// which brings it back to today's page at once.
struct PauseControl: View {
    /// Paused until this day (the first it's back), or nil.
    let pausedUntil: String?
    let today: DayDate
    /// "question" or "renewal".
    let what: String
    /// For accessibility identifiers ("template-3", "renewal-41").
    let id: String
    /// Days to pause for from today, or nil to resume.
    let onChange: (Int?) -> Void

    @State private var choosing = false
    @State private var days = 3

    private var back: DayDate? {
        pausedUntil.flatMap(DayDate.init).flatMap { $0 > today ? $0 : nil }
    }

    var body: some View {
        if let back {
            let left = today.days(until: back)
            VStack(alignment: .leading, spacing: 6) {
                Stepper(value: Binding(get: { left }, set: { onChange($0) }), in: 1...SettingsModel.maxPauseDays) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(left == 1 ? "Paused for 1 day" : "Paused for \(left) days").foregroundStyle(Color.ink)
                        Text("Back on \(back.title)").font(.system(size: 13)).foregroundStyle(Color.soft)
                    }
                }
                .accessibilityIdentifier("\(id)-pause-days")
                Button("Resume now") { onChange(nil) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 15))
                    .accessibilityIdentifier("\(id)-resume")
            }
        } else if choosing {
            VStack(alignment: .leading, spacing: 8) {
                Text("Leave this \(what) off your pages for a while. Anything you've already written stays.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.soft)
                Stepper(value: $days, in: 1...SettingsModel.maxPauseDays) {
                    Text(days == 1 ? "Pause for 1 day" : "Pause for \(days) days").foregroundStyle(Color.ink)
                }
                .accessibilityIdentifier("\(id)-pause-days")
                HStack(spacing: 20) {
                    Button("Cancel") { choosing = false }
                        .foregroundStyle(Color.soft)
                    Button("Pause") {
                        choosing = false
                        onChange(days)
                    }
                    .fontWeight(.medium)
                    .accessibilityIdentifier("\(id)-pause-confirm")
                }
                .buttonStyle(.borderless)
                .font(.system(size: 15))
            }
        } else {
            // Borderless, so only the button acts, not the whole row.
            Button {
                days = 3
                choosing = true
            } label: {
                Label("Pause for a few days", systemImage: "pause")
                    .font(.system(size: 15))
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("\(id)-pause")
        }
    }
}
