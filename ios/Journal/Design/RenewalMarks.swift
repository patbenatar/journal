import SwiftUI

// The marks a finished renewal becomes, one for each part of the day, taken
// from the horizon's sky: a rising sun at dawn, a small flower through the
// day, a glowing aura at dusk, a star at night. When every renewal of the day
// is done, that part of the day's finale grows at the end of the line.
// Ported from the approved web prototype (markSVG / ink / finale), drawn in a
// 24-point box centred on the origin.

/// The part of the day a mark belongs to.
enum DayPeriod: String, Sendable, CaseIterable {
    case dawn, day, dusk, night

    /// 4:30–8:30 dawn, 8:30–18:30 day, 18:30–20:30 dusk, the rest night.
    init(hour: Double) {
        let h = Sky.normalized(hour)
        switch h {
        case 4.5..<8.5: self = .dawn
        case 8.5..<18.5: self = .day
        case 18.5..<20.5: self = .dusk
        default: self = .night
        }
    }
}

/// A mark's colours, tuned to read on that part of the day's page in light
/// and dark. Fields a period doesn't use are clear.
struct RenewalInk: Equatable, Sendable {
    var a: Color = .clear, b: Color = .clear, ray: Color = .clear
    var petal: Color = .clear, stroke: Color = .clear, center: Color = .clear
    var core: Color = .clear, ring: Color = .clear, halo: Color = .clear
    var star: Color = .clear, moon: Color = .clear
    /// The lit line and its glow.
    var line: Color
    var glow: Color

    private static func c(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    static func of(_ period: DayPeriod, dark: Bool, hour: Double) -> RenewalInk {
        switch period {
        case .dawn:
            return dark
                ? RenewalInk(a: c(0xF7AE88), b: c(0xFFE6CC), ray: c(0xF3B492), line: c(0xF2A880), glow: c(0xF6AA82, 0.65))
                : RenewalInk(a: c(0xF0A07A), b: c(0xFFE2C4), ray: c(0xDE8A68), line: c(0xE2906C), glow: c(0xEC966E, 0.55))
        case .day:
            return dark
                ? RenewalInk(petal: c(0xF6F2E6), stroke: .white.opacity(0.18), center: c(0xF1C35C), line: c(0xE9C26A), glow: c(0xF5D282, 0.55))
                : RenewalInk(petal: .white, stroke: DayPalette.accent(hour: hour, dark: false).color.opacity(0.5), center: c(0xE5AE3F),
                             line: c(0xD9A646), glow: c(0xEBBE5A, 0.45))
        case .dusk:
            return dark
                ? RenewalInk(core: c(0xF3B8D6), ring: c(0xCDA4E6), halo: c(0xF0B4D7, 0.28), line: c(0xE2A7CF), glow: c(0xF0B4D7, 0.65))
                : RenewalInk(core: c(0xD78AB2), ring: c(0xA97CC0), halo: c(0xD78AB2, 0.22), line: c(0xC27FA8), glow: c(0xD78AB2, 0.5))
        case .night:
            return dark
                ? RenewalInk(star: c(0xF4F6FF), moon: c(0xEEF1FA), line: c(0xC9D4F6), glow: c(0xBECDFF, 0.8))
                : RenewalInk(star: c(0x5F70AA), moon: c(0x8B98C6), line: c(0x6E7FB8), glow: c(0x6E7FB8, 0.45))
        }
    }
}

/// One small mark, drawn at `size` points.
struct RenewalMark: View {
    let period: DayPeriod
    let ink: RenewalInk
    var size: CGFloat = 18

