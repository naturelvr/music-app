import Foundation

/// Pull-down-to-close for the Queue sheet and the sleep timer panel (0.14.3): the decisions, as
/// pure functions so they run in the Ubuntu test job. All distances in points, velocities in pt/s,
/// translations measured in a space that does not move with the sheet (positive = down).
enum SheetDrag {
    /// Close when pulled down more than this share of the panel's height...
    static let closeFraction: Double = 0.25
    /// ...or released moving down faster than this.
    static let closeVelocity: Double = 800
    /// Dragging up: the panel moves at most this far above its resting place.
    static let rubberBandLimit: Double = 6
    /// Rubber-band stiffness: the first points of an upward drag move the panel by this share.
    static let rubberBandSlope: Double = 0.2
    /// Open: a critically damped spring of this duration (as before 0.14.3).
    static let openDuration: Double = 0.35
    /// Spring back / close: a critically damped spring of this duration.
    static let springDuration: Double = 0.3
    static let springDamping: Double = 1

    enum Decision: String, Equatable, Sendable {
        case close
        case springBack = "spring back"
    }

    /// Where the panel sits for a finger translation: 1:1 downwards, a strong rubber band upwards
    /// (never more than `rubberBandLimit` above rest).
    static func offset(forTranslation t: Double) -> Double {
        guard t < 0 else { return t }
        let up = -t
        let limit = rubberBandLimit
        return -limit * (1 - 1 / (1 + up * rubberBandSlope / limit))
    }

    /// 0 at rest, 1 when moved down by the panel's whole height; clamped to 0...1.
    static func progress(offset: Double, height: Double) -> Double {
        guard height > 0 else { return 0 }
        return min(max(offset / height, 0), 1)
    }

    /// The scrim follows the drag: the configured alpha times (1 - progress).
    static func scrimAlpha(configured: Double, offset: Double, height: Double) -> Double {
        configured * (1 - progress(offset: offset, height: height))
    }

    /// On release: close past 25% of the height or with a downward flick over 800 pt/s.
    static func decision(offset: Double, velocity: Double, height: Double) -> Decision {
        offset > closeFraction * height || velocity > closeVelocity ? .close : .springBack
    }

    /// The spring's initial velocity as UIKit wants it: the finger's speed as a share of the
    /// distance still to travel (0 when there is no distance left).
    static func relativeVelocity(_ velocity: Double, from: Double, to: Double) -> Double {
        let distance = to - from
        guard abs(distance) > 0.5 else { return 0 }
        return velocity / distance
    }

    /// May a pull that starts on the list move the panel? Only when the list is resting at its top
    /// (not scrolling, not bouncing) and the finger moves mainly down; otherwise the list scrolls.
    static func listAllowsDrag(contentOffsetY: Double, topInset: Double, listMoving: Bool,
                               velocityX: Double, velocityY: Double) -> Bool {
        guard !listMoving else { return false }
        guard contentOffsetY + topInset <= 0.5 else { return false }
        return velocityY > 0 && abs(velocityY) > abs(velocityX)
    }

    /// May a pull that starts on the header (handle, title, playing row) move the panel? Any
    /// mainly vertical pull, up or down.
    static func headerAllowsDrag(velocityX: Double, velocityY: Double) -> Bool {
        abs(velocityY) > abs(velocityX)
    }
}
