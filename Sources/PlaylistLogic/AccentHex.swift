import Foundation

/// Parsing for the app-wide accent colour (`AppAccent`, UserDefaults `accentColorHex`).
/// Pure, Foundation only: tested on Ubuntu (`Tests/PlaylistLogicTests`).
enum AccentHex {
    /// The default accent: iOS's own blue on dark (Nikola, 22 Dec 2026; #7FA8E0 until 0.34.6).
    /// A colour the user picked is stored and stays.
    static let defaultHex = "0091FF"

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
}
