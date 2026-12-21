import Foundation

/// Settings > Playback (0.23.0).
enum PlaybackSettings {
    /// Autoplay: similar songs after a single song (Search, Home). Default on.
    static let autoplayKey = "playback.autoplay"

    static var autoplay: Bool {
        UserDefaults.standard.object(forKey: autoplayKey) as? Bool ?? true
    }
}
