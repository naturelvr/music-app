import Foundation

/// The one queue of all the person's devices (LINUX.md, syncing 20 to 24), as it is saved and as devices send it to each other.
/// `Song`: the app's own type.
struct SharedQueue<Song: Codable & Sendable>: Codable, Sendable {
    /// The words of the iPhone's `QueueSource`.
    enum Source: String, Codable, Sendable { case list, userAdded, autoplay }
    enum Repeat: String, Codable, Sendable { case off, all, one }

    struct Entry: Codable, Sendable {
        var id: UUID
        var song: Song
        var source: Source
        /// Autoplay brought it, but the person chose it.
        var isPicked: Bool?
    }

    /// In the order they play.
    var entries: [Entry]
    /// The order without shuffle.
    var original: [UUID]
    /// It began as a list, not with one song.
    var isList: Bool
    var isShuffled: Bool
    var repeats: Repeat
    /// The song the similar ones belong to.
    var seed: String?
}

/// Where the queue is.
struct QueuePlace: Codable, Equatable, Sendable {
    var entry: UUID
    var position: Double
    /// The song's line in the play log and the seconds heard, so that a song that moves to another device counts once.
    var play: UUID?
    var heard: Double?
}

/// What devices say to each other on the live line. Each has the event's name.
enum DeviceTalk {
    /// How everything below travels: as JSON, packed like the library's parts, in base64. So a message has only plain letters, and the
    /// slices that Linux gets it in never cut one in two.
    struct Said: Codable, Sendable { var data: String }

    /// From the device that plays, whenever something changes.
    struct State<Song: Codable & Sendable>: Codable, Sendable {
        static var event: String { "state" }
        var device: String
        var started: Int
        /// Names the queue's contents; they come in `Queue`.
        var version: UUID
        var song: Song
        var place: QueuePlace
        var length: Double
        var isPlaying: Bool
        var isLoading: Bool
        var problem: String?
        /// Seconds since it was paused.
        var rested: Double?
    }

    /// The queue in pieces: a message may have 256 KB (https://supabase.com/docs/guides/realtime/limits).
    struct Queue: Codable, Sendable {
        static let event = "queue"
        var device: String
        /// Only for this device.
        var to: String?
        var version: UUID
        var piece: Int
        var pieces: Int
        var data: String
    }

    /// The list of devices is open somewhere: whoever doesn't play loads the song silently (26).
    struct Prepare: Codable, Sendable {
        static let event = "prepare"
        var device: String
    }

    /// Go on here with the queue that was just sent. A song that plays goes on there until this device has sound; its `State` ends it there (26).
    struct Take: Codable, Sendable {
        static let event = "take"
        var to: String
        var started: Int
        var version: UUID
        var place: QueuePlace
        var plays: Bool
    }

    /// The music stays where it is: the one that sent it changed their mind, or it has no sound where it should go.
    struct Stay: Codable, Sendable {
        static let event = "stay"
        var to: String
        var device: String
    }

    /// A button, pressed on another device.
    struct Press<Song: Codable & Sendable>: Codable, Sendable {
        static var event: String { "press" }
        enum Button: String, Codable, Sendable { case play, pause, next, previous, retry, seek, jump, move, remove, clear, shuffle, repeats, add }
        var to: String
        var button: Button
        var entry: UUID?
        var place: Int?
        var seconds: Double?
        var songs: [Song]?
    }

    /// Whoever plays: say everything.
    struct Ask: Codable, Sendable {
        static let event = "ask"
        var device: String
    }

    /// Vela closes on this device.
    struct Bye: Codable, Sendable {
        static let event = "bye"
        var device: String
    }

    static let pieceSize = 150_000

    static func pieces(of text: String) -> [String] {
        let bytes = Array(text.utf8)
        return stride(from: 0, to: max(bytes.count, 1), by: pieceSize).map { String(decoding: bytes[$0..<min($0 + pieceSize, bytes.count)], as: UTF8.self) }
    }
}

/// Which device plays. Every press on play gets a number above all numbers known, so the clocks needn't agree.
struct PlayingDevice: Equatable, Sendable {
    /// So long after a pause the device where play is pressed becomes the one that plays (22).
    static let rest: Double = 600

    let me: String
    private(set) var started = 0
    private(set) var starter = ""
    /// The device that plays instead of this one.
    private(set) var other: String?

    init(me: String) { self.me = me }

    enum Answer: Equatable, Sendable {
        /// It is the one that plays; this one shows its song.
        case follow
        /// Both play, and this one began later: tell it, so that it pauses (23).
        case object
        case nothing
    }

    private func isAfter(_ number: Int, _ device: String) -> Bool { (number, device) > (started, starter) }

    /// Play was pressed here. `above`: a number known from elsewhere.
    mutating func start(now: Date, above: Int = 0) {
        started = max(Int(now.timeIntervalSince1970 * 1000), started + 1, above + 1)
        starter = me
        other = nil
    }

    mutating func heard(from device: String, started number: Int, isPlaying: Bool, rested: Double?, whilePlaying: Bool) -> Answer {
        guard device != me else { return .nothing }
        let isKnown = device == starter && number >= started
        // Someone who plays is followed by someone who doesn't, whoever began later.
        guard isKnown || isAfter(number, device) || (isPlaying && !whilePlaying && other == nil) else {
            return isPlaying && whilePlaying && other == nil ? .object : .nothing
        }
        (started, starter) = (number, device)
        other = !isPlaying && (rested ?? 0) >= Self.rest ? nil : device
        return .follow
    }

    /// The queue on the server. True: it is newer than what is here.
    mutating func stored(by device: String, started number: Int, whilePlaying: Bool) -> Bool {
        guard other == nil, !whilePlaying, isAfter(number, device) else { return false }
        (started, starter) = (number, device)
        return true
    }

    /// The other device is closed, can't be reached, or has rested long enough: play now plays here.
    mutating func leave() { other = nil }
}
