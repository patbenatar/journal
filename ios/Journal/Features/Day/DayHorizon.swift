import SwiftUI
import UIKit

// The day's horizon line (web: components/Horizon.tsx). One line under the
// date holds a place for every renewal on the page and every question (the
// notes card isn't on it). Finishing a renewal, or answering a question and
// letting it rest, turns its circle into the mark for that part of the day
// (a rising sun at dawn, a flower by day, an aura at dusk, a star at night);
// a copy glides up to the next place on the line. When the last one lands,
// light runs along the line and that part of the day's finale grows at its
// end. If the page has renewals, tapping the line shows the finished ones.

/// The page's coordinate space: the line, the circles and the flights are
/// all measured in it.
enum DayPage {
    static let space = "day-page"
}

/// How the day's marks look: the part of the day and its colours. Today
/// follows the page's hour; a past page, when its last item was finished.
struct HorizonLook: Equatable, Sendable {
    var period: DayPeriod
    var ink: RenewalInk
    var hour: Double

    init(hour: Double, dark: Bool) {
        self.hour = hour
        period = DayPeriod(hour: hour)
        ink = RenewalInk.of(period, dark: dark, hour: hour)
    }

    @MainActor
    static func of(_ model: DayModel, hour: Double, dark: Bool) -> HorizonLook {
        if model.isToday { return HorizonLook(hour: hour, dark: dark) }
        guard let last = model.lastCompletedAt else { return HorizonLook(hour: 12, dark: dark) }
        let c = Calendar.current.dateComponents([.hour, .minute], from: last)
        return HorizonLook(hour: Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60, dark: dark)
    }
}

extension EnvironmentValues {
    @Entry var horizonLook: HorizonLook = HorizonLook(hour: 23, dark: false)
    @Entry var horizonFlights: HorizonFlights? = nil
}

/// Marks on their way to the line, and the finale's moments. Shared by the
/// renewal rows, the question cards and the line, which live in different
/// parts of the page.
@MainActor
@Observable
final class HorizonFlights {
    struct Flight: Identifiable, Equatable {
        let id: HorizonKey
        let from: CGPoint
        let to: CGPoint
        /// The size of the mark it leaves (a folded question's is smaller).
        let fromSize: CGFloat
    }

    /// Done, with its mark still on the way to the line.
    var inFlight: Set<HorizonKey> = []
    /// Done, and its mark has left its circle with the flight (a renewal row
    /// that's folding away).
    var markHidden: Set<HorizonKey> = []
    var flights: [Flight] = []
    /// The slot a mark has just landed in (it pops and ripples).
    var landedSlot: Int?
    /// The finale waits for the light to run along the line first.
    var finaleHeld = false
    var finalePlays = false
    var finaleRun = 0
    var sweepX: CGFloat = 0
    var sweepOpacity: Double = 0
    var sweepPulse = 0
    var glint = 0
    /// Where each circle is, and the line, in the page's space.
    @ObservationIgnored var boxes: [HorizonKey: CGPoint] = [:]
    @ObservationIgnored var line: CGRect = .zero
    /// Where the page's space starts on screen, for a flight that leaves from
    /// outside the page (a renewal's message sheet).
    @ObservationIgnored var pageOrigin: CGPoint = .zero

    /// A point on screen in the page's space.
    func onPage(_ global: CGPoint) -> CGPoint {
        CGPoint(x: global.x - pageOrigin.x, y: global.y - pageOrigin.y)
    }

    static var still: Transaction {
        var t = Transaction()
        t.disablesAnimations = true
        return t
    }

    /// Marks resting on the line (not those still in the air).
    func shownDone(_ model: DayModel) -> Int {
        model.horizonDone - inFlight.filter { model.isDone($0) }.count
    }

    func everythingLanded(_ model: DayModel) -> Bool { model.allHorizonDone && inFlight.isEmpty }

