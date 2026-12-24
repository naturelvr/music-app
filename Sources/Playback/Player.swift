import AVFoundation
import Combine
import Foundation
import MediaPlayer
import Observation
import UIKit

/// One song in the play queue.
struct QueueEntry: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case preparing
        /// Preparing failed; tries again later.
        case retrying(String)
        case ready
        case playing
        case played
        case skipped(String)
    }

    var id = UUID()
    let videoID: String
    /// Nil when played by bare ID from the debug screen.
    let song: Song?
    /// The search query and the position in its results, for the "not available" log.
    let query: String?
    let position: Int?
    var status: Status = .waiting
    /// Where the song came from. Kept when the song moves in the queue.
    var source: QueueSource = .list

    var title: String { song?.title ?? videoID }

    var isSkipped: Bool {
        if case .skipped = status { return true }
        return false
    }
}

/// Where a queue entry came from.
enum QueueSource: String, Codable {
    /// Part of the list the queue was started from (Liked songs; the tapped song of a single queue).
    case list
    /// Added by the user (Add to Queue, Build B); plays before autoplay songs.
    case userAdded
    /// Similar songs from a song's radio: after a single song, and after a list ends (0.36.0).
    case autoplay
}

/// What the queue was started from.
struct QueueContext: Codable, Equatable {
    enum Kind: String, Codable {
        /// A list (Liked songs, playlists, albums): autoplay follows its last song (0.36.0).
        case list
        /// One song from Search or Home: autoplay fills the queue.
        case single
    }
    var kind: Kind
    /// Stable English name ("Liked Songs", "Recent searches", "Recently played", "Quick picks", "Debug").
    /// For the debug log.
    var name: String

    static let likedSongs = "Liked Songs"
    static let recentSearches = "Recent searches"
    /// Search's results (0.34.1).
    static let search = "Search"
    static let recentlyPlayed = "Recently played"
    static let quickPicks = "Quick picks"
    static let debug = "Debug"
    /// A playlist page's "Recommended songs" rows (0.15.0); playlists use their own name.
    static let recommended = "Recommended songs"
}

/// Sleep timer options (0.14.0). In memory only, never saved.
enum SleepChoice: Hashable {
    case minutes(Int)
    /// Pause when the current song ends instead of moving on.
    case endOfTrack
}

enum RepeatMode: String, Codable {
    case off, all, one

    var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// Plays a queue with AVQueuePlayer. Holds at most two items: the current
/// song and the prepared next one, which is resolved as soon as the current
/// one starts playing.
///
/// Failure rules:
/// - Bot check (a client's reason says so): stop, no skipping or retrying; no
///   extraction for 5, then 15, then 60 minutes. One manual retry in the first back-off.
/// - Network errors and timeouts: wait for the network and retry; never skipped,
///   never counted toward the skip limit.
/// - Age-restricted / not available: skipped, counted.
/// - Other extraction errors: retried (15 s, then at song end), then skipped, counted.
/// - 3 skips in a row: stop (after the current song, if one is playing).
/// - No internet for 5 s (`OfflineMode`, 0.43.0): the queue goes to the next song on the phone; when none
///   is left it waits. Songs passed over aren't skipped: they play again with internet.
///
/// Queue (0.13.0): `queue` is the play order (shuffled when shuffle is on); `originalOrder` keeps
/// the order without shuffle. Single queues (Search, Home) get autoplay songs from the song's radio;
/// lists get them near their end (0.36.0). The queue is saved to `queue.json` and restored paused at launch.
@MainActor
@Observable
final class Player {
    enum State: Equatable {
        case idle
        case resolving
        case buffering
        case playing
        case paused
        case failed
    }

    private(set) var state: State = .idle {
        didSet {
            if state == .paused {
                if pausedSince == nil { pausedSince = Date() }
            } else {
                pausedSince = nil
                if state != .failed && state != .idle { pausedOnPurpose = false }
            }
            if state != .resolving && state != .buffering { endResumeTask() }
            checkOfflineLater()
            // Paused, failed or stopped: the old song of a crossfade doesn't play on alone.
            if state == .paused || state == .failed || state == .idle { stopCrossfade() }
            updateLoadingSign()
            updateBackgroundMarker()
            updateNowPlaying()
        }
    }
    /// The play order.
    private(set) var queue: [QueueEntry] = []
    private(set) var currentIndex: Int? {
        didSet { currentChanged() }
    }
    private(set) var context: QueueContext?
    private(set) var shuffle = false
    private(set) var repeatMode: RepeatMode = .off
    /// Debug screen: "Queue: …" and "Autoplay: …".
    private(set) var queueDebugLine = "Queue: empty"
    private(set) var autoplayDebugLine = "Autoplay: 0 ready, 0 urls prepared"
    private(set) var savedDebugLine = "Saved songs: not counted yet"
    private(set) var aheadDebugLine = "Links on screen: none yet"
    /// The current song's stream.
    private(set) var stream: ResolvedStream?
    /// The current song's real length in seconds, if known.
    private(set) var currentDuration: Double?
    /// The last failure's full text with its time, for the debug screen.
    private(set) var lastErrorText: String?
    /// Why the current song failed (while `state` is failed).
    private var failure: PlaybackProblem = .other
    /// A song has been loading for longer than `loadingSignDelay` (0.26.0): time to show it. Songs
    /// that are ready never show the sign.
    private(set) var showsLoading = false
    @ObservationIgnored private var loadingSignTask: Task<Void, Never>?
    private static let loadingSignDelay: Duration = .milliseconds(400)
    /// Short failure text for the bar. Nil means generic.
    private(set) var shortError: String?
    /// Whether Retry works right now.
    private(set) var canRetry = true
    /// When Retry becomes available (end of a bot-check back-off).
    private(set) var retryAvailableAt: Date?
    /// Offline: the song starts by itself once the network is back.
    private(set) var waitsForNetwork = false

    /// Why nothing plays, in plain terms; nil while all is well.
    var problem: PlaybackProblem? {
        if state == .failed { return failure }
        return waitsForNetwork && (state == .resolving || state == .buffering) ? .offline : nil
    }

    /// While the DJ goes from one song to the next (0.48.0), on the beat or with a fade (0.49.0). The new one is
    /// already `currentEntry`; the old one stays the song on screen until both have played together.
    struct Mixing: Equatable {
        enum Part { case ahead, first, second }

        let entry: QueueEntry
        let duration: Double?
        /// How long both play, in seconds.
        let length: Double
        /// `ahead` until the new song sounds. In the second half the covers blend.
        var part = Part.ahead
    }

    private(set) var mixing: Mixing?

    /// The song that is shown: player, mini player, lock screen, lists.
    var shownEntry: QueueEntry? { mixing?.entry ?? currentEntry }
    var shownSong: Song? { shownEntry?.song }
    var shownDuration: Double? { if let mixing { mixing.duration } else { currentDuration } }
    /// The song whose cover fills the player.
    var coverEntry: QueueEntry? { mixing?.part == .second ? currentEntry : shownEntry }
    /// It plays, or the old song of a mix does.
    var isSounding: Bool { state == .playing || mixing != nil }

    var currentEntry: QueueEntry? { currentIndex.flatMap { queue.indices.contains($0) ? queue[$0] : nil } }
    var nowPlaying: Song? { currentEntry?.song }
    var lastVideoID: String? { currentEntry?.videoID }
    var hasNext: Bool { currentIndex.flatMap { nextPlayableIndex(after: $0) } != nil }
    /// The song that follows by itself.
    var nextSong: Song? { currentIndex.flatMap { nextPlayableIndex(after: $0) }.flatMap { queue[$0].song } }
    /// The next few in play order.
    func nextSongs(_ count: Int) -> [Song] {
        Array(upcoming.lazy.filter { !$0.isSkipped }.compactMap(\.song).prefix(count))
    }
    /// Entries after the current one in play order.
    private var upcoming: ArraySlice<QueueEntry> {
        guard let current = currentIndex, current + 1 < queue.count else { return [] }
        return queue[(current + 1)...]
    }

    private static let resolveTimeout: Double = 20
    /// The direct way, its setup and a second try included; after this `resolver` takes over.
    private static let directTimeout: Double = 6
    private static let bufferTimeout: Double = 15
    private static let loadRestDelay: Duration = .seconds(10)
    private static let prepareRetryDelay: Duration = .seconds(15)
    private static let networkRetryDelays: [Duration] = [.seconds(5), .seconds(15), .seconds(30), .seconds(60)]
    private static let maxNetworkAttempts = 6
    /// Minimum time between an extraction failure and the next extraction.
    private static let failureSpacing: Duration = .seconds(3)
    private static let maxSkipsInARow = 3
    /// Stream URLs are reused until this long before they expire.
    private static let cacheMargin: TimeInterval = 10 * 60

    private enum FailureKind { case network, botCheck, backingOff, permanent, other }
    private enum StopReason { case botCheck, skipLimit(String) }

    @ObservationIgnored private let resolver: any StreamResolver
    /// Tried before `resolver`: much faster, but not for every song (0.29.0).
    @ObservationIgnored private let directLinks = DirectLinkSource()
    /// Songs whose direct link failed: `resolver` gets their links for the rest of the session.
    @ObservationIgnored private var needsFullExtraction: Set<String> = []
    /// Tells `directLinks` about a failure; the next request waits for it, so it gets a new visitor ID.
    @ObservationIgnored private var directFailure: Task<Void, Never>?
    /// Songs whose first direct link failed. They get one more before `needsFullExtraction`.
    @ObservationIgnored private var directRetried: Set<String> = []
    /// Links per queue entry that never sent a byte.
    @ObservationIgnored private var silentLinks: [UUID: Int] = [:]
    @ObservationIgnored private var loadRest: Task<Void, Never>?
    /// Links for songs on screen (0.33.0): what is wanted, what is being fetched, what didn't work.
    @ObservationIgnored private var aheadWanted: [LinksAheadRules.Row] = []
    @ObservationIgnored private var aheadTask: Task<Void, Never>?
    /// Requests since the list last came to a stop.
    @ObservationIgnored private var aheadAsked = 0
    @ObservationIgnored private var aheadRunning: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var aheadFailed: Set<String> = []
    @ObservationIgnored private var aheadAllowance = LinksAheadAllowance()
    @ObservationIgnored private var aheadFetched = 0
    /// Waits until the current song has been listened to long enough to keep it.
    @ObservationIgnored private var saveWait: Task<Void, Never>?
    @ObservationIgnored private let metrics: Metrics
    /// Replaced only when iOS resets its audio system.
    @ObservationIgnored private var player = Player.makePlayer()
    @ObservationIgnored private var playerObservers: Set<AnyCancellable> = []
    @ObservationIgnored private var itemObservers: [ObjectIdentifier: Set<AnyCancellable>] = [:]
    /// Which queue entry each AVPlayerItem belongs to.
    @ObservationIgnored private var itemEntry: [ObjectIdentifier: UUID] = [:]
    @ObservationIgnored private var entryStream: [UUID: ResolvedStream] = [:]
    @ObservationIgnored private var entryDuration: [UUID: (seconds: Double, source: String)] = [:]
    @ObservationIgnored private var streamCache: [String: ResolvedStream] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var prepareAttempts: [UUID: Int] = [:]
    @ObservationIgnored private var networkAttempts: [UUID: Int] = [:]
    @ObservationIgnored private var playbackRetries: [UUID: Int] = [:]
    /// Where to continue a song that is resolved again after failing mid-way.
    @ObservationIgnored private var resumeAt: [UUID: CMTime] = [:]
    /// Where the current song was told to continue, until it makes sound: a failed item may still report 0.
    @ObservationIgnored private var continueAt: (entryID: UUID, position: CMTime)?
    /// Links already written to the "Links per song" log ("entry|url"), so each is logged once.
    @ObservationIgnored private var linksRecorded: Set<String> = []
    @ObservationIgnored private var skipsInARow = 0
    /// The entry the user tapped; its failures are shown instead of skipped.
    @ObservationIgnored private var userStartedEntry: UUID?
    /// The entry Play, Shuffle or Next started: no particular song was tapped.
    @ObservationIgnored private var buttonStartedEntry: UUID?
    /// Without internet: looks whether the current song can go on.
    @ObservationIgnored private var offlineCheck: Task<Void, Never>?
    /// A saved song needs less than this to make sound.
    private static let offlineCheckDelay: Duration = .seconds(2)
    /// The current song ended before the next one was ready: start it as soon as it is.
    @ObservationIgnored private var startNextWhenReady = false
    /// Prepare the next song once the current one makes sound.
    @ObservationIgnored private var needsPrepareNext = false
    /// Stop when the current song ends instead of moving on.
    @ObservationIgnored private var stopAfterCurrent: StopReason?
    @ObservationIgnored private var backoff = BotCheckBackoff.load()
    @ObservationIgnored private var bypassBackoffOnce = false
    @ObservationIgnored private var lastExtractionFailure: ContinuousClock.Instant?
    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var nowPlayingCenter: NowPlaying?
    /// Home's play history: a song is recorded when it makes its first sound.
    @ObservationIgnored var history: PlayHistory?
    /// The queue entry last recorded, so a resume on a fresh link doesn't count twice.
    @ObservationIgnored private var historyRecordedEntry: UUID?
    /// The play log's current play (0.23.0) and the seconds heard so far; `heardSince` while it plays.
    @ObservationIgnored private var loggedPlay: LoggedPlay?
    @ObservationIgnored private var heardSince: ContinuousClock.Instant?
    @ObservationIgnored private var sessionObservers: Set<AnyCancellable> = []
    /// Where and when each video's current link was resolved (links can be tied to the IP).
    @ObservationIgnored private var linkOrigin: [String: (at: Date, network: String)] = [:]
    /// Entries whose link must be replaced on the next resume, with the reason.
    @ObservationIgnored private var staleLinks: [UUID: String] = [:]
    @ObservationIgnored private var pausedSince: Date?
    /// Paused by the user (app, lock screen) or by a removed headphone, not by an interruption.
    @ObservationIgnored private var pausedOnPurpose = false
    /// An interruption began while playing: resume if iOS says so when it ends.
    @ObservationIgnored private var resumeAfterInterruption = false
    /// Keeps the app running while a resume from the lock screen gets a new link.
    @ObservationIgnored private var resumeTaskID: UIBackgroundTaskIdentifier = .invalid

    // Queue order and history
    /// Entry IDs in the order without shuffle.
    @ObservationIgnored private var originalOrder: [UUID] = []
    /// Entries that were current before, oldest first (Previous in shuffle mode).
    @ObservationIgnored private var playedHistory: [UUID] = []
    @ObservationIgnored private var lastCurrentID: UUID?
    /// The next current change is a step back: don't add the old song to the history.
    @ObservationIgnored private var goingBack = false
    /// Loading from queue.json: no saving, no history.
    @ObservationIgnored private var restoring = false
    /// Position of the restored song until it is loaded again (shown while paused after launch).
    @ObservationIgnored private var restoredPosition: Double?

    // Autoplay
    @ObservationIgnored private let radio: any SongRadio
    @ObservationIgnored private var radioSeed: String?
    @ObservationIgnored private var radioStarted = false
    @ObservationIgnored private var radioContinuation: String?
    /// The song whose radio it is: the seed, or its song if the seed is a music video (0.50.0).
    @ObservationIgnored private var radioSource: String?
    /// Songs chosen but not in the queue: autoplay was switched off, or the list repeats.
    @ObservationIgnored private var radioBuffer: [Song] = []
    /// What the radios asked so far still have (0.50.0); the first song's radio is the first.
    @ObservationIgnored private var radioPools: [[Song]] = []
    /// Songs whose radio was asked for in this queue.
    @ObservationIgnored private var radioAsked: Set<String> = []
    /// The person's taste (0.50.0); set by `AppModel`.
    @ObservationIgnored var taste: AutoplayTaste?
    /// Heard to the end in this queue, newest first: their radios bring more like them.
    @ObservationIgnored private var finishedSongs: [Song] = []
    @ObservationIgnored private var artistSkips = ArtistSkips()
    @ObservationIgnored private var radioTask: Task<Void, Never>?
    @ObservationIgnored private var radioGeneration = UUID()
    /// The first radio request failed: try once more when the seed song is half played.
    @ObservationIgnored private var radioRetryPending = false
    @ObservationIgnored private var radioRetryUsed = false
    @ObservationIgnored private var radioFailure: String?
    /// Songs taken out with Clear: autoplay doesn't bring them back in this queue (0.36.0).
    @ObservationIgnored private var radioDismissed: Set<String> = []
    /// Times in a row that nothing new was found.
    @ObservationIgnored private var radioEmptyRounds = 0
    /// The setting as last seen (Settings and the queue's button write it).
    @ObservationIgnored private var autoplayWasOn = PlaybackSettings.autoplay

    // Links ahead, one extraction at a time
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchAgain = false
    @ObservationIgnored private var prefetchFailed: Set<String> = []
    @ObservationIgnored private var extractionBusy = false
    @ObservationIgnored private var extractionWaiters: [CheckedContinuation<Void, Never>] = []

    // Saving
    @ObservationIgnored private let store = QueueStore()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var timeObserver: (player: AVQueuePlayer, token: Any)?

    // Sleep timer (0.14.0), in memory only
    /// The chosen option; nil = off.
    private(set) var sleepChoice: SleepChoice?
    /// When a timed sleep timer runs out (nil for off and End of track).
    private(set) var sleepEndsAt: Date?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    /// The sleep timer's part of the volume (1 = full).
    @ObservationIgnored private var sleepLevel: Float = 1

    // Crossfade (0.37.0)
    /// The next song, loading in a second player shortly before the fade. Its item isn't registered
    /// yet: if it fails, the copy queued in `player` follows as without a fade.
    @ObservationIgnored private var standby: Standby?
    @ObservationIgnored private var standbyTask: Task<Void, Never>?
    /// The old song while it fades out. `player` is already the new song's.
    @ObservationIgnored private var tail: (player: AVQueuePlayer, videoID: String, level: Float, even: Float)?
    @ObservationIgnored private var tailTask: Task<Void, Never>?
    /// The crossfade's part of the volume of `player`.
    @ObservationIgnored private var fadeInLevel: Float = 1
    // DJ (0.47.0)
    @ObservationIgnored private var pair: DJPair?
    @ObservationIgnored private var pairTask: Task<Void, Never>?
    /// The new song goes back to its own speed after a mix.
    @ObservationIgnored private var rateTask: Task<Void, Never>?
    /// The bass filters of the items that play from a file, for as long as the items live.
    @ObservationIgnored private let bassFilters = NSMapTable<AVPlayerItem, BassFilter>.weakToStrongObjects()
    // Even volume (0.44.0)
    @ObservationIgnored private var loudness = SongLoudness()
    /// The current song's part of the volume. Set when it starts and never changed in the middle of it.
    @ObservationIgnored private var evenLevel: (entryID: UUID, level: Float)?
    /// What the player has now: the same, except around a song change.
    @ObservationIgnored private var evenNow: Float = 1
    @ObservationIgnored private var evenGlide: Task<Void, Never>?
    @ObservationIgnored private var evenEnd: (player: AVQueuePlayer, token: Any)?

    /// The song and reason last logged for "No crossfade".
    @ObservationIgnored private var crossfadeNote: String?

    /// Why nothing is loaded while paused (the sleep timer stopped before the next song), for the resume log.
    @ObservationIgnored private var unloadedReason: String?

    // Debug
    @ObservationIgnored private var pendingTiming: (tap: ContinuousClock.Instant, resolved: ContinuousClock.Instant, attempts: Int)?
    /// The user's tap that started the current song, kept across failed attempts and retries.
    @ObservationIgnored private var tapStart: (entryID: UUID, at: ContinuousClock.Instant, attempts: Int)?
    @ObservationIgnored private var trace: BufferTrace?
    @ObservationIgnored private var soundStartedAt: ContinuousClock.Instant?
    @ObservationIgnored private var previousEnded: (at: ContinuousClock.Instant, videoID: String, nextWasReady: Bool)?

