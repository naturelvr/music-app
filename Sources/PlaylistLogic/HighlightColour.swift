import Foundation

/// The player's highlight (0.35.0): one bright colour with the cover's main hue, and a very dark
/// shade of it for icons on top. Hue in degrees, the rest in 0...1 (HSB). Foundation only: tested on Ubuntu.
enum HighlightColour {
    struct HSB: Equatable, Sendable {
        var h: Double
        var s: Double
        var v: Double
    }

    /// Below this the cover counts as grey. `CoverColourExtractor` raises colourful covers to 0.5.
    static let greyLimit = 0.45

    static func bright(hue: Double, saturation: Double) -> HSB {
        saturation < greyLimit ? HSB(h: hue, s: min(saturation, 0.06), v: 0.96) : HSB(h: hue, s: 0.32, v: 1)
    }

    static func ink(hue: Double, saturation: Double) -> HSB {
        saturation < greyLimit ? HSB(h: hue, s: min(saturation, 0.1), v: 0.12) : HSB(h: hue, s: 0.65, v: 0.27)
    }
}
