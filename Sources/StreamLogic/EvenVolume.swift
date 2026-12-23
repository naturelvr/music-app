import Foundation

/// Settings > Playback > Even volume (0.44.0). YouTube says how far a song is above the level it
/// plays everything at. A louder song is turned down by that much. A quieter one stays as it is:
/// the player can't go above full volume.
enum EvenVolume {
    /// Nothing real is this far above; a wrong value must not make a song silent.
    static let most: Double = 15

    /// The part of the volume for a song, 1 = full. `loudness` in dB above YouTube's level, nil: not known.
    static func level(loudness: Double?) -> Float {
        guard let loudness, loudness.isFinite, loudness > 0 else { return 1 }
        return Float(pow(10, -min(loudness, most) / 20))
    }

    // iOS has one volume for the whole player, and it reports a song change only after the change.
    // So the volume goes down before the change and up after it: a song never starts too loud.

    /// Seconds before a song's end at which it starts to go down for the next one.
    static let lead: Double = 0.5
    /// Seconds it takes to go down (done before the end) and up.
    static let fall: Double = 0.3
    static let rise: Double = 0.25

    static func glide(from: Float, to: Float, progress: Double) -> Float {
        from + (to - from) * Float(min(max(progress, 0), 1))
    }
}