    var body: some View {
        Canvas { context, canvas in
            context.translateBy(x: canvas.width / 2, y: canvas.height / 2)
            context.scaleBy(x: canvas.width / 24, y: canvas.height / 24)
            MarkDrawing.draw(period, ink: ink, in: &context)
        }
        .frame(width: size, height: size)
        .shadow(color: ink.glow, radius: 2)
        .accessibilityHidden(true)
    }
}

/// The marks' drawing, kept apart from the views so a Canvas can call it
/// from anywhere.
enum MarkDrawing {
    private static func circle(_ r: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    /// Draws in a 24-unit box centred on the origin.
    static func draw(_ period: DayPeriod, ink: RenewalInk, in context: inout GraphicsContext) {
        switch period {
        case .dawn:
            var rays = Path()
            for k in 0..<7 {
                let a = Double.pi + Double(k) * .pi / 6
                rays.move(to: CGPoint(x: cos(a) * 7.6, y: sin(a) * 7.6))
                rays.addLine(to: CGPoint(x: cos(a) * 10.4, y: sin(a) * 10.4))
            }
            context.stroke(rays, with: .color(ink.ray), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            context.fill(circle(5.6), with: .color(ink.a))
            context.fill(circle(3, x: -1.3, y: -1.4), with: .color(ink.b.opacity(0.9)))
        case .day:
            let petal = Path(ellipseIn: CGRect(x: -3.3, y: -5.2 - 4.8, width: 6.6, height: 9.6))
            for k in 0..<5 {
                var c = context
                c.rotate(by: .degrees(Double(k) * 72))
                c.fill(petal, with: .color(ink.petal))
                c.stroke(petal, with: .color(ink.stroke), lineWidth: 0.8)
            }
            context.fill(circle(2.9), with: .color(ink.center))
        case .dusk:
            context.fill(circle(10), with: .color(ink.halo))
            context.stroke(circle(6.8), with: .color(ink.ring.opacity(0.8)), lineWidth: 0.9)
            context.fill(circle(4), with: .color(ink.core))
            context.fill(circle(1.6, x: -1, y: -1.1), with: .color(.white.opacity(0.6)))
        case .night:
            context.fill(starPath, with: .color(ink.star))
            context.fill(circle(1.7), with: .color(.white.opacity(0.85)))
        }
    }

    /// A soft four-point star, ±10 units.
    static var starPath: Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: -10))
        p.addCurve(to: CGPoint(x: 10, y: 0), control1: CGPoint(x: 1, y: -2.6), control2: CGPoint(x: 2.6, y: -1))
        p.addCurve(to: CGPoint(x: 0, y: 10), control1: CGPoint(x: 2.6, y: 1), control2: CGPoint(x: 1, y: 2.6))
        p.addCurve(to: CGPoint(x: -10, y: 0), control1: CGPoint(x: -1, y: 2.6), control2: CGPoint(x: -2.6, y: 1))
        p.addCurve(to: CGPoint(x: 0, y: -10), control1: CGPoint(x: -2.6, y: -1), control2: CGPoint(x: -1, y: -2.6))
        p.closeSubpath()
        return p
    }
}

/// The small four-point sparkle after a renewal that comes now and then.
struct OccasionalSparkle: View {
    let color: Color

    var body: some View {
        Canvas { context, canvas in
            context.translateBy(x: canvas.width / 2, y: canvas.height / 2)
            context.scaleBy(x: canvas.width / 20, y: canvas.height / 20)
            context.fill(MarkDrawing.starPath, with: .color(color))
        }
        .frame(width: 10, height: 10)
        .accessibilityLabel("now and then")
    }
}

/// The larger mark that grows at the end of the line once every renewal of
/// the day is done. Its origin is the point on the line it rises from.
/// With `animate` off (Reduce Motion, or a page that opened already done) it
/// is simply there.
struct RenewalFinale: View {
    let period: DayPeriod
    let ink: RenewalInk
    let animate: Bool
    /// Called when the night's crescent has risen, so the stars can glint.
    var onRisen: () -> Void = {}

    // 0 → 1 through each stage of the finale.
    @State private var rise: CGFloat
    @State private var spin: CGFloat
    @State private var stem: CGFloat
    @State private var bloom: CGFloat
    @State private var center: CGFloat
    @State private var breath: CGFloat = 0

    init(period: DayPeriod, ink: RenewalInk, animate: Bool, onRisen: @escaping () -> Void = {}) {
        self.period = period
        self.ink = ink
        self.animate = animate
        self.onRisen = onRisen
        // A finale that doesn't play is simply there from its first frame.
        let start: CGFloat = animate ? 0 : 1
        _rise = State(initialValue: start)
        _spin = State(initialValue: start)
        _stem = State(initialValue: start)
        _bloom = State(initialValue: start)
        _center = State(initialValue: start)
    }