    private static let backgroundMarkerKey = "playingInBackgroundSince"
    /// Updated on every state change while playing in the background: roughly when the session was last alive.
    private static let lastSeenKey = "lastSeenPlayingInBackground"

    init(resolver: any StreamResolver, metrics: Metrics, radio: any SongRadio = YTMusicRadio()) {
        self.resolver = resolver
        self.metrics = metrics
        self.radio = radio

        if let since = UserDefaults.standard.object(forKey: Self.backgroundMarkerKey) as? Date {
            metrics.previousSessionEndedWhilePlaying = since
            metrics.previousSessionLastSeen = UserDefaults.standard.object(forKey: Self.lastSeenKey) as? Date
            UserDefaults.standard.removeObject(forKey: Self.backgroundMarkerKey)
        }
        if backoff.isActive() {
            metrics.recordQueueEvent("Bot-check back-off active until \(Self.clock(backoff.until))")
        }

        nowPlayingCenter = NowPlaying(handlers: NowPlaying.Handlers(
            play: { [weak self] in self?.remotePlay() ?? false },
            pause: { [weak self] in self?.remotePause() ?? false },
            toggle: { [weak self] in
                guard let self else { return false }
                return self.state == .playing || self.state == .buffering ? self.remotePause() : self.remotePlay()
            },
            next: { [weak self] in
                guard let self, self.hasNext || self.mixing != nil else { return false }
                self.next()
                return true
            },
            previous: { [weak self] in
                guard let self, self.currentIndex != nil else { return false }
                self.previous()
                return true
            },
            seek: { [weak self] seconds in self?.seek(to: seconds) ?? false },
            log: { [weak self] line in self?.metrics.recordQueueEvent(line) }
        ))

        observePlayer()
        observeSession()
        restore()
        OfflineMode.shared.onChange = { [weak self] in self?.internetChanged() }
    }

    /// `initial`: also report the player's state as it is now. Not for a crossfade, which puts the new
    /// song in place itself: a late "paused" from before its start would stop it.
    private func observePlayer(initial: Bool = true) {
        let options: NSKeyValueObservingOptions = initial ? [.initial, .new] : [.new]
        playerObservers = []
        player.publisher(for: \.timeControlStatus, options: options)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                MainActor.assumeIsolated { self?.timeControlChanged(status) }
            }
            .store(in: &playerObservers)

