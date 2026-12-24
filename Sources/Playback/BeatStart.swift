import AVFoundation

/// Starts the next song exactly when the playing one reaches a point in itself (0.47.0): both go by the
/// phone's own clock, so their beats meet.
@MainActor
enum BeatStart {
    /// How long before the start it has to be ordered, in seconds.
    static let ahead: Double = 0.6

    /// Puts the waiting song at `position` and makes it ready to sound at once. False: it didn't work.
    static func prepare(_ player: AVPlayer, at position: Double, rate: Double) async -> Bool {
        player.automaticallyWaitsToMinimizeStalling = false
        player.currentItem?.audioTimePitchAlgorithm = .timeDomain
        let time = CMTime(seconds: position, preferredTimescale: 48_000)
        guard await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero),
              player.status == .readyToPlay, player.currentItem?.status == .readyToPlay, player.rate == 0 else { return false }
        return await player.preroll(atRate: Float(rate))
    }

    /// Seconds from now until `item` gets to `position`; nil: it isn't playing.
    static func seconds(until position: Double, of item: AVPlayerItem) -> Double? {
        hostTime(when: item, reaches: position).map { ($0 - CMClock.hostTimeClock.time).seconds }
    }

    private static func hostTime(when item: AVPlayerItem, reaches position: Double) -> CMTime? {
        guard let timebase = item.timebase, timebase.rate > 0 else { return nil }
        let time = CMTime(seconds: position, preferredTimescale: 48_000)
        let host = timebase.convertTime(time, to: CMClock.hostTimeClock)
        return host.isNumeric ? host : nil
    }

    /// `new` starts at `newStart` in the moment `old` reaches `start`.
    static func start(_ new: AVPlayer, at newStart: Double, rate: Double, when old: AVPlayerItem, reaches start: Double) -> Bool {
        guard let host = hostTime(when: old, reaches: start) else { return false }
        new.setRate(Float(rate), time: CMTime(seconds: newStart, preferredTimescale: 48_000), atHostTime: host)
        return true
    }
}
