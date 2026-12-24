import Foundation

/// Settings > Appearance > Player (0.47.0, `49-2-full-screen.html`): what lies under the player's buttons.
enum PlayerLook: String, CaseIterable, Sendable {
    /// The cover fades into its colours.
    case colour
    /// The cover goes on to the bottom of the screen, mirrored and blurred.
    case glass
    /// A moving cover fills the screen; a still one is square and shows as `glass`.
    case full

    static let key = "player.look"
    static let standard = glass
}
