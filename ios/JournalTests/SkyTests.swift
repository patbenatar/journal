import Testing
@testable import Journal

@Suite struct SkyTests {
    @Test func keyframesAreHitExactly() {
        for stop in Sky.stops.dropLast() {
            #expect(Sky.palette(hour: stop.hour, dark: false) == stop.light)
            #expect(Sky.palette(hour: stop.hour, dark: true) == stop.dark)
        }
    }

    @Test func theDayWrapsAroundMidnight() {
        #expect(Sky.palette(hour: 0, dark: false) == Sky.palette(hour: 24, dark: false))
        #expect(Sky.palette(hour: -1, dark: true) == Sky.palette(hour: 23, dark: true))
    }

    @Test func coloursChangeGently() {
        // No jumps: a minute apart, no channel moves more than a sliver.
        var hour = 0.0
        while hour < 24 {
            let a = Sky.palette(hour: hour, dark: false).glow
            let b = Sky.palette(hour: hour + 1.0 / 60, dark: false).glow
            #expect(abs(a.r - b.r) < 0.01 && abs(a.g - b.g) < 0.01 && abs(a.b - b.b) < 0.01, "jump at \(hour)")
            hour += 1.0 / 60
        }
    }

    @Test func theSunTravelsItsArc() {
        #expect(abs(Sky.sunAltitude(hour: 12) - 1) < 0.0001)
        #expect(abs(Sky.sunAltitude(hour: 6)) < 0.0001)
        #expect(Sky.sunAltitude(hour: 0) < 0)
        #expect(Sky.sunProgress(hour: 6) == 0)
        #expect(Sky.sunProgress(hour: 18) == 1)
    }

    @Test func starsBelongToTheNight() {
        #expect(Sky.nightAmount(hour: 12) == 0)
        #expect(Sky.nightAmount(hour: 0) == 1)
        #expect(Sky.waterLight(hour: 0) == 0)
        #expect(Sky.waterLight(hour: 7) > Sky.waterLight(hour: 12), "the water shines most when the sun is low")
    }

    @Test func lightSkiesStayPaleEnoughForDarkText() {
        // Ink (#273739) must stay readable on every light sky: keep each
        // colour's luminance high.
        for hour in stride(from: 0.0, to: 24, by: 0.25) {
            let p = Sky.palette(hour: hour, dark: false)
            for c in [p.zenith, p.middle, p.glow] {
                #expect(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b > 0.7, "too dark at \(hour)")
            }
        }
    }
}