        if let old = timeObserver { old.player.removeTimeObserver(old.token) }
        let interval = CMTime(seconds: QueueValues.Engine.positionSaveInterval, preferredTimescale: 1000)
        let token = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.periodicTick() }
        }
        timeObserver = (player, token)

        player.publisher(for: \.currentItem, options: options)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] item in
                MainActor.assumeIsolated { self?.currentItemChanged(item) }
            }
            .store(in: &playerObservers)
    }

    private func observeSession() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        // iOS posts these on another thread: read them on the main thread only.
        center.publisher(for: AVAudioSession.interruptionNotification, object: session)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let interruption = Interruption(note: note)
                MainActor.assumeIsolated { self?.interrupted(interruption) }
            }
            .store(in: &sessionObservers)

        center.publisher(for: AVAudioSession.routeChangeNotification, object: session)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                    .flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
                MainActor.assumeIsolated { self?.routeChanged(reason) }
            }
            .store(in: &sessionObservers)

        center.publisher(for: AVAudioSession.mediaServicesWereResetNotification, object: session)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.mediaServicesReset() }
            }
            .store(in: &sessionObservers)

        // Autoplay switched in Settings, in the queue or by an import.
        center.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.autoplaySettingChanged() }
            }
            .store(in: &sessionObservers)
    }

    // MARK: Controls

    /// Plays a list (Liked songs): the queue is the whole list, starting at `songs[index]`; autoplay
    /// adds similar songs near its end (0.36.0).
    /// `shuffle`: nil keeps the current shuffle setting. With shuffle on, the start song plays first
    /// and the rest follow in a random order.
    func playList(_ songs: [Song], startAt index: Int, context name: String, shuffle: Bool? = nil) {
        guard songs.indices.contains(index) else { return }
        let entries = songs.enumerated().map { i, song in
            QueueEntry(videoID: song.videoID, song: song, query: nil, position: i + 1, source: .list)
        }
        if let shuffle { self.shuffle = shuffle }
        replaceQueue(with: entries, startAt: index, context: QueueContext(kind: .list, name: name))
    }

    /// The Play and Shuffle buttons: from the first song, or from a random one. Without internet from
    /// one that is on the phone, if any is (0.43.0).
    func playAll(_ songs: [Song], shuffled: Bool, context name: String) {
        let offline = OfflineMode.shared
        let playable = offline.isOn ? songs.indices.filter { offline.canPlay(songs[$0].videoID) } : []
        let choices = playable.isEmpty ? Array(songs.indices) : playable
        guard let start = shuffled ? choices.randomElement() : choices.first else { return }
        playList(songs, startAt: start, context: name, shuffle: shuffled)
        buttonStartedEntry = currentEntry?.id
    }

    /// Plays one song from Search or Home; autoplay adds the song's radio after it.
    /// `recordAtTap`: the song goes into the play history now (Search taps, Nikola 15 Dec), and the
    /// first-sound rule skips it so it isn't counted twice. Other callers keep the first-sound rule.
    func playSingle(_ song: Song, context name: String, query: String? = nil, recordAtTap: Bool = false) {
        let entry = QueueEntry(videoID: song.videoID, song: song, query: query, position: nil, source: .list)
        replaceQueue(with: [entry], startAt: 0, context: QueueContext(kind: .single, name: name))
        startRadio(seed: song.videoID)
        if recordAtTap, let entry = queue.first, let song = entry.song {
            historyRecordedEntry = entry.id
            if let history {
                history.record(song)
                startLoggedPlay(song, log: history.log)
                metrics.recordQueueEvent("History: recorded \(song.videoID) at the tap (Search)")
            } else {
                metrics.recordQueueEvent("History: not recorded \(song.videoID): no history store")
            }
        }
    }

    /// Debug: play one bare video ID.
    func play(videoID: String) {
        let id = videoID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        replaceQueue(with: [QueueEntry(videoID: id, song: nil, query: nil, position: nil)], startAt: 0,
                     context: QueueContext(kind: .single, name: QueueContext.debug))
        startRadio(seed: id)
    }

    /// Shuffle on: everything except the current song gets a random order once (Fisher-Yates, Swift's
    /// `shuffled()`), the current song first and the user-added songs still to play right after it in
    /// their order. Shuffle off: back to the original order, continuing from the current song's place
    /// in it, with the user-added songs still to play right after it (`QueueOrdering`, 0.14.0).
    func toggleShuffle() {
        shuffle.toggle()
        if let current = currentIndex, queue.count > 1 {
            let currentID = queue[current].id
            let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
            let isAdded = { (id: UUID) in byID[id]?.source == .userAdded }
            let isList = context?.kind == .list
            let ids = queue.map(\.id)
            if shuffle {
                queue = QueueOrdering.shuffleOn(order: ids, current: current, isUserAdded: isAdded) { rest in
                    // A list's own songs stay before the similar ones.
                    isList ? QueueOrdering.listFirst(rest.shuffled()) { byID[$0]?.source == .autoplay } : rest.shuffled()
                }
                    .compactMap { byID[$0] }
            } else {
                let order = QueueOrdering.shuffleOff(order: ids, current: current, original: originalOrder, isUserAdded: isAdded)
                queue = order.compactMap { byID[$0] }
                originalOrder = queue.map(\.id)
            }
            currentIndex = index(of: currentID)
            resyncNext()
        }
        metrics.recordQueueEvent("Shuffle \(shuffle ? "on" : "off")")
        queueChanged()
    }

    /// Off -> all -> one -> off. Repeat one keeps the next song out of the player (links are still
    /// prepared); repeat all wraps to the start and stops autoplay refills.
    func cycleRepeat() {
        repeatMode = repeatMode.next
        metrics.recordQueueEvent("Repeat \(repeatMode.rawValue)")
        // A repeated list is only the list.
        if repeatMode == .all, context?.kind == .list { withdrawAutoplay() }
        resyncNext()
        checkAutoplayRefill()
        queueChanged()
    }

    /// Whether Retry should be offered at `date`.
    func retryEnabled(at date: Date) -> Bool {
        if let until = retryAvailableAt, until <= date { return true }
        return canRetry
    }

    func retry() {
        guard let index = currentIndex, retryEnabled(at: Date()) else { return }
        if backoff.isActive() {
            guard backoff.manualRetryAvailable else { return }
            backoff.useManualRetry()
            backoff.save()
            bypassBackoffOnce = true
            metrics.recordQueueEvent("Manual retry during bot-check back-off")
        }
        startEntry(index, userInitiated: true, fresh: true)
    }

    /// The play / pause button everywhere: with a problem it is Retry.
    func playPauseTapped() {
        if problem != nil { retry() } else { togglePause() }
    }

    private func updateLoadingSign() {
        guard state == .resolving || state == .buffering else {
            loadingSignTask?.cancel()
            loadingSignTask = nil
            if showsLoading { showsLoading = false }
            return
        }
        guard loadingSignTask == nil else { return }
        loadingSignTask = Task { [weak self] in
            try? await Task.sleep(for: Self.loadingSignDelay)
            guard !Task.isCancelled else { return }
            self?.showsLoading = true
        }
    }

    func togglePause() {
        switch state {
        case .playing, .buffering:
            player.pause()
            watchdog?.cancel()
            state = .paused
            pausedOnPurpose = true
        case .paused:
            resume(source: "user")
        default:
            break
        }
    }

    /// The next song in play order (also with repeat one: only a natural end repeats).
    func next() {
        if mixing != nil {
            // The next song is the one that is coming in: it goes on alone.
            metrics.recordQueueEvent("DJ: Next during the mix")
            stopCrossfade()
            return
        }
        guard let playing = currentIndex, nextPlayableIndex(after: playing) != nil else { return }
        // Can take songs out of the queue.
        logEndedByNext()
        guard let index = currentIndex, let next = nextPlayableIndex(after: index) else { return }
        stopCrossfade()
        if next != index, queue[next].status == .ready, player.items().count > 1 {
            previousEnded = nil
            queue[index].status = .played
            let level = songLevel(of: queue[next])
            if level < evenNow { setEvenNow(level) }
            player.advanceToNextItem()
        } else {
            startEntry(next, userInitiated: true)
            buttonStartedEntry = queue[next].id
        }
    }

    /// Current position in seconds. Not observed: the Now Playing screen polls it while visible.
    var elapsedSeconds: Double {
        guard player.currentItem != nil else { return restoredPosition ?? 0 }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    /// Where the shown song is.
    var shownElapsed: Double {
        guard mixing != nil, let seconds = tail?.player.currentTime().seconds else { return elapsedSeconds }
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    /// For the progress bar (0.39.0): a song that continues somewhere shows that place from the start, not
    /// 0:00 until the player has got there.
    var shownSeconds: Double {
        guard !isSounding, let id = currentEntry?.id,
              let place = resumeAt[id] ?? (continueAt?.entryID == id ? continueAt?.position : nil) else { return shownElapsed }
        return max(elapsedSeconds, place.seconds)
    }

    /// Restarts the song if it's past 3 s, otherwise goes back one: in shuffle mode through the songs
    /// that really played (history), otherwise the song before in the order. Without internet to one
    /// that is on the phone.
    func previous() {
        if goBack(to: 0) { return }
        guard let index = currentIndex else { return }
        if elapsedSeconds > QueueValues.Engine.previousRestartAfter {
            _ = seek(to: 0)
            return
        }
        if shuffle {
            while let id = playedHistory.popLast() {
                if let i = self.index(of: id), i != index, !queue[i].isSkipped, canPlayNow(queue[i]) {
                    goingBack = true
                    startEntry(i, userInitiated: true)
                    return
                }
            }
            _ = seek(to: 0)
            return
        }
        if let previous = queue.indices[..<index].last(where: { !queue[$0].isSkipped && canPlayNow(queue[$0]) }) {
            goingBack = true
            startEntry(previous, userInitiated: true)
        } else {
            _ = seek(to: 0)
        }
    }

    /// Seeks within the real length (never into AVPlayer's doubled part).
    @discardableResult
    func seek(to seconds: Double) -> Bool {
        guard player.currentItem != nil else {
            // Restored after launch and not loaded yet: remember where to start.
            guard restoredPosition != nil, let entry = currentEntry else { return false }
            restoredPosition = max(seconds, 0)
            resumeAt[entry.id] = seconds > 1 ? CMTime(seconds: seconds, preferredTimescale: 1000) : nil
            savePosition()
            return true
        }
        if goBack(to: seconds) { return true }
        stopCrossfade()
        var target = max(seconds, 0)
        if let duration = currentDuration { target = min(target, max(duration - 0.5, 0)) }
        let place = CMTime(seconds: target, preferredTimescale: 1000)
        // Not started yet: it continues here now, not where it was (0.39.0).
        if let id = currentEntry?.id {
            if resumeAt[id] != nil { resumeAt[id] = place }
            if continueAt?.entryID == id { continueAt = (id, place) }
        }
        player.seek(to: place) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.updateNowPlaying() } }
        }
        return true
    }

    /// During a mix Previous, the progress bar and a tap on the lyrics mean the song that is shown: the mix
    /// ends and that one goes on from there. False without a mix.
    private func goBack(to seconds: Double) -> Bool {
        guard let mixing, let index = index(of: mixing.entry.id) else { return false }
        let id = mixing.entry.id
        let place = min(max(seconds, 0), max((mixing.duration ?? .infinity) - 0.5, 0))
        metrics.recordQueueEvent(String(format: "DJ: back to %@ at %.0f s during the mix", mixing.entry.videoID, place))
        goingBack = true
        if playedHistory.last == id { playedHistory.removeLast() }
        resumeAt[id] = place > 1 ? CMTime(seconds: place, preferredTimescale: 1000) : nil
        startEntry(index, userInitiated: true)
        return true
    }

    // MARK: Remote commands

    private func remotePlay() -> Bool {
        switch state {
        case .paused:
            togglePause()
            return true
        case .failed where retryEnabled(at: Date()):
            retry()
            return true
        default:
            return false
        }
    }

    private func remotePause() -> Bool {
        guard state == .playing || state == .buffering else { return false }
        togglePause()
        return true
    }

    // MARK: Resuming

    /// Continues after a pause. A link that expires soon, was resolved on another
    /// network, failed while paused, or belongs to a reset player is replaced first,
    /// keeping the position; otherwise playback continues at once.
    private func resume(source: String) {
        guard state == .paused, let index = currentIndex else { return }
        cancelSleepFade()
        // A timed sleep timer that ran out while the app was suspended: the user plays again, so it just ends.
        if let end = sleepEndsAt, end <= Date() { clearSleepTimer(reason: "ran out while suspended; cleared at resume") }
        let unloaded = unloadedReason
        unloadedReason = nil
        let entry = queue[index]
        let item = player.currentItem
        let pausedMinutes = pausedSince.map { Date().timeIntervalSince($0) / 60 } ?? 0
        state = .buffering
        if isInBackground { beginResumeTask() }

        Task {
            let network = await Connectivity.signature()
            // The user may have paused again, or started something else, meanwhile.
            guard self.state == .buffering, self.player.currentItem === item, self.currentIndex == index else { return }

            var nextNote = ""
            if let nextItem = self.player.items().first(where: { $0 !== item }),
               let nextID = self.itemEntry[ObjectIdentifier(nextItem)], let next = self.index(of: nextID),
               let reason = self.staleReason(for: self.queue[next], network: network) {
                self.unregister(nextItem)
                self.player.remove(nextItem)
                self.updateActionAtEnd()
                self.streamCache[self.queue[next].videoID] = nil
                self.queue[next].status = .waiting
                self.staleLinks[nextID] = nil
                self.needsPrepareNext = true
                nextNote = "; next song's link dropped (\(reason)), preparing it again"
            }

            let reason = item == nil
                ? (unloaded ?? (self.restoredPosition != nil ? "restored after launch, not loaded yet" : "audio system was reset"))
                : self.staleReason(for: entry, network: network)
            let head = String(format: "Resume (%@) after %.0f min: %@", source, pausedMinutes, self.linkSummary(entry, network: network))

            guard let reason else {
                self.metrics.recordQueueEvent(head + " -> same link" + nextNote)
                self.activateSession()
                self.player.play()
                self.startWatchdog()
                return
            }
            if item != nil && self.backoff.isActive() {
                self.metrics.recordQueueEvent(head + " -> \(reason), but bot-check back-off is active: trying the old link" + nextNote)
                self.activateSession()
                self.player.play()
                self.startWatchdog()
                return
            }
            self.metrics.recordQueueEvent(head + " -> new link (\(reason))" + nextNote)
            if let item, self.resumeAt[entry.id] == nil {
                let position = item.currentTime()
                if position.seconds > 1 { self.resumeAt[entry.id] = position }
            }
            self.staleLinks[entry.id] = nil
            // After a reset the cached link is still good; otherwise get a new one.
            self.startEntry(index, userInitiated: entry.id == self.userStartedEntry, fresh: item != nil, keepNext: true)
        }
    }

    /// Why `entry`'s link shouldn't be used any more, or nil if it's fine.
    private func staleReason(for entry: QueueEntry, network: String) -> String? {
        if let reason = staleLinks[entry.id] { return reason }
        if entryStream[entry.id]?.isSaved == true { return nil }
        if let expires = entryStream[entry.id]?.expiresAt, expires.timeIntervalSinceNow < Self.cacheMargin {
            let minutes = Int((expires.timeIntervalSinceNow / 60).rounded())
            return minutes > 0 ? "link expires in \(minutes) min" : "link expired \(-minutes) min ago"
        }
        // Offline there is no other link to get, and what is loaded still plays.
        if network != Connectivity.offline, let origin = linkOrigin[entry.videoID], origin.network != network {
            return "network changed: \(origin.network) -> \(network)"
        }
        return nil
    }

    /// Age, expiry and network of `entry`'s link, for the log.
    private func linkSummary(_ entry: QueueEntry, network: String?) -> String {
        var parts: [String] = []
        if let origin = linkOrigin[entry.videoID] {
            parts.append("link \(Int(Date().timeIntervalSince(origin.at) / 60)) min old")
            if let network, network != origin.network {
                parts.append("resolved on [\(origin.network)], now [\(network)]")
            } else {
                parts.append("network [\(origin.network)]")
            }
        }
        if let expires = entryStream[entry.id]?.expiresAt {
            parts.append("expires in \(Int(expires.timeIntervalSinceNow / 60)) min")
        }
        return parts.isEmpty ? "no link info" : parts.joined(separator: ", ")
    }

    /// Debug: make the next resume (or replay) get new links, as if they had expired.
    func debugMarkLinksExpired() {
        var count = 0
        for item in player.items() {
            if let id = itemEntry[ObjectIdentifier(item)] {
                staleLinks[id] = "marked expired (debug)"
                count += 1
            }
        }
        streamCache = [:]
        metrics.recordQueueEvent("Debug: \(count) queued link(s) marked expired; cached links cleared")
    }

    private func beginResumeTask() {
        endResumeTask()
        resumeTaskID = UIApplication.shared.beginBackgroundTask(withName: "Resume playback") { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.metrics.recordQueueEvent("Background time for resuming ran out")
                    self?.endResumeTask()
                }
            }
        }
    }

    private func endResumeTask() {
        guard resumeTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(resumeTaskID)
        resumeTaskID = .invalid
    }

    // MARK: Interruptions and audio route

    private struct Interruption {
        /// Nil if iOS sent an unknown type.
        let began: Bool?
        let shouldResume: Bool
        let reason: UInt?

        init(note: Notification) {
            let info = note.userInfo ?? [:]
            let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            began = type.map { $0 == .began }
            let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            shouldResume = options.contains(.shouldResume)
            reason = info[AVAudioSessionInterruptionReasonKey] as? UInt
        }
    }

    private func interrupted(_ interruption: Interruption) {
        switch interruption.began {
        case true?:
            // iOS has paused (or is pausing) the player. Resume later only if we were
            // playing, not if the user had paused.
            let wasPlaying = state == .playing || state == .buffering || (state == .paused && !pausedOnPurpose)
            resumeAfterInterruption = wasPlaying && player.currentItem != nil
            metrics.recordQueueEvent("Interruption began (state \(state), reason \(interruption.reason.map { "\($0)" } ?? "-"), will resume if told: \(resumeAfterInterruption))")
            if state == .playing || state == .buffering {
                watchdog?.cancel()
                pendingTiming = nil
                state = .paused
            }
        case false?:
            let resume = resumeAfterInterruption && interruption.shouldResume && state == .paused
            metrics.recordQueueEvent("Interruption ended (shouldResume: \(interruption.shouldResume)) -> \(resume ? "resuming" : "staying paused")")
            resumeAfterInterruption = false
            if resume { self.resume(source: "after interruption") }
        case nil:
            metrics.recordQueueEvent("Interruption of unknown type")
        }
    }

    private func routeChanged(_ reason: AVAudioSession.RouteChangeReason?) {
        let name: String = switch reason {
        case .newDeviceAvailable?: "new device"
        case .oldDeviceUnavailable?: "device removed"
        case .categoryChange?: "category change"
        case .override?: "override"
        case .wakeFromSleep?: "wake from sleep"
        case .noSuitableRouteForCategory?: "no suitable route"
        case .routeConfigurationChange?: "configuration change"
        default: "other (\(reason?.rawValue ?? 0))"
        }
        let output = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portName).joined(separator: ", ")
        metrics.recordQueueEvent("Audio route: \(name), now \(output.isEmpty ? "no output" : output)")
        guard reason == .oldDeviceUnavailable else { return }
        // iOS pauses when headphones are removed; show it and don't resume on reconnect.
        resumeAfterInterruption = false
        if (state == .playing || state == .buffering) && player.rate == 0 {
            watchdog?.cancel()
            pendingTiming = nil
            state = .paused
        }
        if state == .paused { pausedOnPurpose = true }
    }

    /// iOS restarted its audio system: every player is dead. Build a new one and
    /// continue the current song where it was (or on the next resume, if paused).
    private func mediaServicesReset() {
        let wasPlaying = state == .playing || state == .buffering || state == .resolving
        let position = player.currentTime()
        metrics.recordQueueEvent("Audio system was reset (state \(state)); rebuilding the player")
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            metrics.audioSessionError = "setCategory after reset: \(error.localizedDescription)"
        }
        clearPlayer()
        player = Self.makePlayer()
        observePlayer()
        for i in queue.indices where i != currentIndex {
            switch queue[i].status {
            case .ready, .preparing, .retrying: queue[i].status = .waiting
            default: break
            }
        }
        guard let index = currentIndex, state != .idle, state != .failed else { return }
        let entry = queue[index]
        if position.isValid, position.seconds > 1 { resumeAt[entry.id] = position }
        if wasPlaying {
            startEntry(index, userInitiated: entry.id == userStartedEntry, keepNext: false)
        } else {
            state = .paused
            updateNowPlaying()
        }
    }

    // MARK: Lock screen info

    private func updateNowPlaying() {
        guard let nowPlayingCenter else { return }
        let entry = shownEntry
        let artist: String? = switch state {
        case .failed: shortError ?? "Can't play – open the app"
        default: entry?.song?.artist
        }
        let playbackState: MPNowPlayingPlaybackState = switch state {
        case .playing, .buffering, .resolving: .playing
        case .paused, .failed: .paused
        case .idle: .stopped
        }
        let elapsed = player.currentItem == nil ? 0 : shownElapsed
        nowPlayingCenter.update(NowPlaying.Snapshot(
            entryID: entry?.id,
            title: entry?.title ?? "",
            artist: artist,
            album: entry?.song?.album,
            artworkURL: entry?.song?.artworkURL,
            coverSource: entry?.song?.coverSource,
            duration: shownDuration,
            elapsed: elapsed,
            playing: isSounding,
            playbackState: playbackState,
            queueIndex: currentIndex,
            queueCount: queue.count,
            hasNext: hasNext || mixing != nil,
            hasCurrent: entry != nil
        ))
    }

    // MARK: App state

    func appMovedToBackground() {
        isInBackground = true
        updateBackgroundMarker()
        // The switch "Moving covers" may have changed for the lock screen (0.48.0).
        updateNowPlaying()
        saveNow()
        writeHeard()
    }

    // MARK: Play log (seconds heard, 0.23.0)

    private struct LoggedPlay {
        let id: UUID
        let song: Song
        /// The queue entry it belongs to.
        let entry: UUID?
        let byAutoplay: Bool
        var seconds = 0.0
        var written = 0.0
        var endedByNext = false
    }

    /// A new play: the previous one's time is written first.
    private func startLoggedPlay(_ song: Song, log: PlayLog) {
        stopHearing(write: true)
        if let before = loggedPlay, !before.endedByNext, before.seconds >= Double(Taste.countsFrom),
           queue.contains(where: { $0.id == before.entry }) {
            // Heard to the end, or most of it: autoplay may ask for its radio (0.50.0).
            finishedSongs = [before.song] + finishedSongs.filter { $0.videoID != before.song.videoID }.prefix(9)
            artistSkips.heard(SameSong.artistKey(before.song.artist))
        }
        let isTapped = currentEntry.map { $0.id == userStartedEntry && $0.id != buttonStartedEntry } ?? false
        let byAutoplay = currentEntry?.source == .autoplay && !isTapped
        loggedPlay = LoggedPlay(id: log.start(song, byAutoplay: byAutoplay), song: song, entry: currentEntry?.id, byAutoplay: byAutoplay)
    }

    /// Next was pressed: noted with the current play, for an autoplay that learns (0.47.0). Not for a song
    /// that hasn't made a sound yet: the play logged last is another one then.
    private func logEndedByNext() {
        guard var play = loggedPlay, play.entry == currentEntry?.id, let log = history?.log else { return }
        let seconds = play.seconds + (heardSince.map { Self.seconds(ContinuousClock.now - $0) } ?? 0)
        log.heard(play.id, seconds: seconds, endedByNext: true)
        play.written = seconds
        play.endedByNext = true
        loggedPlay = play
        if play.byAutoplay, seconds < Double(Taste.countsFrom) { noteEarlySkip(of: play.song) }
    }

    /// Adds the time since `heardSince` to the current play; `write` also logs the total.
    private func stopHearing(write: Bool) {
        if let since = heardSince, var play = loggedPlay {
            play.seconds += Self.seconds(ContinuousClock.now - since)
            loggedPlay = play
        }
        heardSince = nil
        if write { writeHeard() }
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    /// Logs the current play's seconds so far (still playing: counted up to now), unless that
    /// total is already logged (pause events repeat).
    func writeHeard() {
        guard var play = loggedPlay, let log = history?.log else { return }
        var seconds = play.seconds
        if let since = heardSince { seconds += Self.seconds(ContinuousClock.now - since) }
        guard seconds.rounded() != play.written.rounded() else { return }
        log.heard(play.id, seconds: seconds)
        play.written = seconds
        loggedPlay = play
    }

    func appBecameActive() {
        isInBackground = false
        let song = lastVideoID
        Task {
            await directLinks.warmUp(song: song)
            await self.logDirectNotes()
        }
        Task { await self.tidySavedSongs() }
        aheadFailed = []
        LinksAhead.shared.check()
        updateBackgroundMarker()
        if let end = sleepEndsAt, end <= Date() {
            // The timer's task didn't run (app suspended while paused): nothing to pause.
            clearSleepTimer(reason: "ran out while the app was suspended")
        }
    }

    /// Kept only while playing in the background, so it survives only if the
    /// app is stopped while playing (killed by iOS, or force-quit).
    private func updateBackgroundMarker() {
        let playing = state == .playing || state == .buffering || state == .resolving
        if isInBackground && playing {
            if UserDefaults.standard.object(forKey: Self.backgroundMarkerKey) == nil {
                UserDefaults.standard.set(Date(), forKey: Self.backgroundMarkerKey)
            }
            UserDefaults.standard.set(Date(), forKey: Self.lastSeenKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.backgroundMarkerKey)
            UserDefaults.standard.removeObject(forKey: Self.lastSeenKey)
        }
    }

    // MARK: Starting songs

    /// Replaces the queue. `entries` are in the original order; with shuffle on the start song comes
    /// first and the rest are shuffled.
    private func replaceQueue(with entries: [QueueEntry], startAt start: Int, context: QueueContext) {
        recordCurrentLink(outcome: "stopped (new queue)")
        linksRecorded = []
        stopRadio()
        playedHistory = []
        lastCurrentID = nil
        restoredPosition = nil
        unloadedReason = nil
        prefetchFailed = []
        self.context = context
        originalOrder = entries.map(\.id)
        var order = entries
        var startIndex = start
        if shuffle && entries.count > 1 {
            var rest = entries
            let first = rest.remove(at: start)
            rest.shuffle()
            order = [first] + rest
            startIndex = 0
        }
        queue = order
        skipsInARow = 0
        stopAfterCurrent = nil
        prepareAttempts = [:]
        networkAttempts = [:]
        playbackRetries = [:]
        silentLinks = [:]
        resumeAt = [:]
        staleLinks = [:]
        entryStream = [:]
        entryDuration = [:]
        metrics.recordQueueEvent("New queue: \(entries.count) songs, \(context.kind.rawValue) \"\(context.name)\", shuffle \(shuffle ? "on" : "off"), repeat \(repeatMode.rawValue)")
        startEntry(startIndex, userInitiated: true)
        queueChanged()
    }

    /// Starts `queue[index]` from scratch. With `keepNext`, a prepared next song stays queued.
    /// `retry`: this restarts the same song after a failure, so tap-to-sound keeps counting from the first tap.
    private func startEntry(_ index: Int, userInitiated: Bool, fresh: Bool = false, keepNext: Bool = false, retry: Bool = false) {
        guard queue.indices.contains(index) else { return }
        let keptNext: (item: AVPlayerItem, entryID: UUID)? = keepNext
            ? player.items().first { $0 !== player.currentItem }.flatMap { item in
                itemEntry[ObjectIdentifier(item)].map { (item, $0) }
            }
            : nil
        clearPlayer()

        for i in queue.indices where i != index {
            switch queue[i].status {
            case .playing: queue[i].status = .played
            case .ready where queue[i].id == keptNext?.entryID: break
            case .ready, .preparing, .retrying: queue[i].status = .waiting
            default: break
            }
        }
        currentIndex = index
        queue[index].status = .preparing
        if userInitiated {
            userStartedEntry = queue[index].id
            stopAfterCurrent = nil
        } else if !keepNext {
            userStartedEntry = nil
        }
        if fresh { streamCache[queue[index].videoID] = nil }
        shortError = nil
        canRetry = true
        retryAvailableAt = nil
        waitsForNetwork = false
        stream = nil
        currentDuration = nil
        unloadedReason = nil
        cancelSleepFade()
        state = .resolving

        let entry = queue[index]
        var tap = ContinuousClock.now
        if retry, let first = tapStart, first.entryID == entry.id {
            tap = first.at
            tapStart = (entry.id, first.at, first.attempts + 1)
        } else if userInitiated {
            tapStart = (entry.id, tap, 1)
        }
        loadTask = Task {
            async let network = NetworkProbe.describe()
            do {
                let resolved = try await self.resolve(entry, urgent: true)
                try Task.checkCancellation()
                let item = self.makeItem(resolved, for: entry)
                self.begin(item, entry: entry, tap: userInitiated ? tap : nil, network: await network, keptNext: keptNext)
            } catch is CancellationError {
                // Replaced by a newer action.
            } catch {
                guard !Task.isCancelled else { return }
                if let keptNext, let i = self.index(of: keptNext.entryID), self.queue[i].status == .ready {
                    self.queue[i].status = .waiting
                }
                self.startFailed(entry, error: error)
            }
        }
    }

    /// Puts `item` in the empty player and plays it.
    private func begin(_ item: AVPlayerItem, entry: QueueEntry, tap: ContinuousClock.Instant?, network: String?,
                       keptNext: (item: AVPlayerItem, entryID: UUID)? = nil) {
        guard let index = index(of: entry.id) else { return }
        let ready = ContinuousClock.now
        if let tap {
            let attempts = tapStart?.entryID == entry.id ? tapStart?.attempts ?? 1 : 1
            pendingTiming = (tap, ready, attempts)
            if let resolved = entryStream[entry.id] {
                trace = BufferTrace(start: ready, item: item, player: player, network: network ?? "unknown",
                                    stream: StreamURLInfo.describe(resolved.url))
            }
        }
        currentIndex = index
        queue[index].status = .ready
        waitsForNetwork = false
        register(item, for: entry.id)
        setEvenLevel(for: entry, atOnce: true)
        player.insert(item, after: nil)
        if let keptNext, let nextIndex = self.index(of: keptNext.entryID) {
            if player.canInsert(keptNext.item, after: item) {
                register(keptNext.item, for: keptNext.entryID)
                player.insert(keptNext.item, after: item)
            } else {
                queue[nextIndex].status = .waiting
            }
        }
        updateActionAtEnd()
        activateSession()
        player.play()
        state = .buffering
        startWatchdog()
    }

    /// The current song couldn't be resolved (nothing is playing).
    private func startFailed(_ entry: QueueEntry, error: any Error) {
        guard let index = index(of: entry.id) else { return }
        let userStarted = entry.id == userStartedEntry
        switch Self.kind(of: error) {
        case .botCheck:
            botCheckHit(error)
        case .backingOff:
            queue[index].status = .waiting
            failForBackoff()
        case .network:
            queue[index].status = .retrying(Self.shortReason(error))
            let scheduled = scheduleNetworkRetry(for: entry, slot: \.loadTask) { [weak self] in
                self?.startEntry(index, userInitiated: userStarted, retry: true)
            }
            if !scheduled { fail("Network keeps failing", error) }
        case .permanent, .other:
            if userStarted && nextPlayableIndex(after: index).map({ $0 == index }) ?? true {
                queue[index].status = .skipped(Self.shortReason(error))
                fail("Extraction failed", error)
            } else if !registerSkip(index, error: error) {
                moveOn(after: index)
            }
        }
    }

    /// Starts the next playable song after `index`, or ends the queue.
    private func moveOn(after index: Int) {
        if let next = nextPlayableIndex(after: index) {
            startEntry(next, userInitiated: false)
        } else {
            clearPlayer()
            state = .idle
        }
    }

    // MARK: Preparing the next song

    /// Loads the next song into the player (not with repeat one), then resolves links further ahead.
    private func prepareNext() {
        defer { prefetchAhead() }
        guard stopAfterCurrent == nil, repeatMode != .one,
              let current = currentIndex, let next = nextPlayableIndex(after: current), next != current else { return }
        switch queue[next].status {
        case .waiting, .played:
            queue[next].status = .preparing
            runPrepare(queue[next])
        default:
            break
        }
    }

    private func runPrepare(_ entry: QueueEntry) {
        prepareTask?.cancel()
        prepareTask = Task {
            do {
                let resolved = try await self.resolve(entry)
                try Task.checkCancellation()
                self.prepared(entry, stream: resolved)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self.prepareFailed(entry, error: error)
            }
        }
    }

    private func prepared(_ entry: QueueEntry, stream: ResolvedStream) {
        guard let index = index(of: entry.id) else { return }
        let item = makeItem(stream, for: entry)
        if startNextWhenReady {
            // The current song already ended; nothing is playing. Its ended item may still be in the
            // player (it pauses at the end when nothing is queued), so empty the player first.
            startNextWhenReady = false
            for old in player.items() { unregister(old) }
            player.removeAllItems()
            begin(item, entry: entry, tap: nil, network: nil)
            return
        }
        guard let current = currentIndex, nextPlayableIndex(after: current) == index, index != current,
              repeatMode != .one, stopAfterCurrent == nil else {
            // The order changed meanwhile: the link stays cached for later.
            queue[index].status = .waiting
            return
        }
        queue[index].status = .ready
        register(item, for: entry.id)
        player.insert(item, after: player.items().last)
        updateActionAtEnd()
        refreshDebugLines()
    }

    private func prepareFailed(_ entry: QueueEntry, error: any Error) {
        guard let index = index(of: entry.id) else { return }
        if startNextWhenReady {
            // The current song has ended: this is now the song to start.
            startNextWhenReady = false
            startFailed(entry, error: error)
            return
        }
        switch Self.kind(of: error) {
        case .botCheck:
            botCheckHit(error)
        case .backingOff:
            queue[index].status = .waiting
            stopAfterCurrent = .botCheck
        case .network:
            queue[index].status = .retrying(Self.shortReason(error))
            _ = scheduleNetworkRetry(for: entry, slot: \.prepareTask) { [weak self] in
                guard let self, let i = self.index(of: entry.id), case .retrying = self.queue[i].status else { return }
                self.queue[i].status = .preparing
                self.runPrepare(entry)
            }
            // If the retries run out, the song is tried once more when the current one ends.
        case .permanent:
            if !registerSkip(index, error: error) { prepareNext() }
        case .other:
            let attempts = (prepareAttempts[entry.id] ?? 0) + 1
            prepareAttempts[entry.id] = attempts
            metrics.recordQueueEvent("Preparing \(entry.videoID) failed (attempt \(attempts)): \(Self.shortReason(error))")
            queue[index].status = .retrying(Self.shortReason(error))
            if attempts == 1 {
                prepareTask = Task {
                    try? await Task.sleep(for: Self.prepareRetryDelay)
                    guard !Task.isCancelled, let i = self.index(of: entry.id), case .retrying = self.queue[i].status else { return }
                    self.queue[i].status = .preparing
                    self.runPrepare(entry)
                }
            }
            // After the second failure: one more try when the current song ends.
        }
    }

    // MARK: Failure policies

    /// Marks `queue[index]` skipped. Returns true if that hit the skip limit (and stopped).
    @discardableResult
    private func registerSkip(_ index: Int, error: any Error) -> Bool {
        let reason = Self.shortReason(error)
        queue[index].status = .skipped(reason)
        skipsInARow += 1
        metrics.recordQueueEvent("Skipped \(queue[index].videoID) (\(skipsInARow) in a row): \(reason)")
        guard skipsInARow >= Self.maxSkipsInARow else { return false }

        let message = "Stopped: \(Self.maxSkipsInARow) songs in a row couldn't play. Last: \(reason)."
        prepareTask?.cancel()
        if player.currentItem != nil {
            stopAfterCurrent = .skipLimit(message)
            metrics.recordQueueEvent("Skip limit reached; stopping after the current song")
        } else {
            fail(message, nil)
        }
        return true
    }

    /// Stops the queue after a bot check and starts (or extends) the back-off.
    private func botCheckHit(_ error: any Error) {
        backoff.trigger()
        backoff.save()
        prepareTask?.cancel()
        startNextWhenReady = false
        for i in queue.indices where i != currentIndex {
            switch queue[i].status {
            case .preparing, .retrying, .ready: queue[i].status = .waiting
            default: break
            }
        }
        let reason: String
        if case let .refused(.botCheck, botReason, _)? = error as? ResolverError {
            reason = botReason
        } else {
            reason = error.localizedDescription
        }
        metrics.recordQueueEvent("Bot check (\"\(reason)\"): no extraction until \(Self.clock(backoff.until))")

        if player.currentItem != nil && (state == .playing || state == .buffering || state == .paused) {
            // The current song is already streaming; let it finish, then stop.
            stopAfterCurrent = .botCheck
            for item in player.items() where item !== player.currentItem {
                unregister(item)
                player.remove(item)
            }
            updateActionAtEnd()
        } else {
            failForBackoff(reason: reason)
        }
    }

    /// The Retry button comes back by itself when YouTube's pause is over.
    private func enableRetryAfterBackoff() {
        guard let until = retryAvailableAt else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(until.timeIntervalSinceNow, 0)))
            guard let self, self.state == .failed, self.retryAvailableAt == until else { return }
            self.canRetry = true
        }
    }

    private func failForBackoff(reason: String? = nil) {
        clearPlayer()
        state = .failed
        let until = Self.clock(backoff.until)
        var text = "YouTube asked to confirm that this isn't a bot"
        if let reason { text += " (\"\(reason)\")" }
        text += ". To avoid making it worse, the app won't contact YouTube until \(until)."
        if backoff.manualRetryAvailable {
            text += " You can try once before then with Retry."
        }
        lastErrorText = Self.clock(Date()) + " " + text
        failure = .paused(until: until)
        shortError = "Bot check: paused until \(until)"
        canRetry = backoff.manualRetryAvailable
        retryAvailableAt = backoff.until
        enableRetryAfterBackoff()
        waitsForNetwork = false
        updateNowPlaying()
    }

    /// Waits for the network (or a delay, if online) and runs `action`. Offline waits
    /// don't count as attempts. Returns false if the attempts are used up.
    private func scheduleNetworkRetry(for entry: QueueEntry,
                                      slot: ReferenceWritableKeyPath<Player, Task<Void, Never>?>,
                                      action: @escaping @MainActor () -> Void) -> Bool {
        let used = networkAttempts[entry.id] ?? 0
        guard used < Self.maxNetworkAttempts else { return false }
        self[keyPath: slot] = Task {
            if await Connectivity.isOnline() {
                let attempt = (self.networkAttempts[entry.id] ?? 0) + 1
                self.networkAttempts[entry.id] = attempt
                let delay = Self.networkRetryDelays[min(attempt - 1, Self.networkRetryDelays.count - 1)]
                self.metrics.recordQueueEvent("Network error on \(entry.videoID); retry \(attempt) in \(delay)")
                try? await Task.sleep(for: delay)
            } else {
                self.metrics.recordQueueEvent("Offline; \(entry.videoID) waits for the network")
                if entry.id == self.currentEntry?.id { self.waitsForNetwork = true }
                await Connectivity.waitUntilOnline()
            }
            guard !Task.isCancelled else { return }
            self.waitsForNetwork = false
            action()
        }
        return true
    }

    private static let refusedCode = -12660

    /// YouTube refused the link (HTTP 403, CoreMedia -12660), wherever it sits in the error chain.
    static func isRefusedLink(_ error: any Error) -> Bool {
        var current: NSError? = error as NSError
        while let e = current {
            if e.domain == "CoreMediaErrorDomain" && e.code == refusedCode { return true }
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    private static func kind(of error: any Error) -> FailureKind {
        if error is TimeoutError { return .network }
        if let resolverError = error as? ResolverError {
            switch resolverError {
            case .refused(.botCheck, _, _): return .botCheck
            case .refused: return .permanent
            case .backingOff: return .backingOff
            case .failed, .noPlayableAudio: return .other
            }
        }
        var nsError: NSError? = error as NSError
        while let current = nsError {
            if current.domain == NSURLErrorDomain { return .network }
            nsError = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .other
    }

    private static func problem(of error: (any Error)?) -> PlaybackProblem {
        guard let error else { return .other }
        let refusal = (error as? ResolverError)?.refusal
        return .from(ageRestricted: refusal == .ageRestricted, unavailable: refusal == .unavailable,
                     isNetwork: !(error is TimeoutError) && !isRefusedLink(error) && kind(of: error) == .network)
    }

    // MARK: Player events

    private func currentItemChanged(_ item: AVPlayerItem?) {
        guard let item, let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        if let current = currentIndex, current != index, queue[current].status == .playing {
            queue[current].status = .played
        }
        currentIndex = index
        queue[index].status = .playing
        stream = entryStream[entryID]
        currentDuration = entryDuration[entryID]?.seconds
        soundStartedAt = nil
        restoredPosition = nil
        setEvenLevel(for: queue[index])
        watchEvenEnd(of: item)
        updateActionAtEnd()
        if continueAt?.entryID != entryID { continueAt = nil }
        if let position = resumeAt.removeValue(forKey: entryID) {
            continueAt = (entryID, position)
            player.seek(to: position)
            metrics.recordQueueEvent(String(format: "Resuming %@ at %.0f s", queue[index].videoID, position.seconds))
        }
        if state != .paused { state = .buffering } else { updateNowPlaying() }
        needsPrepareNext = true
        startWatchdog()
    }

    private func itemEnded(_ item: AVPlayerItem) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        recordLink(item, entryID: entryID, outcome: "ended", failed: false)
        let real = entryDuration[entryID]
        metrics.recordEnd(
            videoID: queue[index].videoID,
            itemSeconds: item.currentTime().seconds,
            avDuration: item.duration.seconds,
            realDuration: real?.seconds,
            realSource: real?.source,
            wallSeconds: soundStartedAt.map { (ContinuousClock.now - $0).milliseconds / 1000 }
        )
        queue[index].status = .played
        watchdog?.cancel()

        if let stop = stopAfterCurrent {
            stopAfterCurrent = nil
            previousEnded = nil
            switch stop {
            case .botCheck:
                failForBackoff()
            case let .skipLimit(message):
                clearPlayer()
                fail(message, nil)
            }
            return
        }

        // Sleep timer "End of track": pause instead of moving on (also with repeat one/all).
        if sleepChoice == .endOfTrack {
            sleepEndOfTrack(item, index: index)
            return
        }

        // Repeat one: the same song again (the next song is never loaded into the player then).
        if repeatMode == .one {
            replay(item, index: index, reason: "repeat one")
            return
        }

        guard let next = nextPlayableIndex(after: index) else {
            // End of the queue: pause on the last song at 0, still loaded.
            previousEnded = nil
            if player.currentItem === item {
                queue[index].status = .playing
                watchdog?.cancel()
                player.pause()
                player.seek(to: .zero)
                pausedOnPurpose = true
                state = .paused
                metrics.recordQueueEvent("End of queue: paused on \(queue[index].videoID) at 0 s")
            } else {
                state = .idle
            }
            queueChanged()
            return
        }
        if next == index {
            // Repeat all with one playable song.
            replay(item, index: index, reason: "repeat all, one song")
            return
        }
        let nextIsQueued = player.items().contains { $0 !== item }
        previousEnded = (ContinuousClock.now, queue[index].videoID, nextIsQueued)

        if nextIsQueued {
            // AVQueuePlayer advances by itself; make sure it did.
            Task {
                try? await Task.sleep(for: .seconds(1))
                if self.player.currentItem === item {
                    self.metrics.recordQueueEvent("Queue didn't advance at end time; advancing manually")
                    self.player.advanceToNextItem()
                    if !self.pausedOnPurpose { self.player.play() }
                }
            }
            return
        }

        // The next song isn't ready yet.
        currentIndex = next
        state = .resolving
        if queue[next].status == .preparing {
            startNextWhenReady = true
        } else {
            // Waiting, or retries used up: try now (start rules apply from here).
            prepareTask?.cancel()
            startEntry(next, userInitiated: false)
        }
    }

    private func itemFailed(_ item: AVPlayerItem, title: String, error: (any Error)?) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        let entry = queue[index]
        streamCache[entry.videoID] = nil
        let failure = error ?? ResolverError.failed(title, reports: [])
        let at = item.currentTime().seconds
        metrics.recordQueueEvent(String(format: "%@ link failed at %.0f s (%@, %@): %@",
                                        entry.videoID, at.isFinite ? at : 0,
                                        player.currentItem === item ? "current, \(state)" : "prepared next",
                                        linkSummary(entry, network: nil), Self.errorDetail(failure)))

        // Another client's link from the same extraction, if this one failed to start or download.
        // Each fallback is used at most once per song, before the existing retries.
        let isCurrent = player.currentItem === item
        // AVPlayer wraps a 403 in NSURLErrorDomain -1, which would look like a network error.
        // A saved song never fails because of the network.
        let kind = Self.isRefusedLink(failure) || entryStream[entryID]?.isSaved == true ? FailureKind.other : Self.kind(of: failure)
        let mayFallBack = kind != .network && !(isCurrent && state == .paused)
            && (isCurrent ? playbackRetries[entryID] == nil : prepareAttempts[entryID] == nil)
        let errorText = Self.errorDetail(failure)
        if entryStream[entryID]?.isSaved == true { removeSaved(entry.videoID) }
        let fellBackTo = mayFallBack ? fallBack(from: entry, reason: errorText, refused: Self.isRefusedLink(failure)) : nil
        recordLink(item, entryID: entryID, outcome: isCurrent ? "failed (\(state))" : "failed while prepared",
                   failed: true, fellBackTo: fellBackTo, error: errorText)

        guard isCurrent else {
            // The prepared next song failed while loading: drop it and treat it as a failed prepare.
            unregister(item)
            player.remove(item)
            updateActionAtEnd()
            queue[index].status = .preparing
            if fellBackTo != nil {
                runPrepare(entry)
            } else {
                prepareFailed(entry, error: failure)
            }
            return
        }

        keepPosition(of: item, entryID: entryID)

        if fellBackTo != nil {
            startEntry(index, userInitiated: entryID == userStartedEntry, keepNext: true, retry: true)
            return
        }

        if state == .paused {
            // Don't contact YouTube while paused: get a new link when the user resumes.
            staleLinks[entryID] = "link failed while paused"
            metrics.recordQueueEvent("\(entry.videoID): a new link will be fetched on resume")
            return
        }

        switch kind {
        case .network:
            queue[index].status = .retrying(Self.shortReason(failure))
            state = .resolving
            let scheduled = scheduleNetworkRetry(for: entry, slot: \.loadTask) { [weak self] in
                self?.startEntry(index, userInitiated: entryID == self?.userStartedEntry, fresh: true, keepNext: true, retry: true)
            }
            if !scheduled { fail(title, failure) }
        default:
            let retries = playbackRetries[entryID] ?? 0
            if retries == 0 {
                playbackRetries[entryID] = 1
                metrics.recordQueueEvent("\(entry.videoID) failed while playing; resolving again (once) and continuing at the same position")
                startEntry(index, userInitiated: entryID == userStartedEntry, fresh: true, keepNext: true, retry: true)
            } else if entryID == userStartedEntry && nextPlayableIndex(after: index).map({ $0 == index }) ?? true {
                fail(title, failure)
            } else if !registerSkip(index, error: failure) {
                moveOn(after: index)
            }
        }
    }

    private func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .playing:
            watchdog?.cancel()
            let sound = ContinuousClock.now
            if soundStartedAt == nil {
                // A new song makes its first sound.
                soundStartedAt = sound
                continueAt = nil
                skipsInARow = 0
                loadRestLater()
                saveLater()
                if stream?.isDirect == true {
                    if let id = lastVideoID { directRetried.remove(id) }
                    Task { await directLinks.linkPlayed() }
                }
                if let entry = currentEntry {
                    if entry.id == historyRecordedEntry {
                        metrics.recordQueueEvent("History: not recorded \(entry.videoID) at first sound: already recorded")
                    } else if let song = entry.song {
                        historyRecordedEntry = entry.id
                        if let history {
                            history.record(song)
                            startLoggedPlay(song, log: history.log)
                            metrics.recordQueueEvent("History: recorded \(entry.videoID) at first sound")
                        } else {
                            metrics.recordQueueEvent("History: not recorded \(entry.videoID): no history store")
                        }
                    } else {
                        metrics.recordQueueEvent("History: not recorded \(entry.videoID): no song details (bare video ID)")
                    }
                }
            }
            if let timing = pendingTiming {
                let buffer = trace?.finish(item: player.currentItem)
                trace = nil
                metrics.recordTapToSound(videoID: lastVideoID ?? "?", tap: timing.tap, resolved: timing.resolved,
                                         sound: sound, extract: stream?.timing, buffer: buffer, attempts: timing.attempts,
                                         isSaved: stream?.isSaved == true)
                tapStart = nil
                pendingTiming = nil
            }
            if let ended = previousEnded {
                metrics.recordQueueEvent(String(
                    format: "Gap %@ -> %@: %.0f ms (next was %@)",
                    ended.videoID, lastVideoID ?? "?", (sound - ended.at).milliseconds,
                    ended.nextWasReady ? "ready" : "not ready"
                ))
                previousEnded = nil
            }
            if loggedPlay != nil, heardSince == nil { heardSince = sound }
            if state != .failed { state = .playing }
            if needsPrepareNext {
                needsPrepareNext = false
                prepareNext()
            }
        case .waitingToPlayAtSpecifiedRate:
            stopHearing(write: false)
            if state == .playing {
                state = .buffering
                startWatchdog()
            }
            if let item = player.currentItem { replaceIfRefused(item) }
        case .paused:
            stopHearing(write: true)
            // iOS paused us (call, Siri, headphones unplugged): show it.
            // Events arrive late; the rate is the current truth (0 = really paused).
            if (state == .playing || state == .buffering) && player.rate == 0 && player.currentItem != nil {
                watchdog?.cancel()
                pendingTiming = nil
                state = .paused
            }
        @unknown default:
            break
        }
    }

    // MARK: Resolving

    /// A cached link for `videoID` that is far from expiring, younger than 30 minutes and from this
    /// network, or nil (a stale one is dropped).
    private func cachedLink(_ videoID: String, network: String?) -> ResolvedStream? {
        guard let cached = streamCache[videoID] else { return nil }
        if let network, let origin = linkOrigin[videoID], origin.network != network {
            streamCache[videoID] = nil
            metrics.recordQueueEvent("Cached link for \(videoID) not used: network changed (\(origin.network) -> \(network))")
            return nil
        }
        if let origin = linkOrigin[videoID], Date().timeIntervalSince(origin.at) > QueueValues.Engine.maxLinkAge {
            streamCache[videoID] = nil
            metrics.recordQueueEvent("Cached link for \(videoID) not used: older than \(Int(QueueValues.Engine.maxLinkAge / 60)) min")
            return nil
        }
        guard let expires = cached.expiresAt, expires.timeIntervalSinceNow > Self.cacheMargin else { return nil }
        return cached
    }

    /// Whether `videoID` has a usable link ready (debug count and links ahead). Doesn't drop anything.
    private func hasFreshLink(_ videoID: String) -> Bool {
        if SavedSongs.shared.has(videoID) { return true }
        guard let cached = streamCache[videoID], let expires = cached.expiresAt,
              expires.timeIntervalSinceNow > Self.cacheMargin else { return false }
        guard let origin = linkOrigin[videoID] else { return true }
        return Date().timeIntervalSince(origin.at) <= QueueValues.Engine.maxLinkAge
    }

    private func useCached(_ cached: ResolvedStream, for entry: QueueEntry) async throws -> ResolvedStream {
        // A fallback link may still be in its preroll ad period; never request it early.
        let wait = cached.availableAt.timeIntervalSinceNow
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        entryStream[entry.id] = cached
        var note = "cached URL (\(cached.source ?? "?"))"
        if wait > 0 { note += String(format: ", waited %.1f s for its ad period", wait) }
        metrics.recordSolve(videoID: entry.videoID, ms: 0, background: isInBackground, timing: nil, note: note)
        return cached
    }

    /// One extraction at a time (memory). `urgent` (the song to play now) goes before waiting prepares.
    private func acquireExtraction(urgent: Bool) async {
        guard extractionBusy else {
            extractionBusy = true
            return
        }
        await withCheckedContinuation { continuation in
            if urgent {
                extractionWaiters.insert(continuation, at: 0)
            } else {
                extractionWaiters.append(continuation)
            }
        }
    }

    private func releaseExtraction() {
        if extractionWaiters.isEmpty {
            extractionBusy = false
        } else {
            extractionWaiters.removeFirst().resume()
        }
    }

    /// Returns a cached stream if it is fresh, otherwise resolves one (one extraction at a time).
    private func resolve(_ entry: QueueEntry, urgent: Bool = false) async throws -> ResolvedStream {
        if let stream = await savedStream(entry.videoID) {
            try Task.checkCancellation()
            entryStream[entry.id] = stream
            metrics.recordSolve(videoID: entry.videoID, ms: 0, background: isInBackground, timing: nil, note: "saved on the phone")
            return stream
        }
        // Its link is already on the way: asking again wouldn't be faster.
        await aheadRunning[entry.videoID]?.value
        try Task.checkCancellation()
        let network = await Connectivity.signature()
        if let cached = cachedLink(entry.videoID, network: network) {
            return try await useCached(cached, for: entry)
        }
        if backoff.isActive() && !bypassBackoffOnce {
            throw ResolverError.backingOff(until: backoff.until ?? Date())
        }
        // Light enough to run beside an extraction, so a tapped song never waits in that line.
        if let direct = try await directStream(for: entry, network: network) { return direct }
        await acquireExtraction(urgent: urgent)
        defer { releaseExtraction() }
        try Task.checkCancellation()
        // Another task may have resolved the same song while this one waited.
        if let cached = cachedLink(entry.videoID, network: network) {
            return try await useCached(cached, for: entry)
        }
        if backoff.isActive() && !bypassBackoffOnce {
            throw ResolverError.backingOff(until: backoff.until ?? Date())
        }
        bypassBackoffOnce = false
        if let last = lastExtractionFailure {
            let remaining = Self.failureSpacing - (ContinuousClock.now - last)
            if remaining > .zero { try await Task.sleep(for: remaining) }
        }

        let background = isInBackground
        let resolver = self.resolver
        let id = entry.videoID
        let start = ContinuousClock.now
        do {
            let resolved = try await withTimeout(Self.resolveTimeout, what: "Extraction") {
                try await resolver.audioStream(for: id)
            }
            keep(resolved, for: entry, network: network, since: start, background: background)
            return resolved
        } catch {
            if error is CancellationError { throw error }
            lastExtractionFailure = ContinuousClock.now
            let resolverError = error as? ResolverError
            var note = "failed: \(Self.shortReason(error))"
            if let reports = resolverError?.reports, !reports.isEmpty {
                note += " [" + reports.joined(separator: "; ") + "]"
            }
            metrics.recordSolve(videoID: id, ms: (ContinuousClock.now - start).milliseconds,
                                background: background || isInBackground, timing: nil, note: note)
            if resolverError?.refusal == .unavailable, case let .refused(_, reason, reports)? = resolverError {
                metrics.recordUnavailable(Self.describeForLog(entry), reason: reason, reports: reports)
            } else {
                metrics.recordResolveOutcome(unavailable: false)
            }
            throw error
        }
    }

    /// The song's file on the phone, if it is there.
    private func savedStream(_ videoID: String) async -> ResolvedStream? {
        guard let saved = await SavedSongs.shared.song(videoID) else { return nil }
        return ResolvedStream(url: saved.url, codec: "mp4a", bitrate: nil, expiresAt: nil, duration: saved.seconds,
                              timing: nil, source: "phone", availableAt: .distantPast, fallbacks: [])
    }

    /// A link from the direct way, or nil if this song needs `resolver`.
    private func directStream(for entry: QueueEntry, network: String) async throws -> ResolvedStream? {
        let id = entry.videoID
        guard !needsFullExtraction.contains(id) else { return nil }
        let background = isInBackground
        let start = ContinuousClock.now
        let directLinks = self.directLinks
        await directFailure?.value
        let outcome: DirectLinkSource.Outcome
        do {
            outcome = try await withTimeout(Self.directTimeout, what: "Direct link") {
                try await directLinks.stream(for: id)
            }
        } catch let error as TimeoutError {
            await directLinks.linkFailed()
            outcome = .unavailable(error.localizedDescription)
        }
        await logDirectNotes()
        switch outcome {
        case let .stream(resolved):
            try Task.checkCancellation()
            bypassBackoffOnce = false
            keep(resolved, for: entry, network: network, since: start, background: background)
            return resolved
        case let .unavailable(reason):
            if let reason {
                metrics.recordQueueEvent(String(format: "No direct link for %@ after %.0f ms (%@): using YouTubeKit",
                                                id, (ContinuousClock.now - start).milliseconds, reason))
            }
            return nil
        }
    }

    // MARK: Links for songs on screen (0.33.0)

    /// The list is still: fetch links for the first songs on screen, one at a time.
    func prepareLinks(_ rows: [LinksAheadRules.Row]) {
        aheadWanted = rows
        aheadAsked = 0
        guard aheadTask == nil else { return }
        aheadTask = Task {
            let network = await Connectivity.signature()
            // Picked anew each time: the list may have moved on.
            while !self.isInBackground, self.aheadAsked < LinksAheadRules.songs, let id = self.nextAhead(network: network) {
                // The song being played goes first.
                await self.loadTask?.value
                guard self.nextAhead(network: network) == id else { continue }
                self.aheadAsked += 1
                guard await self.fetchAhead(id, touched: false) else { break }
            }
            self.aheadTask = nil
        }
    }

    /// A finger rests on a song: fetch its link now.
    func prepareTouched(_ videoID: String) {
        guard needsLinkAhead(videoID, network: nil) else { return }
        Task { _ = await self.fetchAhead(videoID, touched: true) }
    }

    private func nextAhead(network: String) -> String? {
        LinksAheadRules.pick(aheadWanted) { needsLinkAhead($0, network: network) }.first
    }

    private func needsLinkAhead(_ videoID: String, network: String?) -> Bool {
        guard !backoff.isActive(), aheadRunning[videoID] == nil, !aheadFailed.contains(videoID),
              !needsFullExtraction.contains(videoID), currentEntry?.videoID != videoID else { return false }
        guard hasFreshLink(videoID) else { return true }
        guard let network, !SavedSongs.shared.has(videoID), let origin = linkOrigin[videoID] else { return false }
        return origin.network != network
    }

    /// False when no more requests may go out for now.
    private func fetchAhead(_ videoID: String, touched: Bool) async -> Bool {
        guard aheadAllowance.take(at: Date(), touched: touched) else {
            updateAheadLine()
            return false
        }
        let directLinks = self.directLinks
        let task = Task {
            let network = await Connectivity.signature()
            let start = ContinuousClock.now
            let result = try? await withTimeout(Self.directTimeout, what: "Link ahead") { await directLinks.streamAhead(for: videoID) }
            switch result {
            case let .stream(stream):
                self.streamCache[videoID] = stream
                self.linkOrigin[videoID] = (Date(), network)
                self.aheadFetched += 1
                self.metrics.recordSolve(videoID: videoID, ms: (ContinuousClock.now - start).milliseconds,
                                         background: self.isInBackground, timing: stream.timing,
                                         note: touched ? "ahead, touched" : "ahead, on screen")
            case .botCheck:
                self.aheadAllowance.botCheck(at: Date())
                self.metrics.recordQueueEvent("Links on screen: bot check for \(videoID), stopped for an hour")
            case let .nothing(reason):
                self.aheadFailed.insert(videoID)
                self.metrics.recordQueueEvent("Links on screen: none for \(videoID) (\(reason))")
            case nil:
                self.aheadFailed.insert(videoID)
                self.metrics.recordQueueEvent("Links on screen: none for \(videoID) (took too long)")
            }
        }
        aheadRunning[videoID] = task
        await task.value
        aheadRunning[videoID] = nil
        updateAheadLine()
        return !aheadAllowance.isStopped(at: Date())
    }

    private func updateAheadLine() {
        let now = Date()
        aheadDebugLine = "Links on screen: \(aheadFetched) fetched, \(aheadAllowance.used.count) requests lately, \(aheadFailed.count) failed"
            + (aheadAllowance.isStopped(at: now) ? ", stopped after a bot check" : "")
    }

    private func logDirectNotes() async {
        for note in await directLinks.takeNotes() { metrics.recordQueueEvent(note) }
    }

    /// Caches and logs a new link.
    private func keep(_ resolved: ResolvedStream, for entry: QueueEntry, network: String,
                      since start: ContinuousClock.Instant, background: Bool) {
        let id = entry.videoID
        streamCache[id] = resolved
        entryStream[entry.id] = resolved
        linkOrigin[id] = (Date(), network)
        networkAttempts[entry.id] = nil
        lastExtractionFailure = nil
        if backoff.level > 0 {
            backoff.succeeded()
            backoff.save()
        }
        metrics.recordResolveOutcome(unavailable: false)
        let expiry = resolved.expiresAt.map { "link expires in \(Int($0.timeIntervalSinceNow / 60)) min" } ?? "no expiry in link"
        metrics.recordSolve(videoID: id, ms: (ContinuousClock.now - start).milliseconds,
                            background: background || isInBackground, timing: resolved.timing,
                            note: "\(expiry), network [\(network)]")
        refreshDebugLines()
    }

    private static func describeForLog(_ entry: QueueEntry) -> String {
        var parts = [entry.videoID]
        if let song = entry.song {
            parts.append("\"\(song.title)\" by \(song.artist)")
            if let album = song.album { parts.append("album \"\(album)\"") }
            if let duration = song.duration { parts.append(duration) }
        }
        if let query = entry.query {
            parts.append("search \"\(query)\"" + (entry.position.map { " #\($0)" } ?? ""))
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Items

    /// The song's real length. AVPlayer reports about twice the real length
    /// for YouTube's m4a audio, so playback is stopped at this time instead.
    private static func realDuration(_ stream: ResolvedStream, song: Song?) -> (seconds: Double, source: String)? {
        if let seconds = stream.duration, seconds > 0 {
            return (seconds, "URL dur")
        }
        if let seconds = song?.durationSeconds, seconds > 0 {
            // Whole seconds, rounded down by the service: allow 1 s so the end isn't cut.
            return (seconds + 1, "search length +1 s")
        }
        return nil
    }

    private static func makePlayer() -> AVQueuePlayer {
        let player = AVQueuePlayer()
        // Another device can't open the made-up address of a song's pieces. Sound over AirPlay isn't affected.
        player.allowsExternalPlayback = false
        return player
    }

    /// In pieces, AVPlayer loads only a little ahead. Once a song is really being listened to, load
    /// the rest, so it survives a tunnel; a song that is only tried out doesn't use the data.
    private func loadRestLater() {
        loadRest?.cancel()
        guard stream?.pieces != nil, let item = player.currentItem, let seconds = currentDuration else { return }
        loadRest = Task {
            try? await Task.sleep(for: Self.loadRestDelay)
            guard !Task.isCancelled, self.player.currentItem === item else { return }
            item.preferredForwardBufferDuration = seconds
        }
    }

    /// Keeps the current song on the phone once it has been listened to for a while. AVPlayer doesn't
    /// give out what it loaded, so this downloads the song again, after AVPlayer has enough.
    private func saveLater() {
        saveWait?.cancel()
        guard let stream, let item = player.currentItem, let entry = currentEntry else { return }
        let songs = SavedSongs.shared
        if stream.isSaved {
            Task { await songs.played(entry.videoID) }
            askLoudness(entry.videoID, while: item)
            return
        }
        saveWait = Task {
            let step = 5.0
            var heard = 0.0
            while true {
                try? await Task.sleep(for: .seconds(step))
                guard !Task.isCancelled, self.player.currentItem === item else { return }
                if self.player.timeControlStatus == .playing { heard += step }
                guard heard >= SavedSongRules.listenedFor, self.isLoadedEnough(item) else { continue }
                break
            }
            // Goes on when the next song starts.
            Task {
                guard let line = await songs.save(entry.videoID, from: stream.url,
                                                  userAgent: stream.isDirect ? DirectLink.userAgent : nil) else { return }
                self.metrics.recordQueueEvent(line)
                await self.tidySavedSongs()
            }
        }
    }

    /// Enough of the current song is loaded for a moving cover's download not to hold it up (0.46.0).
    var isReadyForCoverDownload: Bool {
        player.currentItem.map { isLoadedEnough($0, ahead: SavedSongRules.coverLoadedAhead) } ?? false
    }

    /// Returns once the current song sounds, or doesn't try to: what loads beside it waits that long.
    func songComesFirst() async {
        while !Task.isCancelled, state == .resolving || state == .buffering { try? await Task.sleep(for: .milliseconds(200)) }
    }

    private func isLoadedEnough(_ item: AVPlayerItem, ahead: Double = SavedSongRules.loadedAhead) -> Bool {
        let now = item.currentTime()
        guard let length = currentDuration,
              let range = item.loadedTimeRanges.map(\.timeRangeValue).first(where: { $0.containsTime(now) }) else { return false }
        return SavedSongRules.isLoadedEnough(position: now.seconds, loadedUntil: range.end.seconds, length: length, ahead: ahead)
    }

    private func tidySavedSongs() async {
        let loaded = player.items().compactMap { itemEntry[ObjectIdentifier($0)] }.compactMap { index(of: $0) }
        var inUse = Set(loaded.map { queue[$0].videoID })
        if let tail { inUse.insert(tail.videoID) }
        let result = await SavedSongs.shared.tidy(inUse: inUse)
        if !result.removed.isEmpty {
            metrics.recordQueueEvent("Saved songs removed (not played for 60 days, or over the limit): \(result.removed.joined(separator: ", "))")
        }
        savedDebugLine = "Saved songs: \(result.summary)"
        let saved = await SavedSongs.shared.all()
        loudness.keep(only: saved.union(inUse))
    }

    /// A song to listen to outside the queue (Import, 0.49.0), found the same way as the queue's.
    func previewItem(for song: Song) async throws -> AVPlayerItem {
        let entry = QueueEntry(videoID: song.videoID, song: song, query: nil, position: nil)
        defer {
            entryStream[entry.id] = nil
            entryDuration[entry.id] = nil
        }
        do {
            let stream = try await resolve(entry, urgent: true)
            let wait = stream.availableAt.timeIntervalSinceNow
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
            metrics.recordQueueEvent("Import: listening to \(song.videoID), \(stream.source ?? "?")")
            return makeItem(stream, for: entry)
        } catch {
            metrics.recordQueueEvent("Import: \(song.videoID) can't be played: \(Self.shortReason(error))")
            throw error
        }
    }

    private func makeItem(_ stream: ResolvedStream, for entry: QueueEntry) -> AVPlayerItem {
        let asset = stream.pieces.flatMap { PieceAssets.shared.asset(for: stream.url, pieces: $0) }
        let item = asset.map { AVPlayerItem(asset: $0) } ?? AVPlayerItem(url: stream.url)
        entryStream[entry.id] = stream
        staleLinks[entry.id] = nil
        if let real = Self.realDuration(stream, song: entry.song) {
            item.forwardPlaybackEndTime = CMTime(seconds: real.seconds, preferredTimescale: 1000)
            entryDuration[entry.id] = real
        } else {
            entryDuration[entry.id] = nil
            metrics.recordQueueEvent("No real duration for \(entry.videoID): using AVPlayer's end")
        }
        // Before it plays: a filter that comes later is heard as a gap.
        if stream.isSaved, isDJOn {
            let filter = BassFilter()
            if let mix = filter.mix() {
                item.audioMix = mix
                bassFilters.setObject(filter, forKey: item)
            }
        }
        return item
    }

    private func register(_ item: AVPlayerItem, for entryID: UUID) {
        let key = ObjectIdentifier(item)
        itemEntry[key] = entryID
        var observers = Set<AnyCancellable>()

        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                MainActor.assumeIsolated {
                    guard status == .failed, let item else { return }
                    self?.itemFailed(item, title: "Playback failed", error: item.error)
                }
            }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] note in
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                MainActor.assumeIsolated {
                    guard let item else { return }
                    self?.itemFailed(item, title: "Playback stopped", error: error)
                }
            }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    guard let item else { return }
                    self?.itemEnded(item)
                }
            }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: AVPlayerItem.newErrorLogEntryNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    guard let item else { return }
                    self?.replaceIfRefused(item)
                }
            }
            .store(in: &observers)

        itemObservers[key] = observers
    }

    /// When YouTube refuses a song's pieces, AVPlayer only logs it and keeps waiting (seen on a Mac,
    /// 22 Dec 2026), so this makes it a failure. Music that is still loaded plays on until it runs out.
    private func replaceIfRefused(_ item: AVPlayerItem) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], entryStream[entryID]?.pieces != nil,
              player.currentItem !== item || state == .buffering,
              let last = item.errorLog()?.events.last,
              last.errorStatusCode == Self.refusedCode || last.errorComment?.contains("HTTP 403") == true else { return }
        let error = NSError(domain: "CoreMediaErrorDomain", code: Self.refusedCode,
                            userInfo: [NSLocalizedDescriptionKey: "HTTP 403 for a piece of the song"])
        itemFailed(item, title: "Playback failed", error: error)
    }

    private func unregister(_ item: AVPlayerItem) {
        let key = ObjectIdentifier(item)
        itemObservers[key] = nil
        itemEntry[key] = nil
    }

    private func clearPlayer() {
        stopCrossfade()
        recordCurrentLink(outcome: "stopped")
        loadTask?.cancel()
        prepareTask?.cancel()
        watchdog?.cancel()
        startNextWhenReady = false
        needsPrepareNext = false
        pendingTiming = nil
        trace = nil
        soundStartedAt = nil
        previousEnded = nil
        player.pause()
        player.removeAllItems()
        itemObservers = [:]
        itemEntry = [:]
        updateActionAtEnd()
    }

    private func index(of entryID: UUID) -> Int? {
        queue.firstIndex { $0.id == entryID }
    }

    /// The next playable song in play order; with repeat all it wraps to the start (possibly to
    /// `index` itself, when it is the only playable song). Without internet the next one that is on
    /// the phone, if there is one (`QueueOrdering.nextOffline`).
    private func nextPlayableIndex(after index: Int) -> Int? {
        // With internet, every time: no list to build.
        guard OfflineMode.shared.isOn else {
            if let next = queue.indices.first(where: { $0 > index && !queue[$0].isSkipped }) { return next }
            return repeatMode == .all ? queue.indices.first { !queue[$0].isSkipped } : nil
        }
        return QueueOrdering.nextOffline(after: index, count: queue.count, wrap: repeatMode == .all,
                                         isSkipped: { queue[$0].isSkipped }, canPlay: { canPlayNow(queue[$0]) })
    }

    // MARK: Without internet (0.43.0)

    /// With internet always; without: on the phone, or already loaded to its end.
    private func canPlayNow(_ entry: QueueEntry) -> Bool {
        OfflineMode.shared.canPlay(entry.videoID) || isLoadedWhole(entry)
    }

    private func isLoadedWhole(_ entry: QueueEntry) -> Bool {
        guard let item = player.items().first(where: { itemEntry[ObjectIdentifier($0)] == entry.id }),
              let length = entryDuration[entry.id]?.seconds else { return false }
        let start = item === player.currentItem ? item.currentTime() : .zero
        let loaded = item.loadedTimeRanges.map(\.timeRangeValue).first { $0.containsTime(start) }
        return loaded.map { $0.end.seconds >= length - 1 } ?? false
    }

    /// 5 s without internet, or it is back: the song after the current one may be another one now.
    private func internetChanged() {
        metrics.recordQueueEvent(OfflineMode.shared.playable.map { "No internet: \($0.count) songs on the phone can play" }
            ?? "Internet is back")
        prefetchFailed = []
        aheadFailed = []
        LinksAhead.shared.check()
        goOnWithoutInternet()
        resyncNext()
        updateNowPlaying()
    }

    /// The song loads or waits while there is no internet: give it a moment, then go on.
    private func checkOfflineLater() {
        offlineCheck?.cancel()
        offlineCheck = nil
        guard OfflineMode.shared.isOn, state == .resolving || state == .buffering else { return }
        offlineCheck = Task { [weak self] in
            try? await Task.sleep(for: Self.offlineCheckDelay)
            guard !Task.isCancelled else { return }
            self?.goOnWithoutInternet()
        }
    }

    /// The current song can't start or go on without internet: the next one on the phone plays. A song
    /// that was tapped waits, and so does everything when no such song is left.
    private func goOnWithoutInternet() {
        guard OfflineMode.shared.isOn, state == .resolving || state == .buffering,
              repeatMode != .one, stopAfterCurrent == nil, sleepChoice != .endOfTrack,
              let current = currentIndex else { return }
        let entry = queue[current]
        let wasTapped = entry.id == userStartedEntry && entry.id != buttonStartedEntry
        let hasStarted = soundStartedAt != nil || resumeAt[entry.id] != nil
        guard !SavedSongs.shared.has(entry.videoID), !isLoadedWhole(entry), hasStarted || !wasTapped,
              let next = nextPlayableIndex(after: current), next != current, canPlayNow(queue[next]) else { return }
        metrics.recordQueueEvent("No internet: \(entry.videoID) can't play, going to \(queue[next].videoID)")
        resumeAt[entry.id] = nil
        startEntry(next, userInitiated: false)
    }

    /// A saved song that doesn't play.
    private func removeSaved(_ videoID: String) {
        SavedSongs.shared.remove(videoID)
        OfflineMode.shared.savedSongsChanged()
    }

    // MARK: Fallback links

    /// Puts the next unexpired fallback link of `entry`'s failed link in the cache, so the next
    /// resolve uses it instead of extracting again. A direct link has none: the next resolve gets
    /// another direct link, and after a second failure goes to `resolver`. Returns where the next
    /// link comes from, or nil if nothing is left.
    private func fallBack(from entry: QueueEntry, reason: String, refused: Bool = false) -> String? {
        guard let failed = entryStream[entry.id] else { return nil }
        if failed.isSaved {
            removeSaved(entry.videoID)
            metrics.recordQueueEvent("\(entry.videoID): the saved song failed (\(reason)) and was removed; streaming it")
            return "streaming"
        }
        if failed.isDirect, directRetried.insert(entry.videoID).inserted {
            streamCache[entry.videoID] = nil
            directFailure = Task { await directLinks.linkFailed(refused: refused) }
            metrics.recordQueueEvent("\(entry.videoID): direct link failed (\(reason)); getting another one")
            return "new direct link"
        }
        if failed.isDirect, needsFullExtraction.insert(entry.videoID).inserted {
            streamCache[entry.videoID] = nil
            directFailure = Task { await directLinks.linkFailed(refused: refused) }
            metrics.recordQueueEvent("\(entry.videoID): direct link failed (\(reason)); using YouTubeKit")
            return "YouTubeKit"
        }
        var rest = failed.fallbacks
        while !rest.isEmpty {
            let next = rest.removeFirst()
            if let expires = next.expiresAt, expires.timeIntervalSinceNow < Self.cacheMargin { continue }
            streamCache[entry.videoID] = next.withFallbacks(rest)
            let wait = next.availableAt.timeIntervalSinceNow
            let when = wait > 0 ? String(format: ", its ad period ends in %.1f s", wait) : ""
            metrics.recordQueueEvent("\(entry.videoID): \(failed.source ?? "?") link failed (\(reason)); falling back to \(next.source ?? "?")\(when)")
            return next.source ?? "?"
        }
        return nil
    }

    /// Writes `item`'s link to the "Links per song" log, once per link.
    private func recordLink(_ item: AVPlayerItem, entryID: UUID, outcome: String, failed: Bool,
                            fellBackTo: String? = nil, error: String? = nil) {
        guard let stream = entryStream[entryID], let index = index(of: entryID) else { return }
        guard linksRecorded.insert("\(entryID)|\(stream.url.absoluteString)").inserted else { return }
        let videoID = queue[index].videoID
        let life = stream.expiresAt.flatMap { expires in linkOrigin[videoID].map { expires.timeIntervalSince($0.at) } }
        metrics.recordLink(videoID: videoID, source: stream.source, url: stream.url, expiresAt: stream.expiresAt,
                           linkLife: life, played: item.currentTime().seconds, length: entryDuration[entryID]?.seconds,
                           transfer: LinkTransfer.read(item), outcome: outcome, failed: failed, fellBackTo: fellBackTo,
                           error: error)
    }

    private func recordCurrentLink(outcome: String) {
        guard let item = player.currentItem, let entryID = itemEntry[ObjectIdentifier(item)] else { return }
        recordLink(item, entryID: entryID, outcome: outcome, failed: false)
    }

    /// The next item of this song continues where `item` was, or was told to start.
    private func keepPosition(of item: AVPlayerItem, entryID: UUID) {
        let position = item.currentTime()
        if position.seconds > 1 {
            resumeAt[entryID] = position
        } else if let continueAt, continueAt.entryID == entryID {
            resumeAt[entryID] = continueAt.position
        }
    }

    /// Starts the current song again with another link if its link hasn't sent anything at all.
    private func replaceSilentLink(after limit: Double) -> Bool {
        guard let item = player.currentItem, item.status == .unknown, item.loadedTimeRanges.isEmpty,
              let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return false }
        // The few hundred bytes before the first piece don't count.
        let header = entryStream[entryID]?.pieces?.headerLength ?? 0
        guard LinkTransfer.read(item).bytes <= Int64(header) else { return false }
        let entry = queue[index]
        let reason = "silent for \(Int(limit)) s"
        silentLinks[entryID, default: 0] += 1
        var next = fallBack(from: entry, reason: reason)
        if next == nil {
            streamCache[entry.videoID] = nil
            next = "new extraction"
            metrics.recordQueueEvent("\(entry.videoID): \(entryStream[entryID]?.source ?? "?") link \(reason); getting new links")
        }
        keepPosition(of: item, entryID: entryID)
        recordLink(item, entryID: entryID, outcome: reason, failed: true, fellBackTo: next, error: "no answer")
        startEntry(index, userInitiated: entryID == userStartedEntry, keepNext: true, retry: true)
        return true
    }

    /// Replaces a silent link, or fails with a visible error if buffering doesn't turn into sound in time.
    private func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task {
            var waited = 0.0
            if let entry = self.currentEntry,
               let limit = SilentLink.limit(tries: self.silentLinks[entry.id] ?? 0) {
                try? await Task.sleep(for: .seconds(limit))
                guard !Task.isCancelled, self.state == .buffering else { return }
                if self.replaceSilentLink(after: limit) { return }
                waited = limit
            }
            try? await Task.sleep(for: .seconds(Self.bufferTimeout - waited))
            guard !Task.isCancelled, self.state == .buffering else { return }
            let reason = self.player.reasonForWaitingToPlay?.rawValue ?? "unknown"
            if let item = self.player.currentItem, let entryID = self.itemEntry[ObjectIdentifier(item)],
               let index = self.index(of: entryID), self.playbackRetries[entryID] == nil,
               let fellBackTo = self.fallBack(from: self.queue[index], reason: "buffering over \(Int(Self.bufferTimeout)) s (\(reason))") {
                self.keepPosition(of: item, entryID: entryID)
                self.recordLink(item, entryID: entryID, outcome: "buffering over \(Int(Self.bufferTimeout)) s (\(reason))",
                                failed: true, fellBackTo: fellBackTo, error: "buffering timeout")
                self.startEntry(index, userInitiated: entryID == self.userStartedEntry, keepNext: true, retry: true)
                return
            }
            self.fail("Buffering took longer than \(Int(Self.bufferTimeout)) s (reason: \(reason))", nil)
        }
    }

    private func fail(_ title: String, _ error: (any Error)?) {
        watchdog?.cancel()
        prepareTask?.cancel()
        pendingTiming = nil
        trace = nil
        startNextWhenReady = false
        waitsForNetwork = false
        retryAvailableAt = nil
        player.pause()
        failure = Self.problem(of: error)
        lastErrorText = Self.clock(Date()) + " " + Self.describe(title, error)
        state = .failed
        if let resolverError = error as? ResolverError, resolverError.isPermanent {
            shortError = resolverError.shortLabel
            canRetry = false
        } else {
            shortError = nil
            canRetry = true
        }
        updateNowPlaying()
    }

    private func activateSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            metrics.audioSessionError = "setActive: \(error.localizedDescription)"
        }
    }

    private static func clock(_ date: Date?) -> String {
        date?.formatted(date: .omitted, time: .shortened) ?? "?"
    }

    /// Every domain and code in the error chain plus the top description,
    /// e.g. "CoreMediaErrorDomain -12660 < NSURLErrorDomain -1011: HTTP 403: Forbidden".
    private static func errorDetail(_ error: any Error) -> String {
        if error is ResolverError || error is TimeoutError { return shortReason(error) }
        var codes: [String] = []
        var current: NSError? = error as NSError
        while let e = current, codes.count < 4 {
            codes.append("\(e.domain) \(e.code)")
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return codes.joined(separator: " < ") + ": " + (error as NSError).localizedDescription
    }

    private static func shortReason(_ error: any Error) -> String {
        if let resolverError = error as? ResolverError, let label = resolverError.shortLabel {
            return label
        }
        if error is TimeoutError { return "timed out" }
        if let urlError = error as? URLError {
            return urlError.code == .notConnectedToInternet ? "offline" : "network error \(urlError.code.rawValue)"
        }
        return error.localizedDescription
    }

    private static func describe(_ title: String, _ error: (any Error)?) -> String {
        guard let error else { return title }
        var lines = [title, error.localizedDescription]
        var nsError: NSError? = error as NSError
        while let current = nsError {
            lines.append("\(current.domain) \(current.code)")
            nsError = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        if let resolverError = error as? ResolverError, !resolverError.reports.isEmpty {
            lines.append("What each client said:")
            lines.append(contentsOf: resolverError.reports)
        }
        lines.append(String(reflecting: error))
        return lines.joined(separator: "\n")
    }
}

// MARK: - Queue (0.13.0): order, repeat, links ahead, autoplay, saving

extension Player {
    /// Called whenever `currentIndex` is set: history, autoplay refill, saving.
    fileprivate func currentChanged() {
        let id = currentEntry?.id
        guard id != lastCurrentID else { return }
        if let old = lastCurrentID, !goingBack, !restoring, queue.contains(where: { $0.id == old }) {
            playedHistory.append(old)
            if playedHistory.count > QueueValues.Engine.historyLimit { playedHistory.removeFirst() }
        }
        goingBack = false
        lastCurrentID = id
        guard !restoring else { return }
        checkAutoplayRefill()
        queueChanged()
    }

    /// Something about the queue changed: lock screen info, debug lines, save soon.
    fileprivate func queueChanged() {
        guard !restoring else { return }
        refreshDebugLines()
        updateNowPlaying()
        scheduleSave()
    }

    fileprivate func refreshDebugLines() {
        let index = currentIndex.map { "\($0)" } ?? "-"
        let contextText = context.map { "\($0.name) (\($0.kind.rawValue))" } ?? "none"
        queueDebugLine = "Queue: \(queue.count) items, index \(index), shuffle \(shuffle ? "on" : "off"), repeat \(repeatMode.rawValue), context \(contextText), history \(playedHistory.count)"
        let rest = upcoming
        let ready = rest.filter { $0.source == .autoplay }.count
        let prepared = rest.filter { hasFreshLink($0.videoID) }.count
        var line = "Autoplay: \(ready) ready, \(prepared) urls prepared"
        if context != nil {
            var notes: [String] = []
            if radioTask != nil { notes.append("fetching") }
            if !radioBuffer.isEmpty { notes.append("\(radioBuffer.count) buffered") }
            if radioStarted { notes.append("\(radioPools.reduce(0) { $0 + $1.count }) more in \(radioPools.count) radios") }
            if let radioFailure { notes.append("failed: \(radioFailure)" + (radioRetryPending ? ", retry at half" : "")) }
            if repeatMode == .all { notes.append("refill off (repeat all)") }
            if !notes.isEmpty { line += " (" + notes.joined(separator: ", ") + ")" }
        }
        autoplayDebugLine = line
    }

    /// The player pauses at an item's end when nothing is queued after it (end of queue, repeat one),
    /// so the song stays loaded; otherwise it advances to the queued next song.
    fileprivate func updateActionAtEnd() {
        let queuedNext = player.items().count > 1
        player.actionAtItemEnd = (repeatMode == .one || !queuedNext || sleepChoice == .endOfTrack) ? .pause : .advance
    }

    /// The play order or repeat changed: drop a queued next song that is no longer next, and prepare again.
    fileprivate func resyncNext() {
        guard !startNextWhenReady, let current = currentIndex else { return }
        let next = nextPlayableIndex(after: current)
        let expected = (repeatMode == .one || stopAfterCurrent != nil || next == current) ? nil : next.map { queue[$0].id }
        for item in player.items() where item !== player.currentItem {
            let id = itemEntry[ObjectIdentifier(item)]
            guard id != expected else { continue }
            if let id, let i = index(of: id), queue[i].status == .ready { queue[i].status = .waiting }
            unregister(item)
            player.remove(item)
        }
        // A prepare that was running for another song: its link stays cached.
        if prepareTask != nil {
            prepareTask?.cancel()
            prepareTask = nil
        }
        for i in queue.indices where i != current && queue[i].status == .preparing { queue[i].status = .waiting }
        updateActionAtEnd()
        if soundStartedAt != nil { prepareNext() } else { needsPrepareNext = true }
    }

    /// Plays the ended `item` again from 0 (repeat one; repeat all with one song).
    fileprivate func replay(_ item: AVPlayerItem, index: Int, reason: String) {
        previousEnded = nil
        queue[index].status = .playing
        metrics.recordQueueEvent("Replaying \(queue[index].videoID) (\(reason))")
        guard player.currentItem === item else {
            startEntry(index, userInitiated: false)
            return
        }
        state = .buffering
        player.seek(to: .zero) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.player.play() } }
        }
        startWatchdog()
    }

    // MARK: Links ahead

    /// Resolves links for the songs after the next one (the next one is `prepareNext`'s), up to
    /// `linksAhead` songs in all, one extraction at a time. Autoplay queues only; lists prepare the
    /// next song at first sound as before.
    fileprivate func prefetchAhead() {
        guard context?.kind == .single else { return }
        guard prefetchTask == nil else {
            prefetchAgain = true
            return
        }
        prefetchTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                self.prefetchAgain = false
                while let entry = self.nextPrefetchTarget() {
                    await self.loadTask?.value
                    await self.prepareTask?.value
                    if Task.isCancelled { break }
                    // The queue may have moved on while waiting: pick the target again.
                    if self.nextPrefetchTarget()?.id != entry.id { continue }
                    do {
                        _ = try await self.resolve(entry)
                        self.metrics.recordQueueEvent("Link ahead ready: \(entry.videoID)")
                    } catch is CancellationError {
                        break
                    } catch {
                        self.prefetchFailed.insert(entry.videoID)
                        self.metrics.recordQueueEvent("Link ahead for \(entry.videoID) failed: \(Self.shortReason(error))")
                        if case .botCheck = Self.kind(of: error) {
                            self.botCheckHit(error)
                            self.prefetchTask = nil
                            return
                        }
                        if case .backingOff = Self.kind(of: error) { break }
                    }
                    self.refreshDebugLines()
                }
            } while self.prefetchAgain && !Task.isCancelled
            self.prefetchTask = nil
            self.refreshDebugLines()
        }
    }

    /// The first song in the links-ahead window that has no fresh link and isn't being prepared.
    private func nextPrefetchTarget() -> QueueEntry? {
        guard context?.kind == .single, stopAfterCurrent == nil, !backoff.isActive(), !OfflineMode.shared.isOn,
              let current = currentIndex else { return nil }
        var index = current
        var seen: Set<Int> = [current]
        for step in 0..<QueueValues.Engine.linksAhead {
            guard let next = nextPlayableIndex(after: index), seen.insert(next).inserted else { return nil }
            index = next
            let entry = queue[next]
            // The next song itself is prepareNext's (unless repeat one keeps it out of the player).
            if step == 0 && repeatMode != .one { continue }
            switch entry.status {
            case .waiting, .played: break
            default: continue
            }
            if hasFreshLink(entry.videoID) || prefetchFailed.contains(entry.videoID) { continue }
            return entry
        }
        return nil
    }

    // MARK: Autoplay

    fileprivate func stopRadio() {
        radioTask?.cancel()
        radioTask = nil
        radioGeneration = UUID()
        radioSeed = nil
        radioStarted = false
        radioSource = nil
        radioContinuation = nil
        radioBuffer = []
        radioPools = []
        radioAsked = []
        radioRetryPending = false
        radioRetryUsed = false
        radioFailure = nil
        radioDismissed = []
        radioEmptyRounds = 0
        finishedSongs = []
        artistSkips = ArtistSkips()
        prefetchTask?.cancel()
        prefetchTask = nil
    }

    /// Similar songs from this one's radio and others that fit; replaces any earlier autoplay list.
    fileprivate func startRadio(seed: String) {
        radioSeed = seed
        fetchRadio()
    }

    /// The first radio, or more songs when it was there already.
    private func fetchRadio() {
        guard let seed = radioSeed, radioTask == nil else { return }
        // Settings > Playback > Autoplay off (0.23.0): no first page and no refills.
        guard PlaybackSettings.autoplay else {
            metrics.recordQueueEvent("Autoplay: off in Settings, no radio for \(seed)")
            return
        }
        let generation = radioGeneration
        radioTask = Task { [weak self] in
            guard let self else { return }
            let isThere = await self.loadAutoplay(seed, generation)
            guard generation == self.radioGeneration else { return }
            self.radioTask = nil
            self.refreshDebugLines()
            if isThere { self.checkAutoplayRefill() }
        }
        refreshDebugLines()
    }

    /// The songs that learn (0.50.0). False: the internet didn't answer, the next song change tries again.
    private func loadAutoplay(_ seed: String, _ generation: UUID) async -> Bool {
        func isOver() -> Bool { Task.isCancelled || generation != radioGeneration }
        var added = 0
        if !radioStarted {
            let song = queue.first { $0.videoID == seed }?.song
            do {
                let (page, source, note) = try await AutoplayMaker.firstRadio(seed, of: song, radio)
                guard !isOver() else { return false }
                radioStarted = true
                radioSource = source
                radioContinuation = page.continuation
                radioFailure = nil
                radioPools = [page.songs]
                radioAsked = [seed, source]
                metrics.recordRadio("\(source): " + page.detail)
                if let note { metrics.recordQueueEvent("Autoplay: \(note)") }
            } catch {
                guard !isOver(), !(error is CancellationError) else { return false }
                radioFailed(seed, error, isFirst: true)
                return false
            }
            // The next song doesn't wait for the other radios.
            added += await chooseAutoplay(AutoplayRules.firstSongs, generation)
            guard !isOver() else { return false }
        }
        let answered = await askMoreRadios(generation)
        guard !isOver() else { return false }
        let have = upcoming.filter { $0.source == .autoplay }.count
        added += await chooseAutoplay(QueueValues.Engine.autoplayTarget - have, generation)
        guard !isOver() else { return false }
        if added > 0 {
            radioEmptyRounds = 0
        } else if answered {
            radioEmptyRounds += 1
        }
        return added > 0 || answered
    }

    /// The radios of songs that went well in this queue and of favourites that fit, and the next page of the first
    /// radio when little is left. False: none of them answered.
    private func askMoreRadios(_ generation: UUID) async -> Bool {
        let known = await taste?.current() ?? AutoplayKnowledge()
        guard generation == radioGeneration else { return false }
        let seeds = await AutoplayMaker.seeds(askForAutoplay(0), known)
        guard generation == radioGeneration, let source = radioSource ?? radioSeed else { return false }
        let token = radioPools.reduce(0) { $0 + $1.count } < QueueValues.Engine.autoplayPoolLow ? radioContinuation : nil
        guard !seeds.isEmpty || token != nil else { return true }

        typealias Answer = (song: Song?, page: Result<RadioPage, any Error>)
        let radio = self.radio
        let answers = await withTaskGroup(of: Answer.self) { group in
            for song in seeds {
                group.addTask {
                    do { return (song, .success(try await radio.radio(for: song.videoID))) } catch { return (song, .failure(error)) }
                }
            }
            if let token {
                group.addTask {
                    do { return (nil, .success(try await radio.more(for: source, continuation: token))) } catch { return (nil, .failure(error)) }
                }
            }
            var answers: [Answer] = []
            for await answer in group { answers.append(answer) }
            return answers
        }
        guard generation == radioGeneration, !Task.isCancelled else { return false }

        var answered = false
        for (song, result) in answers {
            switch result {
            case let .success(page):
                answered = true
                radioFailure = nil
                metrics.recordRadio("\(song?.videoID ?? source): " + page.detail)
                if let song {
                    radioAsked.insert(song.videoID)
                    radioPools.append(page.songs)
                    metrics.recordAutoplay("Also asked for the radio of \(song.title) – \(song.artist)")
                } else {
                    radioContinuation = page.continuation
                    if radioPools.isEmpty { radioPools = [[]] }
                    radioPools[0] += page.songs
                }
            case let .failure(error):
                radioFailed(song?.videoID ?? source, error, isFirst: false)
            }
        }
        // The first one stays, of the others the newest.
        while radioPools.count > QueueValues.Engine.autoplayPools { radioPools.remove(at: 1) }
        return answered
    }

    private func radioFailed(_ id: String, _ error: any Error, isFirst: Bool) {
        let detail = (error as? SearchError)?.detail ?? String(describing: error)
        radioFailure = Self.shortReason(error)
        metrics.recordRadio("\(id): \(isFirst ? "first radio" : "more songs") failed: \(detail)")
        metrics.recordQueueEvent("Autoplay request failed for \(id): \(Self.shortReason(error))")
        if isFirst && !radioRetryUsed {
            radioRetryPending = true
            metrics.recordQueueEvent("Autoplay: one retry when \(id) is half played")
        }
    }

    private func askForAutoplay(_ count: Int) -> AutoplayMaker.Ask {
        let first = queue.first { $0.videoID == radioSeed }?.song ?? radioPools.first?.first { $0.videoID == radioSeed }
        return AutoplayMaker.Ask(first: first, pools: radioPools, queue: queue.compactMap(\.song) + radioBuffer, dismissed: radioDismissed,
                                 mutedArtists: artistSkips.muted, finished: finishedSongs, asked: radioAsked, count: count)
    }

    /// Chooses songs and adds them to the queue. Returns how many.
    private func chooseAutoplay(_ count: Int, _ generation: UUID) async -> Int {
        guard count > 0 else { return 0 }
        let known = await taste?.current() ?? AutoplayKnowledge()
        guard generation == radioGeneration else { return 0 }
        let (choices, pools) = await AutoplayMaker.choose(askForAutoplay(count), known)
        guard generation == radioGeneration, !Task.isCancelled else { return 0 }
        radioPools = pools
        for choice in choices { metrics.recordAutoplay("\(choice.song.title) – \(choice.song.artist): \(choice.reason)") }
        // An artist can have been skipped twice in the meantime.
        return addAutoplay(choices.map(\.song).filter { !artistSkips.muted.contains(SameSong.artistKey($0.artist)) })
    }

    /// Adds chosen songs (no duplicates of the queue or the playing song) up to the target; the rest
    /// waits in the buffer. With shuffle on, the new songs are added in a random order.
    @discardableResult
    private func addAutoplay(_ songs: [Song]) -> Int {
        var known = Set(queue.map(\.videoID))
        if let seed = radioSeed { known.insert(seed) }
        known.formUnion(radioDismissed)
        var fresh: [Song] = []
        for song in radioBuffer + songs where known.insert(song.videoID).inserted {
            fresh.append(song)
        }
        // Switched off, or the list repeats, while the page was loading: kept for later.
        guard PlaybackSettings.autoplay, repeatMode != .all || context?.kind == .single else {
            radioBuffer = fresh
            refreshDebugLines()
            return fresh.count
        }
        let have = upcoming.filter { $0.source == .autoplay }.count
        let take = max(QueueValues.Engine.autoplayTarget - have, 0)
        let added = fresh.prefix(take).map {
            QueueEntry(videoID: $0.videoID, song: $0, query: nil, position: nil, source: .autoplay)
        }
        radioBuffer = Array(fresh.dropFirst(take))
        metrics.recordQueueEvent("Autoplay: +\(added.count) songs (\(radioPools.reduce(0) { $0 + $1.count }) more in \(radioPools.count) radios, \(radioBuffer.count) buffered)")
        guard !added.isEmpty else {
            refreshDebugLines()
            return 0
        }
        originalOrder += added.map(\.id)
        queue += shuffle ? added.shuffled() : added
        // The next song may not have existed until now.
        if soundStartedAt != nil { prepareNext() } else { needsPrepareNext = true }
        updateNowPlaying()
        queueChanged()
        checkAutoplayRefill()
        return added.count
    }

    /// Fewer than ~12 upcoming autoplay songs: top up from the buffer, else choose more.
    /// Not with repeat all (it loops the songs loaded so far). Nothing asked for yet (a list, or the
    /// setting was off): the first radio once few songs are left, from the last song (0.36.0).
    fileprivate func checkAutoplayRefill() {
        guard context != nil, PlaybackSettings.autoplay, repeatMode != .all, radioTask == nil else { return }
        guard radioStarted else {
            let own = upcoming.filter { $0.source != .autoplay && !$0.isSkipped }.count
            guard radioSeed == nil, own < QueueValues.Engine.autoplayStartBelow, let last = queue.last else { return }
            startRadio(seed: last.videoID)
            return
        }
        let have = upcoming.filter { $0.source == .autoplay }.count
        guard have < QueueValues.Engine.autoplayRefillBelow else { return }
        if !radioBuffer.isEmpty {
            addAutoplay([])
        } else if radioEmptyRounds < 3 {
            // After three rounds without anything new there is nothing left.
            fetchRadio()
        }
    }

    /// Next was pressed early on a song autoplay chose: after the second in a row by one artist, the artist's
    /// other songs leave the queue (0.50.0). The play log has the rest.
    fileprivate func noteEarlySkip(of song: Song) {
        let artist = SameSong.artistKey(song.artist)
        guard artistSkips.skipped(artist) else { return }
        radioBuffer.removeAll { SameSong.artistKey($0.artist) == artist }
        let rest = upcoming
        let out = rest.filter { entry in
            entry.source == .autoplay && entry.song.map { SameSong.artistKey($0.artist) == artist } ?? false
        }
        metrics.recordAutoplay("\(song.artist) skipped twice: \(out.count) more songs taken out")
        // Something has to stay for this Next.
        guard !out.isEmpty, out.count < rest.count else { return }
        remove(Set(out.map(\.id)))
    }

    /// Settings > Autoplay or the queue's button changed (0.36.0): off takes the similar songs still
    /// to play out, on brings them back or asks for them.
    fileprivate func autoplaySettingChanged() {
        let on = PlaybackSettings.autoplay
        guard on != autoplayWasOn else { return }
        autoplayWasOn = on
        metrics.recordQueueEvent("Autoplay \(on ? "on" : "off")")
        if on {
            if !radioStarted, radioTask == nil {
                radioSeed = nil
                radioRetryPending = false
                radioRetryUsed = false
                radioFailure = nil
            }
            checkAutoplayRefill()
        } else {
            withdrawAutoplay()
        }
        queueChanged()
    }

    /// The similar songs still to play leave the queue and wait in the buffer.
    fileprivate func withdrawAutoplay() {
        let out = shownUpcoming.filter { $0.source == .autoplay }
        guard !out.isEmpty else { return }
        radioBuffer = out.compactMap(\.song) + radioBuffer
        remove(Set(out.map(\.id)))
    }

    // MARK: Periodic work (every 5 s while the player's time moves)

    fileprivate func periodicTick() {
        guard state == .playing else { return }
        savePosition()
        readPair()
        prepareCrossfade()
        // A restored list may already be near its end.
        if radioSeed == nil { checkAutoplayRefill() }
        if radioRetryPending, let seed = radioSeed, currentEntry?.videoID == seed,
           let duration = currentDuration, duration > 0, elapsedSeconds >= duration / 2 {
            radioRetryPending = false
            radioRetryUsed = true
            metrics.recordQueueEvent("Autoplay: retrying the request for \(seed) (half played)")
            fetchRadio()
        }
    }

    // MARK: Saving

    private func snapshot() -> QueueStore.Saved? {
        guard let context, !queue.isEmpty else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
        let entries = originalOrder.compactMap { byID[$0] }.map {
            QueueStore.Entry(id: $0.id, videoID: $0.videoID, song: $0.song, source: $0.source, query: $0.query, position: $0.position)
        }
        let radio = radioSeed.map {
            QueueStore.Radio(seed: $0, started: radioStarted, continuation: radioContinuation, buffer: radioBuffer,
                             source: radioSource, pools: radioPools)
        }
        return QueueStore.Saved(context: context, entries: entries, playOrder: queue.map(\.id),
                                currentID: currentEntry?.id, history: playedHistory, position: elapsedSeconds,
                                shuffle: shuffle, repeatMode: repeatMode, radio: radio)
    }

    fileprivate func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    fileprivate func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard !restoring else { return }
        if let saved = snapshot() {
            if let error = store.save(saved) { metrics.recordQueueEvent("Saving queue.json failed: \(error)") }
        }
        savePosition()
    }

    /// The position alone, in a small file, so the whole queue isn't rewritten every 5 s.
    fileprivate func savePosition() {
        guard !restoring, let id = currentEntry?.id else { return }
        store.savePosition(.init(currentID: id, position: elapsedSeconds))
    }

    /// Loads queue.json: the last song is shown paused and is resolved only when play is pressed.
    fileprivate func restore() {
        let loaded = store.load()
        guard let saved = loaded.saved else {
            if let problem = loaded.problem { metrics.recordQueueEvent("Queue not restored: \(problem)") }
            refreshDebugLines()
            return
        }
        restoring = true
        defer {
            restoring = false
            refreshDebugLines()
        }
        let entries = saved.entries.map {
            QueueEntry(id: $0.id, videoID: $0.videoID, song: $0.song, query: $0.query, position: $0.position, source: $0.source)
        }
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var order = saved.playOrder.compactMap { byID[$0] }
        if order.count != entries.count { order = entries } // inconsistent file: original order
        context = saved.context
        shuffle = saved.shuffle
        repeatMode = saved.repeatMode
        originalOrder = entries.map(\.id)
        queue = order
        playedHistory = saved.history.filter { byID[$0] != nil }
        if let radio = saved.radio {
            radioSeed = radio.seed
            radioStarted = radio.started
            radioContinuation = radio.continuation
            radioBuffer = radio.buffer
            radioSource = radio.source
            radioPools = radio.pools ?? []
            radioAsked = Set([radio.seed, radio.source].compactMap { $0 })
        }
        guard let currentID = saved.currentID, let index = index(of: currentID) else { return }
        currentIndex = index
        lastCurrentID = currentID
        var position = saved.position
        if let sidecar = loaded.position, sidecar.currentID == currentID { position = sidecar.position }
        restoredPosition = max(position, 0)
        if position > 1 { resumeAt[currentID] = CMTime(seconds: position, preferredTimescale: 1000) }
        currentDuration = queue[index].song?.durationSeconds
        pausedOnPurpose = true
        state = .paused
        metrics.recordQueueEvent(String(format: "Queue restored: %d songs, %@ at %.0f s, paused", queue.count, queue[index].videoID, position))
    }
}

