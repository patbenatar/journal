import SwiftUI
import UIKit

/// The day's renewals, between the date and the cards (web: the
/// RenewalsSection in DayScreen.tsx).
///
/// One line holds "Renewals" and, to its right, the horizon line that works
/// as the day's progress bar: an empty dot for each renewal, filling left to
/// right. Below are the renewals still to do. Finishing one turns its circle
/// into the mark for that part of the day (a rising sun at dawn, a flower by
/// day, an aura at dusk, a star at night), which glides up to its place on
/// the line while the row folds away. When the last one lands, light runs
/// along the line and that part of the day's finale grows at its end.
///
/// Tapping "Renewals" lists the finished ones too (tap one to undo it); the
/// list stays open, whatever is finished or undone, until it's tapped again.
struct RenewalsSection: View {
    static let space = "renewals"

    /// A change that happens without animating.
    private static var still: Transaction {
        var t = Transaction()
        t.disablesAnimations = true
        return t
    }

    @Bindable var model: DayModel
    /// The page's hour (today's marks follow it).
    let hour: Double

    @Environment(\.dayPalette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Done, with its mark still on the way to the line.
    @State private var inFlight: Set<Int> = []
    /// Done, but its row hasn't folded away yet.
    @State private var leaving: Set<Int> = []
    /// Done, and its mark has left the row with the flight.
    @State private var markHidden: Set<Int> = []
    @State private var flights: [Flight] = []
    /// The slot a mark has just landed in (it pops and ripples).
    @State private var landedSlot: Int?
    /// Where each row's circle is, and the line, in the section's space.
    @State private var boxes: [Int: CGPoint] = [:]
    @State private var line: CGRect = .zero
    /// The finale waits for the light to run along the line first.
    @State private var finaleHeld = false
    @State private var finalePlays = false
    @State private var finaleRun = 0
    @State private var sweepX: CGFloat = 0
    @State private var sweepOpacity: Double = 0
    @State private var sweepPulse = 0
    @State private var glint = 0

    struct Flight: Identifiable, Equatable {
        let id: Int
        let from: CGPoint
        let to: CGPoint
    }

    private var period: DayPeriod {
        if model.isToday { return DayPeriod(hour: hour) }
        return DayPeriod(hour: inkHour)
    }

    /// Today: the page's hour. A past page: when its last renewal was done
    /// (midday if none were).
    private var inkHour: Double {
        if model.isToday { return hour }
        guard let last = model.lastRenewalAt else { return 12 }
        let c = Calendar.current.dateComponents([.hour, .minute], from: last)
        return Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
    }

    private var ink: RenewalInk { RenewalInk.of(period, dark: scheme == .dark, hour: inkHour) }

    /// Marks resting on the line (not those still in the air).
    private var shownDone: Int { model.renewals.filter { $0.done && !inFlight.contains($0.id) }.count }

    private var everythingLanded: Bool { model.allRenewalsDone && inFlight.isEmpty }

    /// Where slot `k` of `n` sits along the line (0–1). The marks and the
    /// finale (at 0.92) share the line in equal steps, however many there are.
    static func slotX(_ k: Int, _ n: Int) -> CGFloat {
        0.92 * CGFloat(k + 1) / CGFloat(n + 1)
    }

    /// How far the lit part of the line reaches: to the last filled slot,
    /// all the way once everything is done.
    static func lit(_ done: Int, _ n: Int) -> CGFloat {
        done == 0 ? 0 : done >= n ? 1 : slotX(done - 1, n)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                header
                horizonLine
                    .frame(height: 26)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { line = $0 }
            }
            VStack(spacing: 0) {
                ForEach(visibleRenewals) { renewal in
                    row(renewal)
                        .transition(.opacity)
                }
            }
        }
        .coordinateSpace(.named(Self.space))
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(flights) { flight in
                    // A short trail of fading copies follows the mark.
                    ForEach(Array((1...4).reversed()), id: \.self) { ghost in
                        FlyingMark(period: period, ink: ink, from: flight.from, to: flight.to, ghost: ghost)
                    }
                    FlyingMark(period: period, ink: ink, from: flight.from, to: flight.to, ghost: 0) { landed(flight.id) }
                }
            }
            .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("renewals")
    }

    private var visibleRenewals: [EntryRenewal] {
        model.renewals.filter { !$0.done || model.renewalsExpanded || leaving.contains($0.id) }
    }

    // MARK: The header and the line

    private var header: some View {
        Button {
            Motion.animate(reduceMotion, Motion.gentle) { model.renewalsExpanded.toggle() }
        } label: {
            HStack(spacing: 6) {
                Text("Renewals")
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(model.renewalsExpanded ? 180 : 0))
            }
            .font(.system(size: 14, weight: .light))
            .foregroundStyle(palette.soft)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Renewals")
        .accessibilityValue(model.renewalsExpanded ? "Showing all" : "Showing what's left")
        .accessibilityHint(model.renewalsExpanded ? "Hides the finished ones" : "Shows the finished ones too")
        .accessibilityIdentifier("renewals-toggle")
    }

    private var horizonLine: some View {
        GeometryReader { geo in
            let w = geo.size.width, y = geo.size.height / 2, n = model.renewals.count
            let lit = Self.lit(shownDone, n)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(ink.line.opacity(0.4))
                    .frame(width: w, height: 1)
                    .position(x: w / 2, y: y)
                Capsule()
                    .fill(LinearGradient(stops: [.init(color: ink.line.opacity(0), location: 0), .init(color: ink.line, location: 0.18),
                                                 .init(color: ink.line, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(w * lit, 0.5), height: 2)
                    .shadow(color: ink.glow, radius: 4)
                    .opacity(lit > 0 ? 1 : 0)
                    .position(x: w * lit / 2, y: y)
                    .animation(reduceMotion ? nil : .timingCurve(0.3, 0.7, 0.2, 1, duration: 0.6), value: lit)
                Capsule()
                    .fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: 30))
                    .frame(width: 60, height: 7)
                    .position(x: w * sweepX, y: y)
                    .opacity(sweepOpacity)
                ForEach(0..<n, id: \.self) { k in
                    slot(k, of: n)
                        .position(x: w * Self.slotX(k, n), y: y)
                }
                if everythingLanded && !finaleHeld {
                    RenewalFinale(period: period, ink: ink, animate: finalePlays) {
                        if !reduceMotion { glint += 1 }
                    }
                    .id("\(finaleRun)-\(period.rawValue)")
                    .position(x: w * 0.92, y: y)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.renewalsDone) of \(model.renewals.count) renewals done")
        .accessibilityValue(everythingLanded && !finaleHeld ? "All done" : "")
        .accessibilityIdentifier("renewals-line")
    }

    @ViewBuilder
    private func slot(_ k: Int, of n: Int) -> some View {
        if k < shownDone {
            SlotMark(period: period, ink: ink, index: k, landing: landedSlot == k && !reduceMotion,
                     sweepPulse: sweepPulse, glint: period == .night ? glint : 0)
        } else {
            Circle()
                .fill(palette.base)
                .overlay(Circle().strokeBorder(palette.faint, lineWidth: 1.2))
                .frame(width: 7, height: 7)
        }
    }

    // MARK: Rows

    private func row(_ renewal: EntryRenewal) -> some View {
        Button { tap(renewal) } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .strokeBorder(palette.faint, lineWidth: 1.5)
                        .scaleEffect(renewal.done ? 0.2 : 1)
                        .opacity(renewal.done ? 0 : 1)
                    if renewal.done && !markHidden.contains(renewal.id) {
                        // The mark sits where the circle was, at the circle's size.
                        RenewalMark(period: period, ink: ink, size: 22)
                            .transition(.modifier(active: Pop(t: 0), identity: Pop(t: 1)))
                    }
                }
                .frame(width: 22, height: 22)
                .onGeometryChange(for: CGPoint.self) { proxy in
                    let f = proxy.frame(in: .named(Self.space))
                    return CGPoint(x: f.midX, y: f.midY)
                } action: { boxes[renewal.id] = $0 }

                HStack(spacing: 7) {
                    Text(renewal.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if renewal.occasional { OccasionalSparkle(color: ink.line) }
                }
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(renewal.done ? palette.soft : palette.ink)
                Spacer(minLength: 0)
            }
            .frame(height: 42)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(inFlight.contains(renewal.id) || leaving.contains(renewal.id))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(renewal.occasional ? "\(renewal.name), now and then" : renewal.name)
        .accessibilityValue(renewal.done ? "Done" : "Not done yet")
        .accessibilityHint(renewal.done ? "Undoes it" : "Marks it done")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("renewal-\(renewal.id)")
    }

    // MARK: Finishing and undoing

    private func tap(_ renewal: EntryRenewal) {
        if renewal.done {
            Motion.animate(reduceMotion, Motion.gentle) {
                model.setRenewal(renewal.id, done: false)
                finalePlays = false
            }
        } else {
            complete(renewal)
        }
    }

    private func complete(_ renewal: EntryRenewal) {
        let id = renewal.id, n = model.renewals.count
        let slot = model.renewalsDone
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        if reduceMotion {
            Motion.animate(true) { model.setRenewal(id, done: true) }
            if model.allRenewalsDone { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            return
        }

        let still = Self.still
        withTransaction(still) {
            inFlight.insert(id)
            leaving.insert(id)
        }
        // The circle shrinks away and the mark pops into its place.
        withAnimation(.spring(duration: 0.42, bounce: 0.5)) { model.setRenewal(id, done: true) }

        Task {
            try? await Task.sleep(for: .seconds(0.3))
            let from = boxes[id] ?? CGPoint(x: 11, y: line.maxY + 21)
            let to = CGPoint(x: line.minX + line.width * Self.slotX(slot, n), y: line.midY)
            let keepRow = model.renewalsExpanded
            withTransaction(Self.still) {
                // Open list: the row keeps its mark and a copy flies.
                if !keepRow { markHidden.insert(id) }
                flights.append(Flight(id: id, from: from, to: to))
            }
            try? await Task.sleep(for: .seconds(0.12))
            if model.renewalsExpanded {
                withTransaction(Self.still) { _ = leaving.remove(id) }
            } else {
                withAnimation(.timingCurve(0.3, 0.7, 0.2, 1, duration: 0.45)) { _ = leaving.remove(id) }
            }
        }
    }

    /// A mark reached the line: it settles into its slot with a pop and a
    /// ripple, and the lit line reaches out to it.
    private func landed(_ id: Int) {
        guard inFlight.contains(id) else { return }
        landedSlot = shownDone
        let finishesTheDay = model.allRenewalsDone && inFlight == [id]
        if finishesTheDay { finaleHeld = true }
        inFlight.remove(id)
        markHidden.remove(id)
        Task {
            // Let the trail catch up before it goes.
            try? await Task.sleep(for: .seconds(0.2))
            flights.removeAll { $0.id == id }
        }
        if finishesTheDay { Task { await playFinale() } }
    }

    /// Light runs along the line, each mark answering as it passes, then
    /// that part of the day's finale.
    private func playFinale() async {
        try? await Task.sleep(for: .seconds(0.25))
        sweepX = 0
        withAnimation(.easeIn(duration: 0.12)) { sweepOpacity = 1 }
        withAnimation(.easeInOut(duration: 0.9)) { sweepX = 0.92 }
        sweepPulse += 1
        try? await Task.sleep(for: .seconds(0.75))
        withAnimation(.easeOut(duration: 0.15)) { sweepOpacity = 0 }
        guard model.allRenewalsDone else {
            finaleHeld = false
            return
        }
        finalePlays = true
        finaleRun += 1
        finaleHeld = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// The mark popping into a row's circle: it swells past its size with a
/// little turn, then settles.
private struct Pop: ViewModifier {
    let t: CGFloat
    func body(content: Content) -> some View {
        content
            .scaleEffect(t)
            .rotationEffect(.degrees(-40 * (1 - t)))
    }
}

/// A mark resting on the line. It pops and ripples as it lands, swells as
/// the finale's light passes over it, and at night glints once when the
/// crescent has risen.
private struct SlotMark: View {
    let period: DayPeriod
    let ink: RenewalInk
    let index: Int
    let landing: Bool
    let sweepPulse: Int
    let glint: Int

    @State private var scale: CGFloat
    @State private var ripple: CGFloat = 0

    init(period: DayPeriod, ink: RenewalInk, index: Int, landing: Bool, sweepPulse: Int, glint: Int) {
        self.period = period
        self.ink = ink
        self.index = index
        self.landing = landing
        self.sweepPulse = sweepPulse
        self.glint = glint
        _scale = State(initialValue: landing ? 0.4 : 1)
    }

    var body: some View {
        ZStack {
            if landing {
                Circle()
                    .stroke(ink.line, lineWidth: 1.5)
                    .frame(width: 22, height: 22)
                    .scaleEffect(0.6 + 1.8 * ripple)
                    .opacity(0.9 * (1 - ripple))
            }
            RenewalMark(period: period, ink: ink, size: 18)
                .scaleEffect(scale)
                .keyframeAnimator(initialValue: CGFloat(1), trigger: sweepPulse) { content, value in
                    content.scaleEffect(value)
                } keyframes: { _ in
                    KeyframeTrack {
                        LinearKeyframe(1, duration: 0.09 + Double(index) * 0.19)
                        CubicKeyframe(1.45, duration: 0.19)
                        CubicKeyframe(1, duration: 0.19)
                    }
                }
                .keyframeAnimator(initialValue: Glint(), trigger: glint) { content, value in
                    content.scaleEffect(value.scale).rotationEffect(.degrees(value.angle))
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        LinearKeyframe(1, duration: Double(index) * 0.12)
                        CubicKeyframe(1.3, duration: 0.35)
                        CubicKeyframe(1, duration: 0.35)
                    }
                    KeyframeTrack(\.angle) {
                        LinearKeyframe(0, duration: Double(index) * 0.12)
                        LinearKeyframe(90, duration: 0.7)
                    }
                }
        }
        .frame(width: 22, height: 22)
        .onAppear {
            guard landing else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.5)) { scale = 1 }
            withAnimation(.easeOut(duration: 0.8)) { ripple = 1 }
        }
    }

    struct Glint: Equatable {
        var scale: CGFloat = 1
        var angle: Double = 0
    }
}

