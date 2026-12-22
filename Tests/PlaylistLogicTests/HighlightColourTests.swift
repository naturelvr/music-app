import Foundation
import Testing
@testable import PlaylistLogic

@Suite("Player highlight colour")
struct HighlightColourTests {
    /// WCAG relative luminance of an HSB colour.
    private func luminance(_ c: HighlightColour.HSB) -> Double {
        func channel(_ n: Double) -> Double {
            let k = (n + c.h / 60).truncatingRemainder(dividingBy: 6)
            let value = c.v - c.v * c.s * max(0, min(k, 4 - k, 1))
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(5) + 0.7152 * channel(3) + 0.0722 * channel(1)
    }

    private func contrast(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    @Test("Readable on the dark screen, and dark icons readable on it, for every hue")
    func readable() {
        let screen = 0.007 // #121416
        for hue in stride(from: 0.0, to: 360, by: 5) {
            for saturation in [0.0, 0.2, 0.5, 1.0] {
                let bright = luminance(HighlightColour.bright(hue: hue, saturation: saturation))
                let ink = luminance(HighlightColour.ink(hue: hue, saturation: saturation))
                #expect(contrast(bright, screen) >= 7, "hue \(hue), saturation \(saturation)")
                #expect(contrast(bright, ink) >= 7, "hue \(hue), saturation \(saturation)")
            }
        }
    }

    @Test("Keeps the cover's hue; grey covers give near white")
    func hueAndGrey() {
        #expect(HighlightColour.bright(hue: 210, saturation: 0.7).h == 210)
        #expect(HighlightColour.bright(hue: 210, saturation: 0.7).s > 0.25)
        let grey = HighlightColour.bright(hue: 210, saturation: 0.17)
        #expect(grey.s <= 0.06 && grey.v > 0.9)
    }
}
