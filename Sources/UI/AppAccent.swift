import Observation
import SwiftUI
import UIKit

/// The app's accent colour (0.15.0): the ONE source for every accent blue (selected tab, current
/// song titles, shuffle/repeat on, check circles, Create / Done, carets). Default exactly #7FA8E0.
/// Stored in UserDefaults `accentColorHex`; set from the debug screen for now, from a colour
/// picker in Settings later. Views read `AppAccent.color` in their body, so SwiftUI redraws
/// them when it changes. Never hardcode the accent anywhere else.
@MainActor
@Observable
final class AppAccent {
    static let shared = AppAccent()
    static let defaultsKey = "accentColorHex"

    /// "7FA8E0" (6 hex digits, upper case).
    private(set) var hex: String
    private(set) var value: UInt32

    private init() {
        let stored = UserDefaults.standard.string(forKey: Self.defaultsKey) ?? AccentHex.defaultHex
        let parsed = AccentHex.parse(stored) ?? AccentHex.parse(AccentHex.defaultHex)!
        value = parsed
        hex = AccentHex.format(parsed)
    }

    /// The accent for SwiftUI.
    static var color: Color { shared.colour }
    /// The accent for UIKit (text field carets).
    static var uiColor: UIColor { shared.uiColour }

    var colour: Color {
        let c = AccentHex.components(value)
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: 1)
    }

    var uiColour: UIColor {
        let c = AccentHex.components(value)
        return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
    }

    /// Sets a new accent from "7FA8E0" / "#7fa8e0". An invalid hex is ignored (returns false).
    @discardableResult
    func set(hex text: String) -> Bool {
        guard let parsed = AccentHex.parse(text) else { return false }
        value = parsed
        hex = AccentHex.format(parsed)
        UserDefaults.standard.set(hex, forKey: Self.defaultsKey)
        return true
    }

    /// Back to #7FA8E0.
    func reset() {
        set(hex: AccentHex.defaultHex)
    }
}

/// Filled accent circle with a dark check (Search's "liked" circle, playlist "added" states).
/// Drawn, not an asset, so it follows the accent. In the 24 grid: circle r 11, check
/// 7.5,12.5 -> 10.7,15.7 -> 16.8,9, stroke 2.4, ink #121416 (the old `row-added.svg`).
struct AccentCheckCircle: View {
    let size: CGFloat
    var radius: CGFloat = 11
    var stroke: CGFloat = 2.4
    var ink = Color(.sRGB, red: 0x12 / 255, green: 0x14 / 255, blue: 0x16 / 255, opacity: 1)

    var body: some View {
        let s = size / 24
        ZStack {
            Circle()
                .fill(AppAccent.color)
                .frame(width: radius * 2 * s, height: radius * 2 * s)
            CheckMark()
                .stroke(ink, style: StrokeStyle(lineWidth: stroke * s, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }

    private struct CheckMark: Shape {
        func path(in rect: CGRect) -> Path {
            let s = rect.width / 24
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
            var p = Path()
            p.move(to: pt(7.5, 12.5))
            p.addLine(to: pt(10.7, 15.7))
            p.addLine(to: pt(16.8, 9))
            return p
        }
    }
}
