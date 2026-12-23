import Foundation

/// Settings > Appearance > Moving covers (0.46.0).
enum MovingCoverSettings {
    /// Default on.
    static let isOnKey = "covers.moving"
    static let styleKey = "covers.movingStyle"
}

/// What a moving cover does behind lyrics and queue.
enum MovingCoverStyle: String, CaseIterable, Sendable {
    /// Strong blur, flashes and cuts evened out.
    case soft
    /// Less blur, every flash and cut.
    case vivid
    /// The normal blurred cover.
    case still
}