// MARK: - Queue edits (0.14.0): Add to Queue, drag, Move up, Remove, tap a row

extension Player {
    /// Repeat all: the queue shows the start of the list after the last song (Nikola, 16 Dec).
    private var shownWraps: Bool { repeatMode == .all }

    /// The songs after the playing one, in the order they will play: what the queue lists.
    /// Lists: the list from the next song on; added songs right after the playing one; shuffle: the
    /// stored shuffled order. With repeat all, the songs before the playing one follow at the end.
    var shownUpcoming: [QueueEntry] {
        guard let current = currentIndex, queue.indices.contains(current) else { return [] }
        let after = queue[(current + 1)...]
        return shownWraps ? Array(after) + queue[..<current] : Array(after)
    }

    /// What the queue lists. During a mix the old song is still the playing one, so the new one stays on top,
    /// where it can't be moved or removed any more.
    var listedUpcoming: [QueueEntry] {
        guard let mixing, let current = currentEntry else { return shownUpcoming }
        return [current] + shownUpcoming.filter { $0.id != mixing.entry.id }
    }

    /// Add to Queue: `songs` play right after the playing song (after songs added before), in this
    /// order, tagged userAdded; then the queue continues where it was. Nothing in the queue: they
    /// start like Play (in order, shuffle off).
    func addToQueue(_ songs: [Song], from name: String) {
        guard !songs.isEmpty else { return }
        guard let current = currentEntry else {
            metrics.recordQueueEvent("Add to Queue (\(name)): queue empty, playing the \(songs.count) songs")
            playAll(songs, shuffled: false, context: name)
            return
        }
        let added = songs.map { QueueEntry(videoID: $0.videoID, song: $0, query: nil, position: nil, source: .userAdded) }
        let byID = Dictionary(uniqueKeysWithValues: (queue + added).map { ($0.id, $0) })
        let isAdded = { (id: UUID) in byID[id]?.source == .userAdded }
        let ids = added.map(\.id)
        let order = QueueOrdering.insertUserAdded(ids, into: queue.map(\.id), after: current.id, isUserAdded: isAdded)
        if shuffle {
            originalOrder = QueueOrdering.insertUserAdded(ids, into: originalOrder, after: current.id, isUserAdded: isAdded)
        }
        applyOrder(order, byID: byID, syncOriginal: !shuffle,
                   log: "Add to Queue (\(name)): +\(songs.count) songs after \(current.videoID)")
    }

