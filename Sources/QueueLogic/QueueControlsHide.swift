import Foundation

/// The queue in the player (0.36.0): scrolling down hides the player's buttons, scrolling up or
/// reaching the top brings them back. Pure; tested on Ubuntu.
struct QueueControlsHide {
    /// The finger must scroll this far one way before anything changes.
    static let distance: Double = 12
    /// Lists with less to scroll than this once the buttons are gone never hide them (they would
    /// spring back to the top at once).
    static let minRoom: Double = 80

    private(set) var hidden = false
    /// The furthest point since the last change, in the direction that counts now.
    private var turn: Double = 0

    /// `y`: scrolled from the top. `maxHidden`: the furthest `y` while the buttons are hidden.
    /// `byFinger`: a drag or its glide, not a change of the list. Returns true when `hidden` changed.
    mutating func scrolled(to y: Double, maxHidden: Double, byFinger: Bool) -> Bool {
        let before = hidden
        if y <= 2 || maxHidden < Self.minRoom {
            hidden = false
            turn = max(y, 0)
        } else if !byFinger {
            turn = y
        } else if hidden {
            // The bounce at the end is no scroll up.
            turn = max(turn, min(y, maxHidden))
            if turn - y > Self.distance {
                hidden = false
                turn = y
            }
        } else {
            turn = min(turn, y)
            if y - turn > Self.distance, y < maxHidden {
                hidden = true
                turn = y
            }
        }
        return hidden != before
    }
}
