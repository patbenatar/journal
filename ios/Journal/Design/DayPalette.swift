import SwiftUI

/// The day page's colours, following the sky. The page keeps its mist (or
/// night lake) but takes a wash of the horizon's lowest colour, so the sky
/// melts into the page with no edge; the cards take a lighter wash; the one
/// action colour drifts through the day (rose at dawn, sea-teal at noon,
/// amber late in the day, violet at dusk, moon-blue at night). Dark mode
/// runs the same day on its own night-lake set.
///
/// Every hour keeps text at WCAG AA (see DayPaletteTests).
struct DayPalette: Equatable, Sendable {
    var base: Color
    var surface: Color
    var ink: Color
    var soft: Color
    var faint: Color
    var line: Color
    var accent: Color
    var accentWash: Color

    /// The fixed palette, for anything outside a day page.
    static let standard = DayPalette(base: .base, surface: .surface, ink: .ink, soft: .soft, faint: .faint,
                                     line: .line, accent: .sage, accentWash: .sageWash)

    static func at(hour: Double, dark: Bool) -> DayPalette {
        let t = Tones.at(hour: hour, dark: dark)
        return DayPalette(base: t.base.color, surface: t.surface.color, ink: t.ink.color, soft: t.soft.color,
                          faint: t.faint.color, line: t.line.color, accent: t.accent.color, accentWash: t.accentWash.color)
    }

    /// The same colours as blendable values (the horizon fades into `base`).
    struct Tones: Equatable, Sendable {
        var base, surface, ink, soft, faint, line, accent, accentWash: RGB

        static func at(hour: Double, dark: Bool) -> Tones {
            let n = dark ? Neutral.dark : Neutral.light
            let glow = Sky.palette(hour: hour, dark: dark).glow
            let accent = DayPalette.accent(hour: hour, dark: dark)
            let base = n.base.mix(glow, dark ? 0.5 : 0.42)
            return Tones(
                base: base,
                surface: n.surface.mix(glow, dark ? 0.32 : 0.2),
                ink: n.ink.mix(accent, 0.1),
                soft: n.soft.mix(accent, 0.22),
                faint: n.faint.mix(accent, 0.2),
                line: base.mix(n.ink, 0.12),
                accent: accent,
                accentWash: base.mix(accent, 0.1)
            )
        }
    }

    private struct Neutral {
        let base, surface, ink, soft, faint: RGB
        static let light = Neutral(base: RGB(0xEDF1EF), surface: RGB(0xF7F9F8), ink: RGB(0x273739), soft: RGB(0x586B6D), faint: RGB(0x8D9C9D))
        static let dark = Neutral(base: RGB(0x11181A), surface: RGB(0x182326), ink: RGB(0xD8E2DF), soft: RGB(0x9AADAB), faint: RGB(0x62716F))
    }

    private struct AccentStop { let hour: Double; let light: RGB; let dark: RGB }

    private static let accents: [AccentStop] = [
        AccentStop(hour: 0.0, light: RGB(0x4D6690), dark: RGB(0x9DB2DA)),   // moonlight
        AccentStop(hour: 4.5, light: RGB(0x5C5C92), dark: RGB(0xA8A7D8)),
        AccentStop(hour: 6.5, light: RGB(0xA0575B), dark: RGB(0xE2A3A0)),   // dawn rose
        AccentStop(hour: 8.5, light: RGB(0x466E66), dark: RGB(0x8DBCB0)),   // sage, the app's own
        AccentStop(hour: 12.0, light: RGB(0x3A6C7C), dark: RGB(0x8CC0CF)),  // sea
        AccentStop(hour: 16.0, light: RGB(0x7A6327), dark: RGB(0xD6B877)),  // late amber
        AccentStop(hour: 18.5, light: RGB(0x8A5576), dark: RGB(0xD59DC2)),  // dusk
        AccentStop(hour: 20.5, light: RGB(0x635E9B), dark: RGB(0xAAA5DA)),  // violet
        AccentStop(hour: 24.0, light: RGB(0x4D6690), dark: RGB(0x9DB2DA)),
    ]

    static func accent(hour: Double, dark: Bool) -> RGB {
        let h = Sky.normalized(hour)
        let i = accents.lastIndex { $0.hour <= h } ?? 0
        let a = accents[i], b = accents[min(i + 1, accents.count - 1)]
        let span = b.hour - a.hour
        let t = span > 0 ? Sky.smoothstep((h - a.hour) / span) : 0
        return dark ? a.dark.mix(b.dark, t) : a.light.mix(b.light, t)
    }
}

extension RGB {
    /// WCAG relative luminance.
    var luminance: Double {
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    func contrast(_ other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

extension EnvironmentValues {
    /// The colours of the day page around this view.
    @Entry var dayPalette: DayPalette = .standard
}