    /// Drag in the queue: `id` goes to position `to` of `shownUpcoming`. The source tag stays.
    /// Shuffle off: the list order changes too; shuffle on: only the shuffled order (lost when
    /// shuffle goes off, Nikola approved).
    func moveUpcoming(_ id: UUID, to: Int) {
        guard let current = currentIndex,
              let order = QueueOrdering.move(id, to: to, order: queue.map(\.id), current: current, wrap: shownWraps) else { return }
        let name = queue.first { $0.id == id }?.videoID ?? "?"
        applyOrder(order, byID: Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) }), syncOriginal: !shuffle,
                   log: "Queue: moved \(name) to place \(to + 1)")
    }

    /// Swipe in the queue: the songs leave the queue (never the playing song).
    func remove(_ ids: Set<UUID>) {
        guard let current = currentIndex, !ids.isEmpty else { return }
        let result = QueueOrdering.remove(ids, order: queue.map(\.id), current: current)
        let removed = queue.count - result.order.count
        applyOrder(result.order, byID: Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) }), syncOriginal: false,
                   log: "Queue: removed \(removed) songs")
    }

    /// Clear (0.36.0): every song still to play leaves; the playing one goes on. With autoplay on,
    /// other similar songs fill the queue again.
    func clearQueue() {
        let shown = shownUpcoming
        guard let current = currentEntry, !shown.isEmpty else { return }
        let exhausted = radioStarted && radioBuffer.isEmpty && radioEmptyRounds >= 3 && current.videoID != radioSeed
        if radioTask == nil, exhausted || !radioStarted {
            // This radio has nothing more, or never came: the next one starts from the playing song.
            stopRadio()
        }
        radioDismissed.formUnion(shown.map(\.videoID))
        metrics.recordQueueEvent("Queue: cleared")
        remove(Set(shown.map(\.id)))
    }

    /// Tapping a row in the queue: plays that song and keeps the queue; added songs that would
    /// be skipped move to right after it. A dimmed one (no internet, not on the phone) does nothing.
    func playFromQueue(_ id: UUID) {
        if mixing != nil, id == currentEntry?.id { return next() }
        guard let current = currentIndex, let tapped = queue.first(where: { $0.id == id }),
              OfflineMode.shared.canPlay(tapped.videoID) else { return }
        let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
        let isAdded = { (id: UUID) in byID[id]?.source == .userAdded }
        guard let order = QueueOrdering.jump(to: id, order: queue.map(\.id), current: current, wrap: shownWraps,
                                             isUserAdded: isAdded) else { return }
        queue = order.compactMap { byID[$0] }
        // The playing song keeps its index (QueueOrdering.rebuild).
        if !shuffle { originalOrder = queue.map(\.id) }
        guard let target = index(of: id) else { return }
        metrics.recordQueueEvent("Queue: tapped \(queue[target].videoID)")
        startEntry(target, userInitiated: true)
        queueChanged()
    }

    /// Puts the new play order in place and keeps everything that depends on it in step: the song
    /// loaded after the current one, links ahead, autoplay refill (below ~12), lock screen, queue.json.
    /// `syncOriginal`: shuffle is off, so the list order is the play order.
    private func applyOrder(_ ids: [UUID], byID: [UUID: QueueEntry], syncOriginal: Bool, log: String) {
        let currentID = currentEntry?.id
        queue = ids.compactMap { byID[$0] }
        if syncOriginal {
            originalOrder = queue.map(\.id)
        } else {
            let present = Set(ids)
            originalOrder = originalOrder.filter { present.contains($0) }
        }
        if let currentID { currentIndex = index(of: currentID) }
        metrics.recordQueueEvent(log)
        resyncNext()
        checkAutoplayRefill()
        queueChanged()
    }
}

