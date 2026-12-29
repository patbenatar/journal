import SwiftUI

// The horizon: a sky over still water at the top of the page that follows the
// real time of day. Dawn warms to peach, midday is a clear pale blue, the
// afternoon turns gold, dusk goes rose and lavender, and night deepens to
// indigo with a few stars. A soft sun (or moon) travels its arc and lays a
// broken path of light on the water; the sky's colours drift as slowly as
// breathing. It is the one bold element of the app; everything else stays
// quiet. With Reduce Motion it holds still.

/// An RGB colour that can be blended.
struct RGB: Equatable, Sendable {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }

    func mix(_ other: RGB, _ t: Double) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    var color: Color { Color(red: r, green: g, blue: b) }
}

/// The sky's colours at one moment: top of the sky, the middle, and the
/// glow just above the waterline.
struct SkyPalette: Equatable, Sendable {
    var zenith: RGB, middle: RGB, glow: RGB

    func mix(_ other: SkyPalette, _ t: Double) -> SkyPalette {
        SkyPalette(zenith: zenith.mix(other.zenith, t), middle: middle.mix(other.middle, t), glow: glow.mix(other.glow, t))
    }
}

/// The pure model of the sky: colours and the sun's arc for an hour of the
/// day (0–24, fractional). Unit-tested; the view only draws it.
enum Sky {
    struct Stop: Sendable { let hour: Double; let light: SkyPalette; let dark: SkyPalette }

    private static func p(_ z: UInt32, _ m: UInt32, _ g: UInt32) -> SkyPalette { SkyPalette(zenith: RGB(z), middle: RGB(m), glow: RGB(g)) }

    /// Keyframes through the day. Light-mode skies stay pale enough for
    /// dark text; dark-mode skies stay deep enough for light text.
    static let stops: [Stop] = [
        Stop(hour: 0.0, light: p(0xC5CCE0, 0xD4DAE8, 0xE0E5EC), dark: p(0x0A1124, 0x121B31, 0x1A2338)),
        Stop(hour: 4.5, light: p(0xC9CADF, 0xDAD5E3, 0xE8DCDD), dark: p(0x0F1129, 0x1D1A33, 0x2E2538)),
        Stop(hour: 6.5, light: p(0xD3D2EA, 0xF0DCD8, 0xF8D8C2), dark: p(0x1B1D3B, 0x3A2A42, 0x5C3B3C)),
        Stop(hour: 8.5, light: p(0xCBDFEC, 0xDFEBEE, 0xF3ECDF), dark: p(0x13263A, 0x1A2D36, 0x24363A)),
        Stop(hour: 12.0, light: p(0xC3DDEB, 0xD7E8EE, 0xE5EFEA), dark: p(0x11283B, 0x182D36, 0x1D3337)),
        Stop(hour: 16.0, light: p(0xCCDDEA, 0xE6E6DC, 0xF4E3C6), dark: p(0x15253A, 0x272B37, 0x3B3430)),
        Stop(hour: 18.5, light: p(0xD5D0EA, 0xEBD6DF, 0xF3D3C4), dark: p(0x181936, 0x2E2442, 0x4C2E3A)),
        Stop(hour: 20.5, light: p(0xCBCDE4, 0xDCD7E8, 0xE8DEE5), dark: p(0x0E142B, 0x1C1A33, 0x292236)),
        Stop(hour: 24.0, light: p(0xC5CCE0, 0xD4DAE8, 0xE0E5EC), dark: p(0x0A1124, 0x121B31, 0x1A2338)),
    ]

    static func palette(hour: Double, dark: Bool) -> SkyPalette {
        let h = normalized(hour)
        let i = stops.lastIndex { $0.hour <= h } ?? 0
        let a = stops[i], b = stops[min(i + 1, stops.count - 1)]
        let span = b.hour - a.hour
        let t = span > 0 ? smoothstep((h - a.hour) / span) : 0
        return dark ? a.dark.mix(b.dark, t) : a.light.mix(b.light, t)
    }

    /// The sun's height: 0 at 6am and 6pm, 1 at noon, negative at night.
    static func sunAltitude(hour: Double) -> Double { sin((normalized(hour) - 6) / 12 * .pi) }

    /// How far across the sky the sun is, 0 (rising, left) to 1 (setting, right).
    static func sunProgress(hour: Double) -> Double { min(max((normalized(hour) - 6) / 12, 0), 1) }

    /// 0 by day, 1 in deep night (stars and moon fade in around dusk).
    static func nightAmount(hour: Double) -> Double { smoothstep(min(max(-sunAltitude(hour: hour) * 3.2, 0), 1)) }

    /// How strongly the sun lights the water: most near the horizon at
    /// dawn and dusk, gentle at noon, gone at night.
    static func waterLight(hour: Double) -> Double {
        let alt = sunAltitude(hour: hour)
        guard alt > -0.12 else { return 0 }
        return min(1, max(0, 1 - abs(alt - 0.1) * 1.15)) * (alt < 0 ? max(0, 1 + alt * 8) : 1)
    }

