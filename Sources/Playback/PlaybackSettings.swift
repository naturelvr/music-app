import Foundation

/// Settings > Playback (0.23.0).
enum PlaybackSettings {
    /// Autoplay: similar songs after a single song (Search, Home). Default on.
    static let autoplayKey = "playback.autoplay"

    static var autoplay: Bool {
        UserDefaults.standard.object(forKey: autoplayKey) as? Bool ?? true
    }

    /// Crossfade (0.37.0): in Settings and in the queue since 0.38.0. Default off.
    static let crossfadeKey = "playback.crossfade"

    static var crossfade: Bool { UserDefaults.standard.bool(forKey: crossfadeKey) }

    /// Whole seconds (0.38.0).
    static let crossfadeLengthKey = "playback.crossfadeLength"

    static var crossfadeLength: Double {
        CrossfadeRules.length(stored: UserDefaults.standard.object(forKey: crossfadeLengthKey) as? Int)
    }

    /// DJ (0.47.0): part of Crossfade, only works while that is on. Default on.
    static let djKey = "playback.dj"

    static var dj: Bool {
        UserDefaults.standard.object(forKey: djKey) as? Bool ?? true
    }

    /// Even volume (0.44.0): louder songs are turned down. Default on.
    static let evenVolumeKey = "playback.evenVolume"

    static var evenVolume: Bool {
        UserDefaults.standard.object(forKey: evenVolumeKey) as? Bool ?? true
    }
}