// MARK: - Sleep timer (0.14.0)

extension Player {
    /// Starts or replaces the sleep timer. Timed options keep an absolute end date (not a counter),
    /// so they also run out correctly with the screen locked; playing audio keeps the app running.
    func setSleepTimer(_ choice: SleepChoice) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepChoice = choice
        switch choice {
        case let .minutes(minutes):
            let end = Date().addingTimeInterval(Double(minutes) * 60)
            sleepEndsAt = end
            sleepTask = Task { [weak self] in
                while true {
                    let left = end.timeIntervalSinceNow
                    if left <= 0 { break }
                    try? await Task.sleep(for: .seconds(min(left, 30)))
                    if Task.isCancelled { return }
                }
                self?.sleepTimerRanOut()
            }
            metrics.recordQueueEvent("Sleep timer: \(minutes) min (until \(Self.clock(end)))")
        case .endOfTrack:
            sleepEndsAt = nil
            metrics.recordQueueEvent("Sleep timer: end of track")
        }
        updateActionAtEnd()
    }

    func turnOffSleepTimer() {
        guard sleepChoice != nil else { return }
        clearSleepTimer(reason: "turned off")
    }

    /// Debug screen: "Sleep timer: off / N s left / end of track".
    func sleepDebugLine(at now: Date) -> String {
        switch sleepChoice {
        case nil: return "Sleep timer: off"
        case .endOfTrack: return "Sleep timer: end of track"
        case .minutes:
            let left = max(Int((sleepEndsAt?.timeIntervalSince(now) ?? 0).rounded(.up)), 0)
            return "Sleep timer: \(left) s left"
        }
    }

    fileprivate func clearSleepTimer(reason: String) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepChoice = nil
        sleepEndsAt = nil
        updateActionAtEnd()
        metrics.recordQueueEvent("Sleep timer off (\(reason))")
    }

    /// A timed sleep timer ran out: fade out over ~3 s, then pause; the timer clears.
    private func sleepTimerRanOut() {
        clearSleepTimer(reason: "ran out")
        switch state {
        case .playing, .buffering:
            cancelSleepFade()
            let steps = QueueValues.SleepTimer.fadeSteps
            fadeTask = Task { [weak self] in
                for step in 1...steps {
                    try? await Task.sleep(for: .seconds(QueueValues.SleepTimer.fadeSeconds / Double(steps)))
                    guard let self, !Task.isCancelled else { return }
                    self.sleepLevel = Float(steps - step) / Float(steps)
                    self.applyVolume()
                }
                guard let self, !Task.isCancelled else { return }
                if self.state == .playing || self.state == .buffering {
                    self.togglePause()
                    self.metrics.recordQueueEvent("Sleep timer: paused after the fade-out")
                }
                self.sleepLevel = 1
                self.applyVolume()
                self.fadeTask = nil
            }
        case .resolving:
            // Nothing makes sound yet: stop loading and stay paused on this song.
            clearPlayer()
            unloadedReason = "stopped by the sleep timer before it loaded"
            pausedOnPurpose = true
            state = .paused
            metrics.recordQueueEvent("Sleep timer: stopped loading, paused")
        default:
            metrics.recordQueueEvent("Sleep timer ran out while not playing: nothing to pause")
        }
    }

    /// The user plays or starts something during the fade-out: full volume again.
    fileprivate func cancelSleepFade() {
        guard fadeTask != nil else { return }
        fadeTask?.cancel()
        fadeTask = nil
        sleepLevel = 1
        applyVolume()
    }

    /// "End of track": the current song ended; pause instead of moving on, also with repeat one or
    /// all (no replay). The next song (in order) becomes current, paused at 0, so Play continues the
    /// queue; with repeat one, or at the end of the queue, the ended song stays, paused at 0.
    fileprivate func sleepEndOfTrack(_ item: AVPlayerItem, index: Int) {
        clearSleepTimer(reason: "end of track reached")
        previousEnded = nil
        watchdog?.cancel()
        pausedOnPurpose = true
        if repeatMode != .one, let next = nextPlayableIndex(after: index), next != index {
            clearPlayer()
            queue[index].status = .played
            currentIndex = next
            queue[next].status = .waiting
            restoredPosition = 0
            stream = nil
            currentDuration = queue[next].song?.durationSeconds
            unloadedReason = "paused by the sleep timer (end of track) before this song"
            state = .paused
            metrics.recordQueueEvent("Sleep timer: \(queue[index].videoID) ended, paused before \(queue[next].videoID)")
        } else {
            queue[index].status = .playing
            player.pause()
            player.seek(to: .zero)
            state = .paused
            metrics.recordQueueEvent("Sleep timer: \(queue[index].videoID) ended, paused on it at 0 s")
        }
        queueChanged()
    }
}

