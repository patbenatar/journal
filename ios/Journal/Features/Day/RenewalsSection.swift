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
/// A renewal with a message (words to read, from Settings) shows a small
/// page after its name: its circle still finishes it, and anywhere else on
/// the row opens the message in a sheet, whose title has the same circle.
/// Finishing it there sends the mark up from the sheet as the sheet goes.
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
    /// The renewal whose message is open.
    @State private var reading: Reading?

    struct Reading: Identifiable { let id: Int }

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
        .sheet(item: $reading) { item in
            if let renewal = model.renewals.first(where: { $0.id == item.id }) {
                RenewalMessageSheet(renewal: renewal, flights: flights,
                                    toggle: { from in tap(renewal, fromSheet: from) },
                                    close: { reading = nil })
                    .environment(\.dayPalette, palette)
                    .environment(\.horizonLook, look)
            }
        }
    }

    private var visibleRenewals: [EntryRenewal] {
        model.renewals.filter { !$0.done || model.renewalsExpanded || leaving.contains($0.id) }
    }

    @ViewBuilder
    private func row(_ renewal: EntryRenewal) -> some View {
        let key = HorizonKey.renewal(renewal.id)
        if renewal.message != nil {
            // The circle finishes it; the rest of the row opens its message.
            HStack(alignment: .top, spacing: 14) {
                Button { tap(renewal) } label: {
                    circle(renewal)
                        .padding(10)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .padding(-10)
                .disabled(flights.inFlight.contains(key) || leaving.contains(renewal.id))
                .accessibilityLabel(label(renewal))
                .accessibilityValue(renewal.done ? "Done" : "Not done yet")
                .accessibilityHint(renewal.done ? "Undoes it" : "Marks it done")
                .accessibilityIdentifier("renewal-\(renewal.id)")

                Button { reading = Reading(id: renewal.id) } label: {
                    HStack(spacing: 0) {
                        text(renewal)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Read: \(renewal.name)")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("renewal-open-\(renewal.id)")
            }
            .padding(.vertical, renewal.inspiration == nil ? 0 : 9)
            .frame(minHeight: 42)
        } else {
            Button { tap(renewal) } label: {
                // Top-aligned, so with an idea below the name the circle stays with the name.
                HStack(alignment: .top, spacing: 14) {
                    circle(renewal)
                    text(renewal)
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
    }

    private func circle(_ renewal: EntryRenewal) -> some View {
        let key = HorizonKey.renewal(renewal.id)
        return RenewalCircle(done: renewal.done, markHidden: flights.markHidden.contains(key))
            .onGeometryChange(for: CGPoint.self) { proxy in
                let f = proxy.frame(in: .named(DayPage.space))
                return CGPoint(x: f.midX, y: f.midY)
            } action: { flights.boxes[key] = $0 }
    }

    private func text(_ renewal: EntryRenewal) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Text(renewal.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if renewal.occasional { OccasionalSparkle(color: look.ink.line) }
                if renewal.message != nil {
                    Image(systemName: "doc.text")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.accent.opacity(0.8))
                        .accessibilityIdentifier("renewal-has-message-\(renewal.id)")
                }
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
    }

    private func label(_ renewal: EntryRenewal) -> String {
        let name = renewal.occasional ? "\(renewal.name), now and then" : renewal.name
        return renewal.inspiration.map { "\(name). \($0)" } ?? name
    }

    /// `fromSheet`: ticked in its message sheet, whose circle is there on screen.
    private func tap(_ renewal: EntryRenewal, fromSheet: CGPoint? = nil) {
        if renewal.done {
            Motion.animate(reduceMotion, Motion.gentle) { model.setRenewal(renewal.id, done: false) }
        } else {
            complete(renewal, fromSheet: fromSheet)
        }
    }

    private func complete(_ renewal: EntryRenewal, fromSheet: CGPoint? = nil) {
        let id = renewal.id
        if !reduceMotion { withTransaction(HorizonFlights.still) { _ = leaving.insert(id) } }
        flights.finish(.renewal(id), model: model, reduceMotion: reduceMotion,
                       from: fromSheet.map { point in { @MainActor () -> CGPoint? in flights.onPage(point) } },
                       // Open list: the row keeps its mark and a copy flies.
                       // From the sheet, the mark leaves the sheet's circle.
                       hideMark: { fromSheet != nil || !model.renewalsExpanded },
                       markDone: { model.setRenewal(id, done: true) },
                       launched: {
                           // The sheet goes as the mark takes off.
                           if fromSheet != nil { reading = nil }
                           Task {
                               try? await Task.sleep(for: .seconds(0.12))
                               if model.renewalsExpanded {
                                   withTransaction(HorizonFlights.still) { _ = leaving.remove(id) }
                               } else {
                                   withAnimation(.timingCurve(0.3, 0.7, 0.2, 1, duration: 0.45)) { _ = leaving.remove(id) }
                               }
                           }
                       })
        // With Reduce Motion nothing flies; the sheet just goes.
        if fromSheet != nil && reduceMotion { reading = nil }
    }
}

/// A renewal's circle: empty, or the mark for that part of the day.
struct RenewalCircle: View {
    let done: Bool
    var markHidden = false

    @Environment(\.dayPalette) private var palette
    @Environment(\.horizonLook) private var look

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(palette.faint, lineWidth: 1.5)
                .scaleEffect(done ? 0.2 : 1)
                .opacity(done ? 0 : 1)
            if done && !markHidden {
                // The mark sits where the circle was, at the circle's size.
                RenewalMark(period: look.period, ink: look.ink, size: 22)
                    .transition(.modifier(active: MarkPop(t: 0), identity: MarkPop(t: 1)))
            }
        }
        .frame(width: 22, height: 22)
    }
}

/// A renewal's message over the page (web: MessageSheet in
/// components/Renewals.tsx). Its title has the row's own circle, so it's
/// finished the same way; the mark then flies up from here as the sheet goes.
struct RenewalMessageSheet: View {
    let renewal: EntryRenewal
    let flights: HorizonFlights
    /// Ticks or unticks it; given where the circle is on screen.
    let toggle: (CGPoint) -> Void
    let close: () -> Void

    @Environment(\.dayPalette) private var palette
    @State private var circleAt: CGPoint = .zero

    var body: some View {
        let key = HorizonKey.renewal(renewal.id)
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Button { toggle(circleAt) } label: {
                    RenewalCircle(done: renewal.done, markHidden: flights.markHidden.contains(key))
                        .onGeometryChange(for: CGPoint.self) { proxy in
                            let f = proxy.frame(in: .global)
                            return CGPoint(x: f.midX, y: f.midY)
                        } action: { circleAt = $0 }
                        .padding(10)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .padding(-10)
                .padding(.top, 1)
                .disabled(flights.inFlight.contains(key))
                .accessibilityLabel(renewal.name)
                .accessibilityValue(renewal.done ? "Done" : "Not done yet")
                .accessibilityHint(renewal.done ? "Undoes it" : "Marks it done")
                .accessibilityIdentifier("renewal-sheet-done")

                VStack(alignment: .leading, spacing: 2) {
                    Text(renewal.name)
                        .font(.system(size: 19))
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let idea = renewal.inspiration {
                        Text(idea).font(.system(size: 13.5, weight: .light)).foregroundStyle(palette.soft)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.soft)
                    .frame(width: 30, height: 30)
                    .background(palette.base, in: .circle)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("renewal-sheet-close")
            }
            .padding(.horizontal, 24)
            .padding(.top, 26)
            .padding(.bottom, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }

            ScrollView {
                MessageText(text: renewal.message ?? "")
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
                    .accessibilityIdentifier("renewal-message")
            }
        }
        .frame(maxWidth: Column.width)
        .frame(maxWidth: .infinity)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(palette.surface)
        // A container, so its circle and close button keep their own ids.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("renewal-sheet")
    }
}
