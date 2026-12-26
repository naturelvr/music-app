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
    /// Stable English name ("Liked Songs", "Recent searches", "Recently played", "Debug").
    /// For the debug log.
    var name: String

    static let likedSongs = "Liked Songs"
    static let recentSearches = "Recent searches"
    /// Search's results (0.34.1).
    static let search = "Search"
    static let recentlyPlayed = "Recently played"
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

    var state: State = .idle {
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
    var queue: [QueueEntry] = []
    var currentIndex: Int? {
        didSet { currentChanged() }
    }
    var context: QueueContext?
    var shuffle = false
    var repeatMode: RepeatMode = .off
    /// Debug screen: "Queue: …" and "Autoplay: …".
    var queueDebugLine = "Queue: empty"
    var autoplayDebugLine = "Autoplay: 0 ready, 0 urls prepared"
    var savedDebugLine = "Saved songs: not counted yet"
    var aheadDebugLine = "Links on screen: none yet"
    /// The current song's stream.
    var stream: ResolvedStream?
    /// The current song's real length in seconds, if known.
    var currentDuration: Double?
    /// The last failure's full text with its time, for the debug screen.
    var lastErrorText: String?
    /// Why the current song failed (while `state` is failed).
    var failure: PlaybackProblem = .other
    /// A song has been loading for longer than `loadingSignDelay` (0.26.0): time to show it. Songs
    /// that are ready never show the sign.
    var showsLoading = false
    @ObservationIgnored var loadingSignTask: Task<Void, Never>?
    static let loadingSignDelay: Duration = .milliseconds(400)
    /// Whether Retry works right now.
    var canRetry = true
    /// When Retry becomes available (end of a bot-check back-off).
    var retryAvailableAt: Date?
    /// Offline: the song starts by itself once the network is back.
    var waitsForNetwork = false

    /// Another of the person's devices plays the queue (0.59.0): this is what it does, and `state` is paused.
    var away: AwayPlay?
    @ObservationIgnored var devices: Devices?
    /// The song that plays elsewhere, loaded here without a sound.
    @ObservationIgnored var loaded: Loaded?
    @ObservationIgnored var loadedTask: Task<Void, Never>?

    /// What the screens show.
    var shownState: State {
        guard let away else { return state }
        if away.problem != nil { return .failed }
        return !away.isPlaying ? .paused : away.isLoading ? .buffering : .playing
    }

    /// Why nothing plays, in plain terms; nil while all is well.
    var problem: PlaybackProblem? {
        if let away { return away.problem.map(PlaybackProblem.elsewhere) }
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

    var mixing: Mixing?

    /// The song that is shown: player, mini player, lock screen, lists.
    var shownEntry: QueueEntry? { mixing?.entry ?? currentEntry }
    var shownSong: Song? { shownEntry?.song }
    var shownDuration: Double? { if let mixing { mixing.duration } else { currentDuration } }
    /// The song whose cover fills the player.
    var coverEntry: QueueEntry? { mixing?.part == .second ? currentEntry : shownEntry }
    /// It plays, or the old song of a mix does.
    var isSounding: Bool { shownState == .playing || mixing != nil }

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
    var upcoming: ArraySlice<QueueEntry> {
        guard let current = currentIndex, current + 1 < queue.count else { return [] }
        return queue[(current + 1)...]
    }

    static let resolveTimeout: Double = 20
    /// The direct way, its setup and a second try included; after this `resolver` takes over.
    static let directTimeout: Double = 6
    static let bufferTimeout: Double = 15
    static let loadRestDelay: Duration = .seconds(10)
    static let prepareRetryDelay: Duration = .seconds(15)
    static let networkRetryDelays: [Duration] = [.seconds(5), .seconds(15), .seconds(30), .seconds(60)]
    static let maxNetworkAttempts = 6
    /// Minimum time between an extraction failure and the next extraction.
    static let failureSpacing: Duration = .seconds(3)
    static let maxSkipsInARow = 3
    /// Stream URLs are reused until this long before they expire.
    static let cacheMargin: TimeInterval = 10 * 60

    enum FailureKind { case network, botCheck, backingOff, permanent, other }
    enum StopReason { case botCheck, skipLimit(String) }

    @ObservationIgnored let resolver: any StreamResolver
    /// Tried before `resolver`: much faster, but not for every song (0.29.0).
    @ObservationIgnored let directLinks = DirectLinkSource()
    /// Songs whose direct link failed: `resolver` gets their links for the rest of the session.
    @ObservationIgnored var needsFullExtraction: Set<String> = []
    /// Tells `directLinks` about a failure; the next request waits for it, so it gets a new visitor ID.
    @ObservationIgnored var directFailure: Task<Void, Never>?
    /// Songs whose first direct link failed. They get one more before `needsFullExtraction`.
    @ObservationIgnored var directRetried: Set<String> = []
    /// Links per queue entry that never sent a byte.
    @ObservationIgnored var silentLinks: [UUID: Int] = [:]
    @ObservationIgnored var loadRest: Task<Void, Never>?
    /// Links for songs on screen (0.33.0): what is wanted, what is being fetched, what didn't work.
    @ObservationIgnored var aheadWanted: [LinksAheadRules.Row] = []
    @ObservationIgnored var aheadTask: Task<Void, Never>?
    /// Requests since the list last came to a stop.
    @ObservationIgnored var aheadAsked = 0
    @ObservationIgnored var aheadRunning: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var aheadFailed: Set<String> = []
    @ObservationIgnored var aheadAllowance = LinksAheadAllowance()
    @ObservationIgnored var aheadFetched = 0
    /// Waits until the current song has been listened to long enough to keep it.
    @ObservationIgnored var saveWait: Task<Void, Never>?
    @ObservationIgnored let metrics: Metrics
    /// Replaced only when iOS resets its audio system.
    @ObservationIgnored var player = Player.makePlayer()
    @ObservationIgnored private var playerObservers: Set<AnyCancellable> = []
    @ObservationIgnored var itemObservers: [ObjectIdentifier: Set<AnyCancellable>] = [:]
    /// Which queue entry each AVPlayerItem belongs to.
    @ObservationIgnored var itemEntry: [ObjectIdentifier: UUID] = [:]
    @ObservationIgnored var entryStream: [UUID: ResolvedStream] = [:]
    @ObservationIgnored var entryDuration: [UUID: (seconds: Double, source: String)] = [:]
    @ObservationIgnored var streamCache: [String: ResolvedStream] = [:]
    @ObservationIgnored var loadTask: Task<Void, Never>?
    @ObservationIgnored var prepareTask: Task<Void, Never>?
    @ObservationIgnored var watchdog: Task<Void, Never>?
    @ObservationIgnored var prepareAttempts: [UUID: Int] = [:]
    @ObservationIgnored var networkAttempts: [UUID: Int] = [:]
    @ObservationIgnored var playbackRetries: [UUID: Int] = [:]
    /// Where to continue a song that is resolved again after failing mid-way.
    @ObservationIgnored var resumeAt: [UUID: CMTime] = [:]
    /// Where the current song was told to continue, until it makes sound: a failed item may still report 0.
    @ObservationIgnored var continueAt: (entryID: UUID, position: CMTime)?
    /// Links already written to the "Links per song" log ("entry|url"), so each is logged once.
    @ObservationIgnored var linksRecorded: Set<String> = []
    @ObservationIgnored var skipsInARow = 0
    /// The entry the user tapped; its failures are shown instead of skipped.
    @ObservationIgnored var userStartedEntry: UUID?
    /// The entry Play, Shuffle or Next started: no particular song was tapped.
    @ObservationIgnored var buttonStartedEntry: UUID?
    /// Without internet: looks whether the current song can go on.
    @ObservationIgnored var offlineCheck: Task<Void, Never>?
    /// A saved song needs less than this to make sound.
    static let offlineCheckDelay: Duration = .seconds(2)
    /// The current song ended before the next one was ready: start it as soon as it is.
    @ObservationIgnored var startNextWhenReady = false
    /// Prepare the next song once the current one makes sound.
    @ObservationIgnored var needsPrepareNext = false
    /// Stop when the current song ends instead of moving on.
    @ObservationIgnored var stopAfterCurrent: StopReason?
    @ObservationIgnored var backoff = BotCheckBackoff.load()
    @ObservationIgnored var bypassBackoffOnce = false
    @ObservationIgnored var lastExtractionFailure: ContinuousClock.Instant?
    @ObservationIgnored var isInBackground = false
    @ObservationIgnored var nowPlayingCenter: NowPlaying?
    /// Home's play history: a song is recorded when it makes its first sound.
    @ObservationIgnored var history: PlayHistory?
    /// The queue entry last recorded, so a resume on a fresh link doesn't count twice.
    @ObservationIgnored var historyRecordedEntry: UUID?
    /// The play log's current play (0.23.0) and the seconds heard so far; `heardSince` while it plays.
    @ObservationIgnored var loggedPlay: LoggedPlay?
    @ObservationIgnored var heardSince: ContinuousClock.Instant?
    @ObservationIgnored private var sessionObservers: Set<AnyCancellable> = []
    /// Where and when each video's current link was resolved (links can be tied to the IP).
    @ObservationIgnored var linkOrigin: [String: (at: Date, network: String)] = [:]
    /// Entries whose link must be replaced on the next resume, with the reason.
    @ObservationIgnored var staleLinks: [UUID: String] = [:]
    @ObservationIgnored var pausedSince: Date?
    /// Paused by the user (app, lock screen) or by a removed headphone, not by an interruption.
    @ObservationIgnored var pausedOnPurpose = false
    /// An interruption began while playing: resume if iOS says so when it ends.
    @ObservationIgnored var resumeAfterInterruption = false
    /// Keeps the app running while a resume from the lock screen gets a new link.
    @ObservationIgnored var resumeTaskID: UIBackgroundTaskIdentifier = .invalid

    // Queue order and history
    /// Entry IDs in the order without shuffle.
    @ObservationIgnored var originalOrder: [UUID] = []
    /// Entries that were current before, oldest first (Previous in shuffle mode).
    @ObservationIgnored var playedHistory: [UUID] = []
    @ObservationIgnored var lastCurrentID: UUID?
    /// The next current change is a step back: don't add the old song to the history.
    @ObservationIgnored var goingBack = false
    /// Loading from queue.json: no saving, no history.
    @ObservationIgnored var restoring = false
    /// Position of the restored song until it is loaded again (shown while paused after launch).
    @ObservationIgnored var restoredPosition: Double?

    // Autoplay
    @ObservationIgnored let radio: any SongRadio
    @ObservationIgnored var radioSeed: String?
    @ObservationIgnored var radioStarted = false
    /// The queue came from another device: its similar songs go on from the same song, asked for here when they are needed.
    @ObservationIgnored var radioIsAdopted = false
    @ObservationIgnored var radioContinuation: String?
    /// The song whose radio it is: the seed, or its song if the seed is a music video (0.50.0).
    @ObservationIgnored var radioSource: String?
    /// Songs chosen but not in the queue: autoplay was switched off, or the list repeats.
    @ObservationIgnored var radioBuffer: [Song] = []
    /// What the radios asked so far still have (0.50.0); the first song's radio is the first.
    @ObservationIgnored var radioPools: [[Song]] = []
    /// Songs whose radio was asked for in this queue.
    @ObservationIgnored var radioAsked: Set<String> = []
    /// The person's taste (0.50.0); set by `AppModel`.
    @ObservationIgnored var taste: AutoplayTaste?
    /// Heard to the end in this queue, newest first: their radios bring more like them.
    @ObservationIgnored var finishedSongs: [Song] = []
    @ObservationIgnored var artistSkips = ArtistSkips()
    @ObservationIgnored var radioTask: Task<Void, Never>?
    @ObservationIgnored var radioGeneration = UUID()
    /// The first radio request failed: try once more when the seed song is half played.
    @ObservationIgnored var radioRetryPending = false
    @ObservationIgnored var radioRetryUsed = false
    @ObservationIgnored var radioFailure: String?
    /// Songs taken out with Clear: autoplay doesn't bring them back in this queue (0.36.0).
    @ObservationIgnored var radioDismissed: Set<String> = []
    /// Times in a row that nothing new was found.
    @ObservationIgnored var radioEmptyRounds = 0
    /// The setting as last seen (Settings and the queue's button write it).
    @ObservationIgnored var autoplayWasOn = PlaybackSettings.autoplay

    // Links ahead, one extraction at a time
    @ObservationIgnored var prefetchTask: Task<Void, Never>?
    @ObservationIgnored var prefetchAgain = false
    @ObservationIgnored var prefetchFailed: Set<String> = []
    @ObservationIgnored var extractionBusy = false
    @ObservationIgnored var extractionWaiters: [CheckedContinuation<Void, Never>] = []

    // Saving
    @ObservationIgnored let store = QueueStore()
    /// Whose the restored queue is (0.59.0).
    @ObservationIgnored var keptStart: QueueStart?
    @ObservationIgnored var saveTask: Task<Void, Never>?
    @ObservationIgnored private var timeObserver: (player: AVQueuePlayer, token: Any)?

    // Sleep timer (0.14.0), in memory only
    /// The chosen option; nil = off.
    var sleepChoice: SleepChoice?
    /// When a timed sleep timer runs out (nil for off and End of track).
    var sleepEndsAt: Date?
    @ObservationIgnored var sleepTask: Task<Void, Never>?
    @ObservationIgnored var fadeTask: Task<Void, Never>?
    /// The sleep timer's part of the volume (1 = full).
    @ObservationIgnored var sleepLevel: Float = 1

    // Crossfade (0.37.0)
    /// The next song, loading in a second player shortly before the fade. Its item isn't registered
    /// yet: if it fails, the copy queued in `player` follows as without a fade.
    @ObservationIgnored var standby: Standby?
    @ObservationIgnored var standbyTask: Task<Void, Never>?
    /// The old song while it fades out. `player` is already the new song's.
    @ObservationIgnored var tail: (player: AVQueuePlayer, videoID: String, level: Float, even: Float)?
    @ObservationIgnored var tailTask: Task<Void, Never>?
    /// The crossfade's part of the volume of `player`.
    @ObservationIgnored var fadeInLevel: Float = 1
    // DJ (0.47.0)
    @ObservationIgnored var pair: DJPair?
    @ObservationIgnored var pairTask: Task<Void, Never>?
    /// The new song goes back to its own speed after a mix.
    @ObservationIgnored var rateTask: Task<Void, Never>?
    /// The bass filters of the items that play from a file, for as long as the items live.
    @ObservationIgnored let bassFilters = NSMapTable<AVPlayerItem, BassFilter>.weakToStrongObjects()
    // Even volume (0.44.0)
    @ObservationIgnored var loudness = SongLoudness()
    /// The current song's part of the volume. Set when it starts and never changed in the middle of it.
    @ObservationIgnored var evenLevel: (entryID: UUID, level: Float)?
    /// What the player has now: the same, except around a song change.
    @ObservationIgnored var evenNow: Float = 1
    @ObservationIgnored var evenGlide: Task<Void, Never>?
    @ObservationIgnored var evenEnd: (player: AVQueuePlayer, token: Any)?

    /// The song and reason last logged for "No crossfade".
    @ObservationIgnored var crossfadeNote: String?

    /// Why nothing is loaded while paused (the sleep timer stopped before the next song), for the resume log.
    @ObservationIgnored var unloadedReason: String?

    // Debug
    @ObservationIgnored var pendingTiming: (tap: ContinuousClock.Instant, resolved: ContinuousClock.Instant, attempts: Int)?
    /// The user's tap that started the current song, kept across failed attempts and retries.
    @ObservationIgnored var tapStart: (entryID: UUID, at: ContinuousClock.Instant, attempts: Int)?
    @ObservationIgnored var trace: BufferTrace?
    @ObservationIgnored var soundStartedAt: ContinuousClock.Instant?
    @ObservationIgnored var previousEnded: (at: ContinuousClock.Instant, videoID: String, nextWasReady: Bool)?

    static let backgroundMarkerKey = "playingInBackgroundSince"
    /// Updated on every state change while playing in the background: roughly when the session was last alive.
    static let lastSeenKey = "lastSeenPlayingInBackground"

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
                guard let self, self.away == nil, self.hasNext || self.mixing != nil else { return false }
                self.next()
                return true
            },
            previous: { [weak self] in
                guard let self, self.away == nil, self.currentIndex != nil else { return false }
                self.previous()
                return true
            },
            seek: { [weak self] seconds in
                guard let self, self.away == nil else { return false }
                return self.seek(to: seconds)
            },
            log: { [weak self] line in self?.metrics.recordQueueEvent(line) }
        ))

        observePlayer()
        observeSession()
        restore()
        OfflineMode.shared.onChange = { [weak self] in self?.internetChanged() }
    }

    /// `initial`: also report the player's state as it is now. Not for a crossfade, which puts the new
    /// song in place itself: a late "paused" from before its start would stop it.
    func observePlayer(initial: Bool = true) {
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
}
