import Observation
import SwiftUI
import UIKit

/// The app's accent colour (0.15.0): the ONE source for every accent blue (selected tab, current
/// song titles, shuffle/repeat on, check circles, Create / Done, carets). Default: iOS's blue, #0091FF (0.35.0).
/// Stored in UserDefaults `accentColorHex`; chosen in Settings > Appearance: a swatch or an own colour
/// (0.38.0). Views read `AppAccent.color` in their body, so SwiftUI redraws them when it changes.
/// Never hardcode the accent anywhere else.
@MainActor
@Observable
final class AppAccent {
    static let shared = AppAccent()
    static let defaultsKey = "accentColorHex"
    private static let ownKey = "accentOwnHex"

    /// "7FA8E0" (6 hex digits, upper case).
    private(set) var hex: String
    private(set) var value: UInt32
    /// The own colour picked last; it stays when a swatch is chosen.
    private(set) var ownHex: String?

    private init() {
        let defaults = UserDefaults.standard
        let stored = defaults.string(forKey: Self.defaultsKey)
        let parsed = AccentHex.saved(stored ?? AccentHex.defaultHex) ?? AccentHex.parse(AccentHex.defaultHex)!
        let text = AccentHex.format(parsed)
        value = parsed
        hex = text
        ownHex = defaults.string(forKey: Self.ownKey) ?? (AccentHex.swatches.contains(text) ? nil : text)
        if stored != nil, stored != text { defaults.set(text, forKey: Self.defaultsKey) }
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
        guard let parsed = AccentHex.saved(text) else { return false }
        value = parsed
        hex = AccentHex.format(parsed)
        UserDefaults.standard.set(hex, forKey: Self.defaultsKey)
        return true
    }

    /// Signed out (0.54.0): the blue it began with.
    func reset() {
        set(hex: AccentHex.defaultHex)
        ownHex = nil
        UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.ownKey)
    }

    /// The accent becomes this own colour, made readable if it is very dark or very light.
    func setOwn(_ colour: UIColor) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
        func byte(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        set(hex: AccentHex.format(AccentHex.readable(byte(red) << 16 | byte(green) << 8 | byte(blue))))
        ownHex = hex
        UserDefaults.standard.set(hex, forKey: Self.ownKey)
    }

    /// Where the colour sheet opens: the last own colour, or the accent.
    var ownUIColour: UIColor {
        let c = AccentHex.components(ownHex.flatMap(AccentHex.parse) ?? value)
        return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
    }
}

/// Apple's filled tick in the accent colour (0.42.0 everywhere): added, saved or selected. The tick is a
/// hole in the circle, so there is dark behind it.
struct AccentTick: View {
    let width: CGFloat

    var body: some View {
        SymbolIcon(name: AppSymbol.saved, width: width)
            .foregroundStyle(AppAccent.color)
            .background { Circle().fill(HomeValues.Colours.screenBase).padding(2) }
    }
}