// MARK: - Crossfade (0.37.0, design/player-0.35/CROSSFADE.md)

extension Player {
    /// What stands in the way of a fade after the current song; the next song if nothing does.
    private func crossfadeTarget() -> (next: QueueEntry?, obstacle: String?) {
        guard let current = currentIndex else { return (nil, "nothing playing") }
        let next = nextPlayableIndex(after: current).flatMap { $0 == current ? nil : queue[$0] }
        let queuedID = player.items().first { $0 !== player.currentItem }.flatMap { itemEntry[ObjectIdentifier($0)] }
        var s = CrossfadeRules.Situation()
        s.isOn = PlaybackSettings.crossfade
        s.repeatsOne = repeatMode == .one
        s.stopsAfterSong = stopAfterCurrent != nil || sleepChoice == .endOfTrack
        s.hasNext = next != nil
        s.length = currentDuration
        s.isOnAirPlay = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
        if let next {
            s.nextIsReady = next.status == .ready && queuedID == next.id && entryStream[next.id] != nil
                && staleLinks[next.id] == nil && resumeAt[next.id] == nil
            s.nextLength = entryDuration[next.id]?.seconds ?? next.song?.durationSeconds
        }
        return (next, CrossfadeRules.obstacle(s))
    }

    /// Every 5 s while playing: near the song's end, loads the next song into a second player.
    /// With crossfade off nothing happens here, and there never is a second player.
    fileprivate func prepareCrossfade() {
        guard PlaybackSettings.crossfade, standby == nil, tail == nil, let current = currentEntry,
              let length = currentDuration else { return }
        let left = length - elapsedSeconds
        let fade = PlaybackSettings.crossfadeLength
        // The DJ has its own time: earlier where it leaves out a quiet ending, later for a single bar.
        let mix = currentMix().flatMap { $0.start - elapsedSeconds >= Self.mixLead ? $0 : nil }
        if let mix {
            guard mix.start - elapsedSeconds <= CrossfadeRules.prepareWithin(for: 0) else { return }
        } else {
            guard left <= CrossfadeRules.prepareWithin(for: fade), left > CrossfadeRules.shortest(for: fade) else { return }
        }
        let target = crossfadeTarget()
        guard target.obstacle == nil, let next = target.next, let queued = entryStream[next.id] else {
            let note = "No crossfade after \(current.videoID): \(target.obstacle ?? "no link")"
            if note != crossfadeNote { metrics.recordQueueEvent(note) }
            crossfadeNote = note
            return
        }
        // From its file if it is on the phone by now, else a copy from the same link; the one queued in
        // `player` stays as the way without a fade.
        let stream = pair?.old == current.id && pair?.new == next.id ? pair?.file ?? queued : queued
        let item = makeItem(stream, for: next)
        entryStream[next.id] = queued
        let second = Self.makePlayer()
        second.volume = 0
        second.actionAtItemEnd = .pause
        second.insert(item, after: nil)
        standby = Standby(player: second, item: item, stream: stream, entryID: next.id, after: current.id, mix: mix)
        metrics.recordQueueEvent(String(format: "%@: loading %@%@, %.1f s before the end of %@", mix == nil ? "Crossfade" : "DJ",
                                        next.videoID, stream.isSaved ? " from the phone" : "", left, current.videoID))
        standbyTask = Task { [weak self] in
            if let mix = self?.standby?.mix { await self?.prepareMix(mix, with: second) }
            while true {
                guard !Task.isCancelled, let self, self.checkStandby() else { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Puts the waiting song where the mix takes it up. Without that it just fades.
    private func prepareMix(_ mix: DJRules.Mix, with second: AVQueuePlayer) async {
        var waited = 0.0
        while !Task.isCancelled, second.status != .readyToPlay || second.currentItem?.status != .readyToPlay, waited < Self.mixLead {
            try? await Task.sleep(for: .milliseconds(50))
            waited += 0.05
        }
        guard !Task.isCancelled else { return }
        let isReady = await BeatStart.prepare(second, at: mix.newStart, rate: mix.rate)
        guard !Task.isCancelled, standby?.player === second else { return }
        if isReady {
            standby?.isPrepared = true
        } else {
            giveUpMix(because: "the next song didn't get ready")
        }
    }

    /// It fades as without the DJ.
    private func giveUpMix(because reason: String) {
        metrics.recordQueueEvent("DJ: no mix (\(reason))")
        standby?.mix = nil
        standby?.player.automaticallyWaitsToMinimizeStalling = true
    }

    /// False once there is nothing more to wait for: the fade started, or won't happen.
    private func checkStandby() -> Bool {
        guard let standby else { return false }
        let target = crossfadeTarget()
        guard state == .playing, currentEntry?.id == standby.after, target.obstacle == nil,
              target.next?.id == standby.entryID, let length = currentDuration else {
            dropStandby(because: target.obstacle ?? "playback changed")
            return false
        }
        if let mix = standby.mix {
            // Nil for a moment while the playing song buffers.
            guard let left = player.currentItem.flatMap({ BeatStart.seconds(until: mix.start, of: $0) }) else { return true }
            if left > CrossfadeRules.prepareWithin(for: 0) + 1 {
                dropStandby(because: "moved away from the end")
                return false
            }
            if left > BeatStart.ahead { return true }
            if standby.isPrepared, left > Self.latestOrder {
                startCrossfade(over: mix.length, mix: mix, in: left)
                return false
            }
            giveUpMix(because: standby.isPrepared ? "moved past its start" : "not ready in time")
        }
        let loaded = standby.item.status == .readyToPlay && standby.item.isPlaybackLikelyToKeepUp
        switch CrossfadeRules.step(left: length - elapsedSeconds, length: PlaybackSettings.crossfadeLength, loaded: loaded) {
        case .wait:
            return true
        case .giveUp:
            dropStandby(because: loaded ? "moved away from the end" : "the next song didn't load in time")
            return false
        case let .fade(seconds):
            startCrossfade(over: seconds)
            return false
        }
    }

    private func dropStandby(because reason: String?) {
        guard let dropped = standby else { return }
        standbyTask?.cancel()
        standbyTask = nil
        standby = nil
        dropped.player.removeAllItems()
        if let reason { metrics.recordQueueEvent("Crossfade: not now (\(reason))") }
    }

    /// The second player becomes `player` and starts; the old one only fades out from here. Everything
    /// else (lock screen, history, retries, the next song) goes on with `player` as always.
    /// With a `mix` it starts `wait` seconds from now, on the beat (0.47.0).
    private func startCrossfade(over seconds: Double, mix: DJRules.Mix? = nil, in wait: Double = 0) {
        guard let new = standby, let oldItem = player.currentItem,
              let oldID = itemEntry[ObjectIdentifier(oldItem)], let index = index(of: oldID) else {
            dropStandby(because: "no current song")
            return
        }
        standby = nil
        standbyTask = nil
        let old = player
        let oldVideoID = queue[index].videoID
        recordLink(oldItem, entryID: oldID, outcome: "ended (crossfade)", failed: false)
        // The old song's end or failure must not move the queue any more, and nothing follows it there.
        for item in old.items() {
            unregister(item)
            if item !== oldItem { old.remove(item) }
        }
        old.actionAtItemEnd = .pause
        queue[index].status = .played
        watchdog?.cancel()
        previousEnded = nil
        tail = (old, oldVideoID, 1, evenLevel?.entryID == oldID ? evenLevel?.level ?? 1 : 1)
        fadeInLevel = 0
        // Without the DJ a fade changes the song on screen at its start, as ever.
        if isDJOn {
            mixing = Mixing(entry: queue[index], duration: currentDuration, length: mix?.length ?? seconds)
            nowPlayingCenter?.prepare(self.index(of: new.entryID).flatMap { queue[$0].song?.artworkURL })
        }

        // Before play(): the player's first events must find the new song in place.
        player = new.player
        entryStream[new.entryID] = new.stream
        register(new.item, for: new.entryID)
        observePlayer(initial: false)
        currentItemChanged(new.item)
        applyVolume()
        let place = isInBackground ? "in the background" : "app open"
        if let mix {
            if BeatStart.start(player, at: mix.newStart, rate: mix.rate, when: oldItem, reaches: mix.start) {
                metrics.recordQueueEvent(String(format: "DJ %@ -> %@: %@, %@", oldVideoID, lastVideoID ?? "?", mix.summary, place))
                follow(mix, from: ContinuousClock.now + .seconds(wait), old: oldItem, new: new.item)
                return
            }
            metrics.recordQueueEvent("DJ: no mix (the playing song has no clock)")
            player.automaticallyWaitsToMinimizeStalling = true
        }
        player.play()
        metrics.recordQueueEvent(String(format: "Crossfade %@ -> %@: started, %.1f s, %@", oldVideoID, lastVideoID ?? "?", seconds, place))

        let started = ContinuousClock.now
        tailTask = Task { [weak self] in
            var fadeFrom: ContinuousClock.Instant?
            while true {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, self.tail != nil else { return }
                let now = ContinuousClock.now
                let waited = (now - started).milliseconds / 1000
                if fadeFrom == nil {
                    let sounds = self.player.timeControlStatus == .playing
                    guard sounds || waited >= CrossfadeRules.soundWait else { continue }
                    fadeFrom = now
                    self.metrics.recordQueueEvent(String(format: "Crossfade: new song %@ after %.0f ms",
                                                         sounds ? "sounds" : "still silent", waited * 1000))
                }
                guard let from = fadeFrom else { continue }
                // Until the old song's end, also when the new one came late.
                let span = max(seconds - (from - started).milliseconds / 1000, 1)
                let progress = (now - from).milliseconds / 1000 / span
                self.showMixing(progress < 0.5 ? .first : .second)
                let levels = CrossfadeRules.levels(progress)
                self.tail?.level = levels.old
                self.fadeInLevel = levels.new
                self.applyVolume()
                if progress >= 1 {
                    self.metrics.recordQueueEvent(String(format: "Crossfade: done after %.1f s", waited))
                    self.endTail()
                    return
                }
            }
        }
    }

    private func endTail() {
        tailTask?.cancel()
        tailTask = nil
        tail?.player.pause()
        tail?.player.removeAllItems()
        tail = nil
        fadeInLevel = 1
        endMixing()
        // A mix turned these off for the new song's start; the waiting also for its way back to its own speed.
        if player.rate == 0 || player.rate == 1 { player.automaticallyWaitsToMinimizeStalling = true }
        player.currentItem.flatMap { bassFilters.object(forKey: $0) }?.set(decibels: 0)
        applyVolume()
    }

    private func showMixing(_ part: Mixing.Part) {
        guard let mixing, mixing.part != part else { return }
        self.mixing?.part = part
    }

    /// The new song takes over on screen, too.
    private func endMixing() {
        guard mixing != nil else { return }
        mixing = nil
        updateNowPlaying()
    }

    /// The user or iOS did something else: the old song stops at once and the new one is at full volume.
    fileprivate func stopCrossfade() {
        dropStandby(because: nil)
        endRateReturn()
        guard tail != nil else { return }
        metrics.recordQueueEvent("Crossfade: cut short")
        endTail()
    }

    /// The only place that sets the volume: the sleep timer's fade, the crossfade and even volume together.
    fileprivate func applyVolume() {
        let isEven = PlaybackSettings.evenVolume
        player.volume = sleepLevel * fadeInLevel * (isEven ? evenNow : 1)
        if let tail { tail.player.volume = sleepLevel * tail.level * (isEven ? tail.even : 1) }
    }
}

// MARK: - DJ (0.47.0): the part of Crossfade that mixes on the beat

extension Player {
    /// The next song, waiting in the second player.
    fileprivate struct Standby {
        let player: AVQueuePlayer
        let item: AVPlayerItem
        /// What the item was made from.
        let stream: ResolvedStream
        let entryID: UUID
        /// The song it follows.
        let after: UUID
        /// Nil: it fades as without the DJ.
        var mix: DJRules.Mix?
        /// It stands where the mix takes it up.
        var isPrepared = false
    }

    /// Two songs that follow each other, and what the DJ knows about them.
    fileprivate struct DJPair {
        let old: UUID
        let new: UUID
        /// The next song's file on the phone.
        var file: ResolvedStream?
        var music: (old: SongMusic, new: SongMusic)?
    }

    /// The next song has to be loaded this long before the mix, in seconds.
    private static let mixLead: Double = 2
    /// Later than this, the start can't be ordered on the beat any more.
    private static let latestOrder: Double = 0.15

    private var isDJOn: Bool { PlaybackSettings.crossfade && PlaybackSettings.dj }

    /// Every 5 s while playing: once enough of the current song is loaded, the next one comes onto the phone
    /// whole and both are read, long before they meet.
    fileprivate func readPair() {
        guard isDJOn, standby == nil, tail == nil, let current = currentEntry, let item = player.currentItem else { return }
        let target = crossfadeTarget()
        guard target.obstacle == nil, let next = target.next, let stream = entryStream[next.id],
              pair?.old != current.id || pair?.new != next.id, stream.isSaved || isLoadedEnough(item) else { return }
        pairTask?.cancel()
        pair = DJPair(old: current.id, new: next.id)
        let canMix = bassFilters.object(forKey: item) != nil
        pairTask = Task {
            let songs = SavedSongs.shared
            if let line = await songs.save(next.videoID, from: stream.url, userAgent: stream.isDirect ? DirectLink.userAgent : nil) {
                self.metrics.recordQueueEvent(line)
            }
            guard !Task.isCancelled, var file = await self.savedStream(next.videoID), !Task.isCancelled else { return }
            file.loudness = stream.loudness
            self.pair?.file = file
            var old: SongMusicStore.Answer?
            if canMix {
                old = await SongMusicStore.shared.music(of: current.videoID)
                if let note = old?.note { self.metrics.recordQueueEvent(note) }
            }
            guard !Task.isCancelled else { return }
            // Also without a mix now: it is the old one next time.
            let new = await SongMusicStore.shared.music(of: next.videoID)
            if let note = new.note { self.metrics.recordQueueEvent(note) }
            guard !Task.isCancelled else { return }
            let name = "DJ \(current.videoID) -> \(next.videoID)"
            guard canMix else {
                self.metrics.recordQueueEvent("\(name): fades, the first doesn't play from the phone")
                return
            }
            guard let one = old?.music, let other = new.music else {
                self.metrics.recordQueueEvent("\(name): fades, not enough is known")
                return
            }
            self.pair?.music = (one, other)
            let plan = self.currentMix().map { "planned \($0.summary)" } ?? "fades, the bass filter doesn't work"
            self.metrics.recordQueueEvent("\(name): \(plan)")
        }
    }

    /// How the current song goes over into the next; nil: as without the DJ.
    private func currentMix() -> DJRules.Mix? {
        guard isDJOn, let pair, let music = pair.music, pair.old == currentEntry?.id, pair.new == crossfadeTarget().next?.id,
              let item = player.currentItem, bassFilters.object(forKey: item)?.isWorking == true else { return nil }
        return DJRules.mix(from: music.old, to: music.new, limit: PlaybackSettings.crossfadeLength)
    }

    /// Moves volume and bass of both songs until the old one is gone. `from`: when the new one starts.
    private func follow(_ mix: DJRules.Mix, from: ContinuousClock.Instant, old: AVPlayerItem, new: AVPlayerItem) {
        let oldBass = bassFilters.object(forKey: old), newBass = bassFilters.object(forKey: new)
        newBass?.set(decibels: DJRules.levels(0, of: mix).newBass)
        tailTask = Task { [weak self] in
            var isChecked = false
            while true {
                try? await Task.sleep(for: .milliseconds(25))
                guard !Task.isCancelled, let self, self.tail != nil else { return }
                let since = (ContinuousClock.now - from).milliseconds / 1000
                guard since >= 0 else { continue }
                self.showMixing(since < mix.length / 2 ? .first : .second)
                if !isChecked, since >= 0.5 {
                    isChecked = true
                    // The old song's place, on its own clock: how far the new one is from where it should be.
                    let should = mix.newStart + (old.currentTime().seconds - mix.start) * mix.rate
                    self.metrics.recordQueueEvent(String(format: "DJ: %.0f ms beside the beat, bass filters %@",
                                                         (new.currentTime().seconds - should) * 1000,
                                                         oldBass?.isWorking == true && newBass?.isWorking == true ? "work" : "don't work"))
                }
                let levels = DJRules.levels(since / mix.length, of: mix)
                self.tail?.level = Float(levels.old)
                self.fadeInLevel = Float(levels.new)
                oldBass?.set(decibels: levels.oldBass)
                newBass?.set(decibels: levels.newBass)
                self.applyVolume()
                if since >= mix.length {
                    self.metrics.recordQueueEvent("DJ: done")
                    self.endTail()
                    self.returnRate(after: mix, of: new)
                    return
                }
            }
        }
    }

    /// Back to the song's own speed, too slowly to hear.
    private func returnRate(after mix: DJRules.Mix, of item: AVPlayerItem) {
        guard mix.rate != 1 else { return }
        rateTask?.cancel()
        let from = ContinuousClock.now
        rateTask = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                let rate = DJRules.rate(of: mix, after: (ContinuousClock.now - from).milliseconds / 1000)
                guard rate != 1, self.player.currentItem === item else {
                    self.endRateReturn()
                    return
                }
                // Paused: the next play() is at its own speed.
                guard self.player.rate != 0 else { return }
                self.player.rate = Float(rate)
            }
        }
    }

    private func endRateReturn() {
        rateTask?.cancel()
        rateTask = nil
        if player.rate != 0, player.rate != 1 { player.rate = 1 }
        player.automaticallyWaitsToMinimizeStalling = true
    }
}

// MARK: - Even volume (0.44.0)

extension Player {
    /// The switch in Settings: heard at once.
    func evenVolumeChanged() {
        applyVolume()
    }

    private func songLevel(of entry: QueueEntry) -> Float {
        EvenVolume.level(loudness: entryStream[entry.id]?.loudness ?? loudness[entry.videoID])
    }

    /// A song starts, or goes on with another link (then its level stays).
    private func setEvenLevel(for entry: QueueEntry, atOnce: Bool = false) {
        if let known = entryStream[entry.id]?.loudness { loudness.set(known, for: entry.videoID) }
        if evenLevel?.entryID != entry.id {
            let value = loudness[entry.videoID]
            let level = songLevel(of: entry)
            evenLevel = (entry.id, level)
            metrics.recordQueueEvent("Loudness \(entry.videoID): "
                + (value.map { String(format: "%+.1f dB, volume %.0f %%", $0, level * 100) } ?? "not known"))
        }
        let level = evenLevel?.level ?? 1
        if atOnce || tail != nil || level <= evenNow {
            setEvenNow(level)
        } else {
            evenGlide?.cancel()
            evenGlide = Task { await self.glideEven(to: level, over: EvenVolume.rise) }
        }
    }

    private func setEvenNow(_ level: Float) {
        evenGlide?.cancel()
        evenGlide = nil
        evenNow = level
        applyVolume()
    }

    private func glideEven(to level: Float, over seconds: Double) async {
        let from = evenNow
        let started = ContinuousClock.now
        while !Task.isCancelled {
            let progress = (ContinuousClock.now - started).milliseconds / 1000 / seconds
            evenNow = EvenVolume.glide(from: from, to: level, progress: progress)
            applyVolume()
            if progress >= 1 { return }
            try? await Task.sleep(for: .milliseconds(15))
        }
    }

    private func watchEvenEnd(of item: AVPlayerItem) {
        if let old = evenEnd { old.player.removeTimeObserver(old.token) }
        evenEnd = nil
        let end = item.forwardPlaybackEndTime.seconds
        guard end.isFinite, end > EvenVolume.lead else { return }
        let time = CMTime(seconds: end - EvenVolume.lead, preferredTimescale: 1000)
        let id = ObjectIdentifier(item)
        let token = player.addBoundaryTimeObserver(forTimes: [NSValue(time: time)], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.lowerForNext(after: id) }
        }
        evenEnd = (player, token)
    }

    /// Just before a song's end: down to the next song's level, if that one is turned down more.
    private func lowerForNext(after id: ObjectIdentifier) {
        guard let item = player.currentItem, ObjectIdentifier(item) == id, player.actionAtItemEnd == .advance,
              let following = player.items().dropFirst().first, let nextID = itemEntry[ObjectIdentifier(following)],
              let next = index(of: nextID) else { return }
        let level = songLevel(of: queue[next])
        guard level < evenNow else { return }
        evenGlide?.cancel()
        evenGlide = Task {
            await self.glideEven(to: level, over: EvenVolume.fall)
            // Still the same song: someone went back in it, or the next one was taken away.
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let own = self.evenLevel?.level else { return }
            await self.glideEven(to: own, over: EvenVolume.rise)
        }
    }

    /// A saved song without a value gets it for its next play, once it has been listened to for a while.
    private func askLoudness(_ videoID: String, while item: AVPlayerItem) {
        guard PlaybackSettings.evenVolume, loudness[videoID] == nil else { return }
        saveWait = Task {
            try? await Task.sleep(for: .seconds(SavedSongRules.listenedFor))
            guard !Task.isCancelled, self.player.currentItem === item, !OfflineMode.shared.isOn, !self.backoff.isActive(),
                  self.loudness.shouldAsk(videoID) else { return }
            let directLinks = self.directLinks
            Task {
                guard let value = await directLinks.loudness(of: videoID) else { return }
                self.loudness.set(value, for: videoID)
                self.metrics.recordQueueEvent(String(format: "Loudness %@: %+.1f dB, from its next play", videoID, value))
            }
        }
    }
}