/// A mark (or one of its trailing copies) gliding along an arc from a row's
/// circle up to its slot on the line: it leaves at the circle's size,
/// swells a little at the top of the arc and settles to the slot's size.
private struct FlyingMark: View {
    let period: DayPeriod
    let ink: RenewalInk
    let from: CGPoint
    let to: CGPoint
    /// 0 is the mark itself; 1–4 are the fading copies behind it.
    let ghost: Int
    var onLanded: () -> Void = {}

    @State private var t: CGFloat = 0

    var body: some View {
        RenewalMark(period: period, ink: ink, size: 18)
            .modifier(ArcFlight(t: t, from: from, to: to))
            .opacity(ghost == 0 ? 1 : 0.5 - Double(ghost) * 0.1)
            .blur(radius: CGFloat(ghost) * 0.4)
            .onAppear {
                withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.7).delay(Double(ghost) * 0.028),
                              completionCriteria: .logicallyComplete) {
                    t = 1
                } completion: {
                    onLanded()
                }
            }
    }
}

/// Places a view along a curved path (a quadratic Bézier that lifts above
/// the higher end) at progress `t`.
private struct ArcFlight: ViewModifier, Animatable {
    var t: CGFloat
    let from: CGPoint
    let to: CGPoint

    nonisolated var animatableData: CGFloat {
        get { t }
        set { t = newValue }
    }

    func body(content: Content) -> some View {
        let lift: CGFloat = 54
        let control = CGPoint(x: (from.x + to.x) / 2 + (to.x - from.x) * 0.15, y: min(from.y, to.y) - lift)
        let u = 1 - t
        let x = u * u * from.x + 2 * u * t * control.x + t * t * to.x
        let y = u * u * from.y + 2 * u * t * control.y + t * t * to.y
        let start: CGFloat = 22.0 / 18.0
        let scale = start + (1 - start) * t + sin(t * .pi) * 0.35
        return content
            .scaleEffect(scale)
            .position(x: x, y: y)
    }
}