    static func normalized(_ hour: Double) -> Double {
        let h = hour.truncatingRemainder(dividingBy: 24)
        return h < 0 ? h + 24 : h
    }

    static func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// The current hour in the device's time zone (or a UI test's -ui-hour).
    static func hour(at date: Date = Date()) -> Double {
        if let fixed = UITestLaunch.hour { return fixed }
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60 + Double(c.second ?? 0) / 3600
    }
}

/// Draws the sky. Sits behind a screen's content at the top, edge to edge;
/// with a `scroll` tracker it sinks and fades a little as the page scrolls
/// (only this view reads the offset, so scrolling redraws nothing else).
struct HorizonView: View {
    /// How far below the top of the content a page's title sits: just under
    /// the toolbar, resting in the sky right above the waterline.
    static let titleInset: CGFloat = 16

    var height: CGFloat = 320
    var scroll: ScrollTracker?
    /// On a day page, the water fades into the page's own colour of the hour
    /// (DayPalette), so the sky has no edge.
    var followsDay = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scrollOffset = scroll?.offset ?? 0
        // The sky drifts slowly; 20 frames a second is plenty and spares the battery.
        let still = reduceMotion || UITestLaunch.stillSky
        TimelineView(.animation(minimumInterval: 1 / 20, paused: still)) { timeline in
            let hour = Sky.hour(at: timeline.date)
            // Slow time for drifting: a still frame with Reduce Motion.
            let t = still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            HorizonCanvas(hour: hour, t: t, dark: scheme == .dark, height: height, followsDay: followsDay)
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .offset(y: -max(0, scrollOffset) * 0.35)
        .opacity(1 - min(max(scrollOffset, 0) / (height * 0.9), 0.85))
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct HorizonCanvas: View {
    let hour: Double
    let t: Double
    let dark: Bool
    let height: CGFloat
    var followsDay = false

    /// Where the sky meets the water, as a fraction of the height.
    static let waterline: CGFloat = 0.6

    /// The sun rises on the right and sets on the left, so the morning sun
    /// (when most pages are written) sits clear of the title.
    static func sunX(_ progress: Double, width: CGFloat) -> CGFloat { width * (0.84 - 0.68 * progress) }

    var body: some View {
        let sky = Sky.palette(hour: hour, dark: dark)
        let base = followsDay ? DayPalette.Tones.at(hour: hour, dark: dark).base : (dark ? RGB(0x11181A) : RGB(0xEDF1EF))
        let night = Sky.nightAmount(hour: hour)
        let water = Sky.waterLight(hour: hour)

        ZStack(alignment: .topLeading) {
            MeshGradient(width: 3, height: 4, points: meshPoints, colors: [
                sky.zenith.color, sky.zenith.mix(sky.middle, 0.35).color, sky.zenith.color,
                sky.middle.color, sky.middle.mix(sky.glow, 0.3).color, sky.middle.color,
                sky.glow.color, sky.glow.mix(RGB(r: 1, g: 1, b: 1), dark ? 0.04 : 0.18).color, sky.glow.color,
                sky.middle.mix(base, 0.55).color, sky.glow.mix(base, 0.6).color, sky.middle.mix(base, 0.55).color,
            ])

            Canvas { context, size in
                drawStars(&context, size: size, amount: night)
                drawSun(&context, size: size, night: night)
                drawWater(&context, size: size, light: water, night: night, sky: sky)
            }
        }
    }

    /// The sky's colours drift: each inner point sways on its own slow cycle.
    private var meshPoints: [SIMD2<Float>] {
        func sway(_ period: Double, _ phase: Double, _ amount: Double) -> Float { Float(sin(t / period * 2 * .pi + phase) * amount) }
        let w = Float(Self.waterline)
        return [
            [0, 0], [0.5 + sway(29, 0, 0.12), 0], [1, 0],
            [0, 0.3 + sway(23, 1, 0.05)], [0.5 + sway(19, 2, 0.14), 0.32 + sway(31, 3, 0.06)], [1, 0.3 + sway(27, 4, 0.05)],
            [0, w], [0.5 + sway(37, 5, 0.1), w + sway(17, 6, 0.015)], [1, w],
            [0, 1], [0.5, 1], [1, 1],
        ]
    }

    private func drawStars(_ context: inout GraphicsContext, size: CGSize, amount: Double) {
        guard amount > 0.01 else { return }
        let skyHeight = size.height * Self.waterline
        for star in Stars.field {
            let twinkle = 0.55 + 0.45 * sin(t / star.period * 2 * .pi + star.phase)
            let alpha = amount * star.brightness * twinkle * (dark ? 0.85 : 0.6)
            // Fainter towards the glow at the waterline.
            let y = star.y * skyHeight * 0.9
            let fade = 1 - Double(y / skyHeight) * 0.7
            let r = star.size
            context.fill(Path(ellipseIn: CGRect(x: star.x * size.width - r / 2, y: y - r / 2, width: r, height: r)),
                         with: .color(.white.opacity(alpha * fade)))
        }
    }

    private func drawSun(_ context: inout GraphicsContext, size: CGSize, night: Double) {
        let waterY = size.height * Self.waterline
        let altitude = Sky.sunAltitude(hour: hour)
        let isMoon = altitude < 0
        // The moon rides the night's arc the way the sun rides the day's.
        let progress = isMoon ? Sky.sunProgress(hour: hour + 12) : Sky.sunProgress(hour: hour)
        let lift = isMoon ? sin(progress * .pi) * night : max(altitude, -0.1)
        let x = Self.sunX(progress, width: size.width)
        let y = waterY - CGFloat(lift) * waterY * 0.78 + (isMoon ? 0 : 6)
        let breathe = 1 + 0.04 * sin(t / 11 * 2 * .pi)

        let (core, halo, glowAlpha): (Color, Color, Double) = isMoon
            ? (.white, Color(red: 0.80, green: 0.85, blue: 1.0), 0.5 * night)
            : (Color(red: 1, green: 0.96, blue: 0.86), Color(red: 1, green: 0.82, blue: 0.6), dark ? 0.6 : 1)
        guard glowAlpha > 0.02 else { return }

        // The sun sinks into the water softly: its light fades out across the
        // waterline instead of stopping at a hard edge.
        var sky = context
        sky.clipToLayer { mask in
            mask.fill(Path(CGRect(origin: .zero, size: size)),
                      with: .linearGradient(Gradient(stops: [.init(color: .black, location: 0),
                                                             .init(color: .black, location: max(0, (waterY - 28) / size.height)),
                                                             .init(color: .clear, location: min(1, (waterY + 36) / size.height))]),
                                            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }
        let haloRadius = (isMoon ? 90.0 : 170.0) * breathe
        sky.fill(Path(ellipseIn: CGRect(x: x - haloRadius, y: y - haloRadius, width: haloRadius * 2, height: haloRadius * 2)),
                 with: .radialGradient(Gradient(colors: [halo.opacity(glowAlpha * 0.6), halo.opacity(glowAlpha * 0.18), halo.opacity(0)]),
                                       center: CGPoint(x: x, y: y), startRadius: 0, endRadius: haloRadius))
        let r = isMoon ? 13.0 : 24.0
        sky.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                 with: .radialGradient(Gradient(colors: [core.opacity(glowAlpha), core.opacity(glowAlpha * 0.6), core.opacity(0)]),
                                       center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 1.25))
    }

    /// Still water: faint lines of light that drift and breathe, brightest
    /// in a broken path under the sun.
    private func drawWater(_ context: inout GraphicsContext, size: CGSize, light: Double, night: Double, sky: SkyPalette) {
        let waterY = size.height * Self.waterline
        let isMoon = Sky.sunAltitude(hour: hour) < 0
        let progress = isMoon ? Sky.sunProgress(hour: hour + 12) : Sky.sunProgress(hour: hour)
        let pathX = Self.sunX(progress, width: size.width)
        let pathStrength = isMoon ? night * 0.5 : light
        let tint: Color = isMoon ? Color(red: 0.85, green: 0.9, blue: 1) : (dark ? sky.glow.mix(RGB(r: 1, g: 0.9, b: 0.75), 0.6).color : .white)

        for i in 0..<11 {
            let f = Double(i)
            let y = waterY + 7 + CGFloat(f * f) * 1.45 + CGFloat(f) * 5
            guard y < size.height * 0.97 else { break }
            let drift = sin(t / (9 + f * 1.7) * 2 * .pi + f * 1.3) * (14 + f * 3)
            let shimmer = 0.6 + 0.4 * sin(t / (4.5 + f * 0.6) * 2 * .pi + f)

            // Under the sun: short bright dashes, widening towards the viewer.
            if pathStrength > 0.02 {
                let w = 26 + f * 9 + sin(t / 6 + f) * 8
                let x = pathX + drift * 0.5 - w / 2
                let alpha = pathStrength * shimmer * (dark ? 0.32 : 0.7) * (1 - f / 13)
                context.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: 1.6 + f * 0.12), cornerRadius: 1),
                             with: .linearGradient(Gradient(colors: [tint.opacity(0), tint.opacity(alpha), tint.opacity(0)]),
                                                   startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + w, y: y)))
            }
        }
    }
}

/// A fixed, hand-scattered star field (deterministic, so screenshots match).
private enum Stars {
    struct Star: Sendable { let x: Double; let y: Double; let size: Double; let brightness: Double; let period: Double; let phase: Double }

    static let field: [Star] = {
        var seed: UInt64 = 0x5EED_CA1E
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<46).map { _ in
            Star(x: next(), y: pow(next(), 1.4), size: 0.8 + next() * 1.6, brightness: 0.35 + next() * 0.65,
                 period: 3 + next() * 6, phase: next() * 2 * .pi)
        }
    }()
}