    /// Finishes `key`: `markDone` (animated) pops the mark into its circle,
    /// then after `delay` a copy glides up to the next place on the line.
    /// `hideMark` says, at take-off, whether the circle gives up its mark;
    /// `from`, where it leaves from when that isn't its circle on the page.
    func finish(_ key: HorizonKey, model: DayModel, reduceMotion: Bool, delay: Double = 0.3,
                from start: (@MainActor () -> CGPoint?)? = nil,
                hideMark: @escaping @MainActor () -> Bool = { false },
                markDone: () -> Void, launched: @escaping @MainActor () -> Void = {}) {
        guard !inFlight.contains(key), !model.isDone(key) else { return }
        let slot = model.horizonDone, n = model.horizonTotal
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        if reduceMotion {
            Motion.animate(true) { markDone() }
            if model.allHorizonDone { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            return
        }

        withTransaction(Self.still) { _ = inFlight.insert(key) }
        // The circle shrinks away and the mark pops into its place.
        withAnimation(.spring(duration: 0.42, bounce: 0.5)) { markDone() }
        guard model.isDone(key) else {
            withTransaction(Self.still) { _ = inFlight.remove(key) }
            return
        }

        Task {
            try? await Task.sleep(for: .seconds(delay))
            guard model.isDone(key) else {
                withTransaction(Self.still) { _ = inFlight.remove(key) }
                return
            }
            let from = start?() ?? boxes[key] ?? CGPoint(x: line.minX, y: line.maxY + 21)
            let to = CGPoint(x: line.minX + line.width * HorizonLine.slotX(slot, n), y: line.midY)
            let hide = hideMark()
            var size: CGFloat = 22
            if case .prompt = key { size = QuestionCircle.markSize }
            withTransaction(Self.still) {
                if hide { markHidden.insert(key) }
                flights.append(Flight(id: key, from: from, to: to, fromSize: size))
            }
            launched()
            // A flight lasts at most a second. If its view was rebuilt on
            // the way and never said it landed, land it anyway, or the
            // line would wait for it forever and the finale never play.
            try? await Task.sleep(for: .seconds(2))
            if inFlight.contains(key) { landed(key, model: model) }
        }
    }

    /// A question's answer now counts (a pause, or its card folded).
    func finishPrompt(_ id: Int, model: DayModel, reduceMotion: Bool, delay: Double = 0.3) {
        guard model.hasEnoughWords(id) else { return }
        finish(.prompt(id), model: model, reduceMotion: reduceMotion, delay: delay, markDone: {
            _ = model.markPromptDone(id)
        })
    }

    /// A mark reached the line: it settles into its slot with a pop and a
    /// ripple, and the lit line reaches out to it.
    func landed(_ key: HorizonKey, model: DayModel) {
        guard inFlight.contains(key) else { return }
        landedSlot = shownDone(model)
        let finishesTheDay = model.allHorizonDone && inFlight == [key]
        if finishesTheDay { finaleHeld = true }
        inFlight.remove(key)
        markHidden.remove(key)
        Task {
            // Let the trail catch up before it goes.
            try? await Task.sleep(for: .seconds(0.2))
            flights.removeAll { $0.id == key }
        }
        if finishesTheDay { Task { await playFinale(model) } }
    }

    /// Light runs along the line, each mark answering as it passes, then
    /// that part of the day's finale.
    private func playFinale(_ model: DayModel) async {
        try? await Task.sleep(for: .seconds(0.25))
        sweepX = 0
        withAnimation(.easeIn(duration: 0.12)) { sweepOpacity = 1 }
        withAnimation(.easeInOut(duration: 0.9)) { sweepX = 0.92 }
        sweepPulse += 1
        try? await Task.sleep(for: .seconds(0.75))
        withAnimation(.easeOut(duration: 0.15)) { sweepOpacity = 0 }
        guard model.allHorizonDone else {
            finaleHeld = false
            return
        }
        finalePlays = true
        finaleRun += 1
        finaleHeld = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// The line itself, under the date. With renewals on the page it's also the
/// switch that lists the finished ones: tap anywhere on it.
struct HorizonLine: View {
    @Bindable var model: DayModel
    let flights: HorizonFlights
    let look: HorizonLook

    @Environment(\.dayPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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

    private var togglesRenewals: Bool { !model.renewals.isEmpty }
    private var finished: Bool { flights.everythingLanded(model) && !flights.finaleHeld }

    var body: some View {
        HStack(spacing: 0) {
            track
                .frame(height: 26)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(DayPage.space)) } action: { flights.line = $0 }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .onTapGesture { if togglesRenewals { toggle() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.horizonDone) of \(model.horizonTotal) done")
        .accessibilityValue(finished ? "All done" : "")
        .accessibilityHint(togglesRenewals ? (model.renewalsExpanded ? "Hides the finished renewals" : "Shows the finished renewals too") : "")
        .accessibilityAddTraits(togglesRenewals ? .isButton : [])
        .accessibilityAction { if togglesRenewals { toggle() } }
        .accessibilityIdentifier("day-line")
        .onChange(of: model.allHorizonDone) { _, done in
            // Undoing one (or erasing an answer) puts the finale back to rest.
            if !done { flights.finalePlays = false }
        }
    }

    private func toggle() {
        Motion.animate(reduceMotion, Motion.gentle) { model.renewalsExpanded.toggle() }
    }

    private var track: some View {
        GeometryReader { geo in
            let w = geo.size.width, y = geo.size.height / 2, n = model.horizonTotal
            let shown = flights.shownDone(model)
            let lit = Self.lit(shown, n)
            let ink = look.ink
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
                    .position(x: w * flights.sweepX, y: y)
                    .opacity(flights.sweepOpacity)
                ForEach(0..<n, id: \.self) { k in
                    slot(k, filled: k < shown)
                        .position(x: w * Self.slotX(k, n), y: y)
                }
                if finished {
                    RenewalFinale(period: look.period, ink: ink, animate: flights.finalePlays) {
                        if !reduceMotion { flights.glint += 1 }
                    }
                    .id("\(flights.finaleRun)-\(look.period.rawValue)")
                    .position(x: w * 0.92, y: y)
                }
            }
        }
    }

    @ViewBuilder
    private func slot(_ k: Int, filled: Bool) -> some View {
        if filled {
            SlotMark(period: look.period, ink: look.ink, index: k, landing: flights.landedSlot == k && !reduceMotion,
                     sweepPulse: flights.sweepPulse, glint: look.period == .night ? flights.glint : 0)
        } else {
            Circle()
                .fill(palette.base)
                .overlay(Circle().strokeBorder(palette.faint, lineWidth: 1.2))
                .frame(width: 7, height: 7)
        }
    }
}

/// The marks in the air, drawn over the whole page.
struct HorizonFlightsLayer: View {
    let flights: HorizonFlights
    let model: DayModel
    let look: HorizonLook

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(flights.flights) { flight in
                // A short trail of fading copies follows the mark.
                ForEach(Array((1...4).reversed()), id: \.self) { ghost in
                    FlyingMark(period: look.period, ink: look.ink, from: flight.from, to: flight.to, fromSize: flight.fromSize, ghost: ghost)
                }
                FlyingMark(period: look.period, ink: look.ink, from: flight.from, to: flight.to, fromSize: flight.fromSize, ghost: 0) {
                    flights.landed(flight.id, model: model)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A folded question's small circle: empty, tinted once there are words in
/// it, then a small copy of that part of the day's mark once the answer
/// counts. Open cards have none, so the question and answer share one edge.
struct QuestionCircle: View {
    let id: Int
    let done: Bool
    let written: Bool

    static let size: CGFloat = 9
    static let markSize: CGFloat = 15

    @Environment(\.dayPalette) private var palette
    @Environment(\.horizonLook) private var look
    @Environment(\.horizonFlights) private var flights

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(written ? look.ink.line : palette.faint, lineWidth: 1.5)
                .scaleEffect(done ? 0.2 : 1)
                .opacity(done ? 0 : 1)
            if done && !(flights?.markHidden.contains(.prompt(id)) ?? false) {
                RenewalMark(period: look.period, ink: look.ink, size: Self.markSize)
                    .fixedSize()
                    .frame(width: Self.size, height: Self.size)
                    .transition(.modifier(active: MarkPop(t: 0), identity: MarkPop(t: 1)))
            }
        }
        .frame(width: Self.size, height: Self.size)
        .onGeometryChange(for: CGPoint.self) { proxy in
            let f = proxy.frame(in: .named(DayPage.space))
            return CGPoint(x: f.midX, y: f.midY)
        } action: { flights?.boxes[.prompt(id)] = $0 }
        // Gone when its card opens: a question that counts while open lands
        // without a flight from a stale spot.
        .onDisappear { flights?.boxes[.prompt(id)] = nil }
        .accessibilityHidden(true)
    }
}

/// The mark popping into a circle: it swells past its size with a little
/// turn, then settles.
struct MarkPop: ViewModifier {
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

/// A mark (or one of its trailing copies) gliding along an arc from its
/// circle up to its slot on the line: it leaves at the circle's size, swells
/// a little at the top of the arc and settles to the slot's size.
private struct FlyingMark: View {
    let period: DayPeriod
    let ink: RenewalInk
    let from: CGPoint
    let to: CGPoint
    let fromSize: CGFloat
    /// 0 is the mark itself; 1–4 are the fading copies behind it.
    let ghost: Int
    var onLanded: () -> Void = {}

    @State private var t: CGFloat = 0

    /// Longer trips (a question further down the page) take a little longer
    /// and arc a little higher.
    private var distance: CGFloat { hypot(to.x - from.x, to.y - from.y) }
    private var duration: Double { min(1.0, 0.56 + Double(distance) * 0.0009) }

    var body: some View {
        RenewalMark(period: period, ink: ink, size: 18)
            .modifier(ArcFlight(t: t, from: from, to: to, start: fromSize / 18, lift: min(90, 30 + distance * 0.18)))
            .opacity(ghost == 0 ? 1 : 0.5 - Double(ghost) * 0.1)
            .blur(radius: CGFloat(ghost) * 0.4)
            .onAppear {
                withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: duration).delay(Double(ghost) * 0.028),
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
    /// Its size at take-off, relative to the line's 18pt marks.
    let start: CGFloat
    let lift: CGFloat

    nonisolated var animatableData: CGFloat {
        get { t }
        set { t = newValue }
    }

    func body(content: Content) -> some View {
        let control = CGPoint(x: (from.x + to.x) / 2 + (to.x - from.x) * 0.15, y: min(from.y, to.y) - lift)
        let u = 1 - t
        let x = u * u * from.x + 2 * u * t * control.x + t * t * to.x
        let y = u * u * from.y + 2 * u * t * control.y + t * t * to.y
        let scale = start + (1 - start) * t + sin(t * .pi) * 0.35
        return content
            .scaleEffect(scale)
            .position(x: x, y: y)
    }
}
