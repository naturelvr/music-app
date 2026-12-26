import Foundation

/// What the player here tells the person's other devices (0.59.0, `LINUX.md`, syncing 20 to 26).
struct OwnPlay {
    var song: Song
    var place: QueuePlace
    var length: Double
    /// It plays, or is about to.
    var isPlaying: Bool
    var isLoading: Bool
    var problem: String?
    var pausedSince: Date?
}

/// What another device plays. This iPhone shows it and makes no sound.
struct AwayPlay: Equatable {
    var isPlaying: Bool
    var isLoading: Bool
    var problem: String?
    var position: Double
    /// When `position` was heard.
    var at = ContinuousClock.now
    var length: Double

    /// The second that plays there now.
    var second: Double {
        guard isPlaying, !isLoading, problem == nil else { return position }
        let now = position + DeviceTalk.seconds(since: at)
        return length > 0 ? min(now, max(length, position)) : now
    }
}

/// What makes the queue this one: another order or other songs are another version.
struct QueueContents: Equatable {
    var ids: [UUID] = []
    var original: [UUID] = []
    var isList = false
    var isShuffled = false
    var repeats = ""
    var seed: String?
}

/// Who began the queue, and when, by the rules of `PlayingDevice`. Kept with the queue.
struct QueueStart: Codable, Equatable {
    var device: String
    var started: Int
}

/// The player, as `Devices` needs it.
@MainActor
protocol DevicePlayer: AnyObject {
    /// Nil: there is no song.
    var ownPlay: OwnPlay? { get }
    var contents: QueueContents { get }
    var sharedQueue: SharedQueue<Song> { get }
    /// Whose the queue in the file was.
    var keptStart: QueueStart? { get }

    /// The queue is this one now, at `entry`. Nothing starts or stops.
    func adopt(_ queue: SharedQueue<Song>, at entry: UUID)
    /// Another device plays this. The first time, the sound here ends.
    func follow(_ away: AwayPlay, at entry: UUID)
    /// Nobody else plays: the song stands here, paused.
    func standHere(at seconds: Double, _ place: QueuePlace?)
    /// Plays the current song here.
    func playHere(at seconds: Double, _ place: QueuePlace?)
    /// Play, as if pressed here.
    func goOn()
    /// Loads the current song without a sound. `isReady` comes once.
    func load(at seconds: @escaping @MainActor () -> Double, isReady: @escaping @MainActor (Bool) -> Void)
    func unload()
    /// What `load` got plays from `seconds` on.
    func playLoaded(at seconds: Double, _ place: QueuePlace?)
    func press(_ press: DeviceTalk.Press<Song>)
    /// iOS gives a moment in the background.
    func stayAwake(_ stays: Bool)
}

extension DeviceTalk {
    static func seconds(since time: ContinuousClock.Instant) -> Double {
        let gone = (ContinuousClock.now - time).components
        return Double(gone.seconds) + Double(gone.attoseconds) / 1e18
    }
}
