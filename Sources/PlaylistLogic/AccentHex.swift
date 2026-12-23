import Foundation

/// Parsing for the app-wide accent colour (`AppAccent`, UserDefaults `accentColorHex`).
/// Pure, Foundation only: tested on Ubuntu (`Tests/PlaylistLogicTests`).
enum AccentHex {
    /// The default accent: iOS's own blue on dark (Nikola, 22 Dec 2026; #7FA8E0 until 0.34.6).
    /// A colour the user picked is stored and stays.
    static let defaultHex = "0091FF"

    /// The swatches in Settings > Appearance: iOS's blue, the blue until 0.34.6, pink, green, sand,
    /// violet, grey.
    static let swatches = [defaultHex, "7FA8E0", "E07F9C", "7FD0B0", "E0B47F", "B49BE0", "A0A0A5"]

    /// A saved accent, also from a backup: the grey until 0.37.1 looked like white (Nikola, 23 Dec
    /// 2026) and becomes today's.
    static func saved(_ text: String) -> UInt32? {
        parse(text).map { $0 == 0xE0E0E0 ? 0xA0A0A5 : $0 }
    }

    /// "7FA8E0", "#7fa8e0" or " 7fa8e0 " -> 0x7FA8E0. Anything else (wrong length, non-hex
    /// characters, empty) -> nil, so the caller keeps the current colour.
    static func parse(_ text: String) -> UInt32? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, s.allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(s, radix: 16)
    }

    /// 0x7FA8E0 -> "7FA8E0" (upper case, 6 digits; what is stored).
    static func format(_ value: UInt32) -> String {
        String(format: "%06X", value & 0xFFFFFF)
    }

    /// Red, green, blue in 0...1.
    static func components(_ value: UInt32) -> (red: Double, green: Double, blue: Double) {
        (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    // MARK: An own colour (0.38.0)

    /// The relative luminance (WCAG) an accent may have: 4.5 to 1 on black, for text, and 1.6 to 1
    /// next to white, for a switch's knob and the grey-white song titles.
    static let readableRange = 0.175...0.60625

    /// Very dark and very light colours, moved just far enough to be readable; the hue stays. Every
    /// other colour comes back as it is.
    static func readable(_ value: UInt32) -> UInt32 {
        let light = luminance(value)
        guard !readableRange.contains(light) else { return value }
        let c = components(value)
        let parts = [c.red, c.green, c.blue]
        func colour(_ change: (Double) -> Double) -> UInt32 {
            parts.reduce(0) { $0 << 8 | UInt32((min(max(change($1), 0), 1) * 255).rounded()) }
        }
        if light > readableRange.upperBound {
            return firstReadable((0...255).lazy.map { step in colour { $0 * Double(255 - step) / 255 } })
        }
        // Brighter until red, green or blue is full; if that isn't enough, towards white.
        let top = parts.max() ?? 0
        let brighter: [UInt32] = top == 0 ? [] : (0...255).map { step in
            colour { $0 / top * (top + (1 - top) * Double(step) / 255) }
        }
        let paler: [UInt32] = (0...255).map { step in
            colour { part in
                let full = top == 0 ? 0 : part / top
                return full + (1 - full) * Double(step) / 255
            }
        }
        return firstReadable(brighter + paler)
    }

    private static func firstReadable(_ colours: some Sequence<UInt32>) -> UInt32 {
        colours.first { readableRange.contains(luminance($0)) } ?? 0xA0A0A5
    }

    /// WCAG's relative luminance: 0 black, 1 white.
    static func luminance(_ value: UInt32) -> Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let c = components(value)
        return 0.2126 * linear(c.red) + 0.7152 * linear(c.green) + 0.0722 * linear(c.blue)
    }
}
