import Testing
@testable import Journal

@Suite struct DayPaletteTests {
    private func everyFewMinutes(_ body: (Double, Bool) -> Void) {
        for dark in [false, true] {
            var hour = 0.0
            while hour < 24 { body(hour, dark); hour += 5.0 / 60 }
        }
    }

    @Test func textStaysReadableAtEveryHour() {
        everyFewMinutes { hour, dark in
            let t = DayPalette.Tones.at(hour: hour, dark: dark)
            #expect(t.ink.contrast(t.surface) >= 7, "writing at \(hour), dark \(dark)")
            #expect(t.soft.contrast(t.surface) >= 4.5, "questions on a card at \(hour), dark \(dark)")
            #expect(t.soft.contrast(t.base) >= 4.5, "questions on the page at \(hour), dark \(dark)")
            #expect(t.ink.contrast(t.base) >= 7, "the date at \(hour), dark \(dark)")
            #expect(t.accent.contrast(t.base) >= 3, "icons at \(hour), dark \(dark)")
        }
    }

    @Test func darkModeStaysDark() {
        everyFewMinutes { hour, dark in
            let t = DayPalette.Tones.at(hour: hour, dark: dark)
            if dark { #expect(t.base.luminance < 0.05, "page at \(hour)") } else { #expect(t.base.luminance > 0.6, "page at \(hour)") }
        }
    }

    @Test func midMorningIsTheAppsOwnSage() {
        #expect(DayPalette.accent(hour: 8.5, dark: false) == RGB(0x466E66))
        #expect(DayPalette.accent(hour: 8.5, dark: true) == RGB(0x8DBCB0))
    }

    @Test func coloursChangeGently() {
        everyFewMinutes { hour, dark in
            let a = DayPalette.Tones.at(hour: hour, dark: dark), b = DayPalette.Tones.at(hour: hour + 1.0 / 60, dark: dark)
            for (x, y) in [(a.base, b.base), (a.accent, b.accent)] {
                #expect(abs(x.r - y.r) < 0.01 && abs(x.g - y.g) < 0.01 && abs(x.b - y.b) < 0.01, "jump at \(hour)")
            }
        }
    }
}
