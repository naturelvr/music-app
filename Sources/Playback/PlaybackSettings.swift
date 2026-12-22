import Foundation

/// Settings > Playback (0.23.0).
enum PlaybackSettings {
    /// Autoplay: similar songs after a single song (Search, Home). Default on.
    static let autoplayKey = "playback.autoplay"

    static var autoplay: Bool {
        UserDefaults.standard.object(forKey: autoplayKey) as? Bool ?? true
    }

    /// Crossfade (0.37.0): only a switch on the debug screen for now. Default off.
    static let crossfadeKey = "playback.crossfade"

    static var crossfade: Bool { UserDefaults.standard.bool(forKey: crossfadeKey) }
}
