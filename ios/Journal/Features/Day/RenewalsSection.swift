import SwiftUI

/// The day's renewals, between the horizon line and the cards (web: the
/// renewals list in components/Renewals.tsx).
///
/// The renewals still to do are listed; tapping the line (see `HorizonLine`)
/// lists the finished ones too (tap one to undo it), and the list stays open,
/// whatever is finished or undone, until the line is tapped again. Finishing
/// one turns its circle into the mark for that part of the day, which glides
/// up to its place on the line while the row folds away.
///
/// The rows sit 10pt in, so their circles share a left edge with the
/// question cards' circles.
struct RenewalsSection: View {
    /// How far in the rows sit: the cards reach 10pt into the page's gutter
    /// and carry 20pt of padding, so their circles start 10pt in.
    static let inset: CGFloat = 10

    @Bindable var model: DayModel
    let flights: HorizonFlights

    @Environment(\.dayPalette) private var palette
    @Environment(\.horizonLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Done, but its row hasn't folded away yet.
    @State private var leaving: Set<Int> = []

    var body: some View {
        VStack(spacing: 0) {
            ForEach(visibleRenewals) { renewal in
                row(renewal)
                    .transition(.opacity)
            }
        }
        .padding(.leading, Self.inset)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("renewals")
    }

    private var visibleRenewals: [EntryRenewal] {
        model.renewals.filter { !$0.done || model.renewalsExpanded || leaving.contains($0.id) }
    }

    private func row(_ renewal: EntryRenewal) -> some View {
        let key = HorizonKey.renewal(renewal.id)
        return Button { tap(renewal) } label: {
            // Top-aligned, so with an idea below the name the circle stays with the name.
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    Circle()
                        .strokeBorder(palette.faint, lineWidth: 1.5)
                        .scaleEffect(renewal.done ? 0.2 : 1)
                        .opacity(renewal.done ? 0 : 1)
                    if renewal.done && !flights.markHidden.contains(key) {
                        // The mark sits where the circle was, at the circle's size.
                        RenewalMark(period: look.period, ink: look.ink, size: 22)
                            .transition(.modifier(active: MarkPop(t: 0), identity: MarkPop(t: 1)))
                    }
                }
                .frame(width: 22, height: 22)
                .onGeometryChange(for: CGPoint.self) { proxy in
                    let f = proxy.frame(in: .named(DayPage.space))
                    return CGPoint(x: f.midX, y: f.midY)
                } action: { flights.boxes[key] = $0 }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(renewal.name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if renewal.occasional { OccasionalSparkle(color: look.ink.line) }
                    }
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(renewal.done ? palette.soft : palette.ink)
                    .frame(minHeight: 22)
                    // The idea picked for the day: the name's light face, smaller and softer.
                    if let idea = renewal.inspiration {
                        Text(idea)
                            .font(.system(size: 13.5, weight: .light))
                            .foregroundStyle(palette.soft)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("renewal-idea-\(renewal.id)")
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, renewal.inspiration == nil ? 0 : 9)
            .frame(minHeight: 42)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(flights.inFlight.contains(key) || leaving.contains(renewal.id))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(renewal))
        .accessibilityValue(renewal.done ? "Done" : "Not done yet")
        .accessibilityHint(renewal.done ? "Undoes it" : "Marks it done")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("renewal-\(renewal.id)")
    }

    private func label(_ renewal: EntryRenewal) -> String {
        let name = renewal.occasional ? "\(renewal.name), now and then" : renewal.name
        return renewal.inspiration.map { "\(name). \($0)" } ?? name
    }

    private func tap(_ renewal: EntryRenewal) {
        if renewal.done {
            Motion.animate(reduceMotion, Motion.gentle) { model.setRenewal(renewal.id, done: false) }
        } else {
            complete(renewal)
        }
    }

    private func complete(_ renewal: EntryRenewal) {
        let id = renewal.id
        if !reduceMotion { withTransaction(HorizonFlights.still) { _ = leaving.insert(id) } }
        flights.finish(.renewal(id), model: model, reduceMotion: reduceMotion,
                       // Open list: the row keeps its mark and a copy flies.
                       hideMark: { !model.renewalsExpanded },
                       markDone: { model.setRenewal(id, done: true) },
                       launched: {
                           Task {
                               try? await Task.sleep(for: .seconds(0.12))
                               if model.renewalsExpanded {
                                   withTransaction(HorizonFlights.still) { _ = leaving.remove(id) }
                               } else {
                                   withAnimation(.timingCurve(0.3, 0.7, 0.2, 1, duration: 0.45)) { _ = leaving.remove(id) }
                               }
                           }
                       })
    }
}