    var body: some View {
        content
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                if animate { await play() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch period {
        case .dawn:
            // One large sun rises out of the horizon, its rays turning in.
            rising(width: 68, height: 40, below: 10, travel: 26) {
                ZStack {
                    Canvas { context, size in
                        context.translateBy(x: size.width / 2, y: size.height / 2)
                        var rays = Path()
                        for k in 0..<12 {
                            let a = Double(k) * .pi / 6
                            rays.move(to: CGPoint(x: cos(a) * 15, y: sin(a) * 15))
                            rays.addLine(to: CGPoint(x: cos(a) * 20, y: sin(a) * 20))
                        }
                        context.stroke(rays, with: .color(ink.ray), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    }
                    .rotationEffect(.degrees(-60 * (1 - spin)))
                    .scaleEffect(0.4 + 0.6 * spin)
                    .opacity(spin)
                    Circle().fill(ink.a).frame(width: 22, height: 22)
                    Circle().fill(ink.b.opacity(0.85)).frame(width: 12, height: 12).offset(x: -2.6, y: -2.8)
                }
                .frame(width: 48, height: 48)
                .shadow(color: ink.glow, radius: 5)
            }
        case .day:
            // A stem grows from the line, then a full bloom opens petal by petal.
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 30, y: 46))
                    p.addCurve(to: CGPoint(x: 30, y: 26), control1: CGPoint(x: 30, y: 38), control2: CGPoint(x: 28, y: 34))
                }
                .trim(from: 0, to: stem)
                .stroke(ink.line, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                ZStack {
                    ForEach(0..<8, id: \.self) { k in
                        let shown = min(max(bloom * 8 - CGFloat(k) * 0.6, 0), 1)
                        Ellipse()
                            .fill(ink.petal)
                            .overlay(Ellipse().stroke(ink.stroke, lineWidth: 0.9))
                            .frame(width: 8.8, height: 14.8)
                            .offset(y: -8)
                            .scaleEffect(0.2 + 0.8 * shown, anchor: .center)
                            .opacity(shown)
                            .rotationEffect(.degrees(Double(k) * 45 - 30 * (1 - shown)))
                    }
                    Circle().fill(ink.center).frame(width: 9.2, height: 9.2).scaleEffect(center)
                }
                .frame(width: 40, height: 40)
                .position(x: 30, y: 20)
            }
            .frame(width: 60, height: 46)
            .shadow(color: ink.glow, radius: 3)
            .offset(y: -23)
        case .dusk:
            // A moon rises inside a soft aura that breathes out once.
            rising(width: 72, height: 44, below: 22, travel: 30) {
                ZStack {
                    Circle().fill(ink.halo).frame(width: 40, height: 40)
                    Circle().stroke(ink.ring, lineWidth: 1).frame(width: 28, height: 28)
                        .scaleEffect(1 + 0.9 * breath)
                        .opacity(1 - breath)
                    Circle().fill(ink.core).frame(width: 18, height: 18)
                    Circle().fill(ink.halo.opacity(0.9)).frame(width: 15.2, height: 15.2).offset(x: 3.6, y: -2.4)
                }
                .frame(width: 56, height: 56)
                .shadow(color: ink.glow, radius: 5)
            }
        case .night:
            // A crescent moon rises out of the horizon; the stars stay on the line.
            rising(width: 60, height: 44, below: 22, travel: 30) {
                Circle().fill(ink.moon).frame(width: 24, height: 24)
                    .mask {
                        ZStack {
                            Rectangle()
                            Circle().frame(width: 20, height: 20).offset(x: 5.5, y: -4).blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .rotationEffect(.degrees(-25 * (1 - rise)))
                    .frame(width: 40, height: 40)
                    .shadow(color: ink.glow, radius: 4.5)
            }
        }
    }

    /// Something that rises out of the line: a window `width`×`height` that
    /// ends at the line, with the shape's centre `below` the window's top
    /// once risen, starting `travel` lower, hidden under the waterline.
    private func rising<Shape: View>(width: CGFloat, height: CGFloat, below: CGFloat, travel: CGFloat, @ViewBuilder _ shape: () -> Shape) -> some View {
        ZStack {
            shape()
                .position(x: width / 2, y: below + travel * (1 - rise))
        }
        .frame(width: width, height: height)
        .clipped()
        .offset(y: -height / 2)
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private func play() async {
        switch period {
        case .dawn:
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.4)) { rise = 1 }
            await pause(0.3)
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.5)) { spin = 1 }
        case .day:
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5)) { stem = 1 }
            await pause(0.5)
            withAnimation(.spring(duration: 1.1, bounce: 0.35)) { bloom = 1 }
            await pause(0.64)
            withAnimation(.spring(duration: 0.5, bounce: 0.5)) { center = 1 }
        case .dusk:
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.4)) { rise = 1 }
            await pause(1.4)
            withAnimation(.easeOut(duration: 0.8)) { breath = 1 }
            await pause(0.8)
            withAnimation(.easeInOut(duration: 0.8)) { breath = 0 }
        case .night:
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.4)) { rise = 1 }
            await pause(1.4)
            onRisen()
        }
    }
}
