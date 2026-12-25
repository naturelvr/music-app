import Foundation
import Observation
import UIKit

/// Import from Spotify, Apple Music and YouTube Music (0.49.0): reads links and files, finds the songs on
/// YouTube Music, and adds them when the person says so. An import that isn't finished is saved and goes on
/// the next time Vela is open.
@MainActor
@Observable
final class ImportModel {
    /// Why nothing is being found right now.
    enum Waiting: Equatable {
        case offline
        /// YouTube answers with errors: later again.
        case refused
    }

    /// A file that was opened, and what of it comes along.
    struct OpenFile: Equatable {
        let id = UUID()
        let contents: ImportFileContents
        /// Places in `contents.playlists`.
        var chosen: Set<Int>
        var likedToo = true
        var playsToo = true

        init(_ contents: ImportFileContents) {
            self.contents = contents
            chosen = Set(contents.playlists.indices)
        }

        var isNothingChosen: Bool {
            chosen.isEmpty && !(likedToo && contents.liked != nil) && !(playsToo && !contents.plays.isEmpty)
        }
    }

    /// Imports that aren't finished, oldest first: one after the other.
    private(set) var jobs: [ImportJob] = []
    private(set) var waiting: Waiting?
    /// The file on the "In your file" page.
    var file: OpenFile?

    /// The plays from other services.
    let history = ImportedHistoryStore()

    @ObservationIgnored private let playlists: Playlists
    @ObservationIgnored private let likes: LikedSongs
    @ObservationIgnored private let metrics: Metrics
    @ObservationIgnored private let jobsFile = SafeFile<[ImportJob]>(folder: .applicationSupportDirectory, name: "imports")
    /// Plays that are added together with the songs, by import.
    @ObservationIgnored private let playsFile = SafeFile<[String: ImportedPlays]>(folder: .applicationSupportDirectory, name: "import-plays")
    @ObservationIgnored private var waitingPlays: [String: ImportedPlays] = [:]
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    /// Songs being looked up now.
    @ObservationIgnored private var running: Set<Int> = []
    /// Answers since the start, and how often each song failed (with the answers there were then).
    @ObservationIgnored private var answered = 0
    @ObservationIgnored private var failures: [Int: (count: Int, answeredBefore: Int)] = [:]
    @ObservationIgnored private var refusals = 0
    /// YouTube refused once: from then on one search after the other, until Vela is opened again.
    @ObservationIgnored private var isSlow = false
    @ObservationIgnored private var pausedUntil = ContinuousClock.now
    @ObservationIgnored private var nextSearch = ContinuousClock.now
    /// For "About 5 minutes left".
    @ObservationIgnored private var pace: (since: ContinuousClock.Instant, done: Int)?

    /// Searches at the same time.
    private static let searches = 4
    /// Between two searches, so that YouTube doesn't take a long list for a robot: that would also stop the music.
    private static let gap = Duration.milliseconds(200)
    private static let slowGap = Duration.seconds(1)
    private static let videosAtOnce = 100
    private static let pauses: [Duration] = [.seconds(5), .seconds(15), .seconds(45), .seconds(60)]
    private static let saveEvery: TimeInterval = 20

    init(playlists: Playlists, likes: LikedSongs, metrics: Metrics) {
        self.playlists = playlists
        self.likes = likes
        self.metrics = metrics
    }

    func job(_ id: UUID) -> ImportJob? { jobs.first { $0.id == id } }

    /// Those that are running, or wait for the person.
    var unfinished: [ImportJob] { jobs.filter { !$0.isFinished } }

    /// Services whose file was read with a person's real one. The others say "Beta".
    static let testedFiles: Set<ImportService> = []

    /// The one that is finding songs.
    var current: ImportJob? { jobs.first { $0.stage == .finding } }

    /// "About 5 minutes left"; nil: too early to say, or it waits.
    func minutesLeft(_ job: ImportJob) -> Int? {
        guard waiting == nil, current?.id == job.id, let pace else { return nil }
        return ImportJob.minutesLeft(done: job.done - pace.done, of: job.songs.count - pace.done,
                                     after: (ContinuousClock.now - pace.since).milliseconds / 1000)
    }

    // MARK: Opening and closing Vela

    /// Vela came to the front: goes on where it stopped.
    func appBecameActive() {
        endBackgroundTask()
        pausedUntil = .now
        pace = nil
        guard !isLoaded else { return goOn() }
        // Opening Vela comes first.
        Task {
            try? await Task.sleep(for: .seconds(1))
            if !self.isLoaded { self.load() }
            self.goOn()
        }
    }

    /// iOS gives an app that was left about half a minute (longer while music plays).
    func appMovedToBackground() {
        save()
        guard work != nil, backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Import") { [weak self] in
            self?.save()
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func load() {
        let saved = jobsFile.load()
        guard !jobsFile.isWaiting else { return }
        isLoaded = true
        // What was started before the file could be read stays.
        jobs = (saved ?? []).filter { job in !job.isFinished && !jobs.contains { $0.id == job.id } } + jobs
        if (saved ?? []).contains(where: { $0.plays > 0 }) {
            waitingPlays.merge(playsFile.load() ?? [:]) { mine, _ in mine }
            // Vela was closed while they were being added.
            for job in saved ?? [] where job.stage == .added { addPlays(job) }
        }
    }

    private func save() {
        guard isLoaded else { return }
        lastSaved = Date()
        jobsFile.save(jobs)
    }

    // MARK: Starting

    /// Reads the playlist behind a link and starts finding its songs. Returns the import's id.
    func start(link text: String) async throws(ImportRequests.Problem) -> UUID {
        let found = try await ImportRequests.playlist(text)
        // The same link again: its import is still open.
        if let open = unfinished.first(where: { $0.isFromLink(of: found.service, found.playlist) }) { return open.id }
        var job = ImportJob(service: found.service, isFromFile: false, playlists: [found.playlist])
        job.isCut = found.playlist.isCut
        job.total = found.playlist.total
        job.goneSongs = found.goneSongs
        for place in job.songs.indices {
            guard let candidate = job.songs[place].videoID.flatMap({ found.known[$0] }) else { continue }
            job.answer(place, with: [ImportChoice(candidate: candidate)])
        }
        metrics.recordQueueEvent("Import: \(found.service.name) link, \(job.songs.count) songs, \(job.done) known")
        begin(job)
        return job.id
    }

    /// Reads the files a person chose. What is in them shows on the "In your file" page.
    func open(_ files: [URL]) async throws {
        file = OpenFile(try await ImportFiles.read(files))
    }

    /// "Continue" under what is in the file.
    func startFile() -> UUID? {
        guard let file, !file.isNothingChosen else { return nil }
        let contents = file.contents
        var job = ImportJob(service: contents.service, isFromFile: true,
                            playlists: file.chosen.sorted().map { contents.playlists[$0] },
                            liked: file.likedToo ? contents.liked : nil)
        if file.playsToo, !contents.plays.isEmpty {
            job.plays = contents.plays.counted
            waitingPlays[job.id.uuidString] = contents.plays
            playsFile.save(waitingPlays)
        }
        metrics.recordQueueEvent("Import: \(contents.service.name) file, \(job.lists.count) lists, \(job.songs.count) songs, \(job.plays) plays")
        begin(job)
        // Its page is still on the screen while the next one comes in.
        Task {
            try? await Task.sleep(for: .seconds(1))
            if self.file?.id == file.id { self.file = nil }
        }
        return job.id
    }

    private func begin(_ job: ImportJob) {
        if !isLoaded { load() }
        jobs.removeAll(where: \.isFinished)
        jobs.append(job)
        save()
        goOn()
    }

    /// Out of the list. What was added stays.
    func remove(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        let wasFinding = jobs[index].stage == .finding
        jobs.remove(at: index)
        if waitingPlays.removeValue(forKey: id.uuidString) != nil { playsFile.save(waitingPlays) }
        save()
        if wasFinding { stop() }
        goOn()
    }

    /// Signed out (0.54.0): the open imports and everything they brought.
    func removeAll() async {
        stop()
        if !isLoaded { load() }
        jobs = []
        waitingPlays = [:]
        playsFile.save(waitingPlays)
        file = nil
        save()
        await history.removeAll()
    }

    // MARK: Finding

    private func goOn() {
        guard work == nil, let job = current else { return }
        running = []
        failures = [:]
        refusals = 0
        work = Task { [weak self] in
            await self?.find(job.id)
            guard !Task.isCancelled, let self else { return }
            self.work = nil
            self.pace = nil
            self.waiting = nil
            self.save()
            self.goOn()
            if self.work == nil { self.endBackgroundTask() }
        }
    }

    private func stop() {
        work?.cancel()
        work = nil
        waiting = nil
        pace = nil
    }

    private func find(_ id: UUID) async {
        await withTaskGroup(of: Void.self) { group in
            for number in 0..<Self.searches {
                group.addTask { [weak self] in await self?.worker(number, of: id) }
            }
        }
    }

    /// Takes one song after the other until all have an answer.
    private func worker(_ number: Int, of id: UUID) async {
        while !Task.isCancelled, self.job(id)?.stage == .finding {
            let left = pausedUntil - .now
            if left > .zero {
                try? await Task.sleep(for: min(left, .seconds(1)))
                continue
            }
            if isSlow, number > 0 { return }
            let turn = max(nextSearch, .now)
            nextSearch = turn + (isSlow ? Self.slowGap : Self.gap)
            try? await Task.sleep(until: turn)
            guard !Task.isCancelled, pausedUntil <= .now, let job = self.job(id), job.stage == .finding else { continue }
            guard let place = job.waiting(1, except: running).first else {
                // The last ones are with the other workers, which may give them back.
                if running.isEmpty { return }
                try? await Task.sleep(for: .milliseconds(300))
                continue
            }
            if pace == nil { pace = (since: .now, done: job.done) }
            if job.songs[place].videoID != nil, job.songs[place].title.isEmpty {
                await findVideos(job)
            } else {
                await findSong(job.songs[place], at: place, of: id)
            }
        }
    }

    private func findSong(_ song: ImportSong, at place: Int, of id: UUID) async {
        running.insert(place)
        defer { running.remove(place) }
        var song = song
        do {
            if song.seconds == nil, let page = song.spotifyID {
                if let known = await ImportRequests.spotifySong(page) {
                    song.seconds = known.seconds
                    song.isExplicit = known.isExplicit
                    change(id) { $0.correct(place, seconds: known.seconds, isExplicit: known.isExplicit) }
                }
            }
            let choices = try await ImportRequests.find(song)
            guard !Task.isCancelled else { return }
            change(id) { $0.answer(place, with: choices) }
            worked()
        } catch {
            await failed(error, places: [place], of: id)
        }
    }

    /// YouTube's files name only the videos: 100 at a time.
    private func findVideos(_ job: ImportJob) async {
        let places = job.waiting(.max, except: running).filter { job.songs[$0].videoID != nil && job.songs[$0].title.isEmpty }
            .prefix(Self.videosAtOnce)
        running.formUnion(places)
        defer { running.subtract(places) }
        do {
            let found = try await ImportRequests.songs(places.compactMap { job.songs[$0].videoID })
            guard !Task.isCancelled else { return }
            change(job.id) { job in
                for place in places {
                    let candidate = job.songs[place].videoID.flatMap { found[$0] }
                    if let candidate { job.name(place, title: candidate.title, artist: candidate.artist) }
                    // Without a name there is nothing to look for.
                    job.answer(place, with: candidate.map { [ImportChoice(candidate: $0)] } ?? [])
                }
            }
            worked()
        } catch {
            await failed(error, places: Array(places), of: job.id)
        }
    }

    private func change(_ id: UUID, _ change: (inout ImportJob) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
        if Date().timeIntervalSince(lastSaved) > Self.saveEvery { save() }
    }

    private func worked() {
        answered += 1
        refusals = 0
        if waiting != nil { waiting = nil }
    }

    private func failed(_ error: any Error, places: [Int], of id: UUID) async {
        guard !Task.isCancelled, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
        pace = nil
        switch error as? SearchError {
        case .offline:
            waiting = .offline
            await Connectivity.waitUntilOnline()
            if waiting == .offline { waiting = nil }
        case .refused:
            // One pause for all, however many searches it hit.
            guard pausedUntil <= .now else { return }
            pausedUntil = .now + Self.pauses[min(refusals, Self.pauses.count - 1)]
            refusals += 1
            isSlow = true
            // The first pause is short: nothing to say yet.
            if refusals > 1 { waiting = .refused }
            metrics.recordQueueEvent("Import: YouTube refused, pause \(refusals): \(BrowseFailure.detail(error))")
        case .http, nil:
            // This song's answer can't be read. While others can, it is the song: after three times it counts as not found.
            for place in places {
                var failure = failures[place] ?? (count: 0, answeredBefore: answered)
                failure.count += 1
                failures[place] = failure
                if failure.count >= 3, answered > failure.answeredBefore || failure.count >= 8 {
                    metrics.recordQueueEvent("Import: no answer for song \(place): \(BrowseFailure.detail(error))")
                    change(id) { $0.answer(place, with: []) }
                }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    // MARK: Adding

    func pick(_ videoID: String?, at place: Int, of id: UUID) {
        change(id) { $0.pick(videoID, at: place) }
        // The rest is already in the library.
        if videoID != nil, job(id)?.stage == .added { addSongs(id) }
        save()
    }

    /// "Add 81 songs". Only adds what is missing.
    func add(_ id: UUID) {
        guard let job = self.job(id), job.stage == .ready else { return }
        addSongs(id)
        change(id) { $0.stage = .added }
        save()
        addPlays(job)
    }

    private func addPlays(_ job: ImportJob) {
        guard let plays = waitingPlays[job.id.uuidString] else { return }
        Task {
            let added = await history.add(plays, from: job.service)
            // Only now: if Vela is closed before, the plays are still there.
            waitingPlays[job.id.uuidString] = nil
            playsFile.save(waitingPlays)
            metrics.recordQueueEvent("Import: \(added) plays added")
        }
    }

    private func addSongs(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        let job = jobs[index]
        let isLater = job.stage == .added
        let lists = job.lists.indices.filter { !job.lists[$0].isLiked }
        let made = playlists.addImported(lists.map { place in
            Playlists.Imported(name: job.lists[place].name, songs: job.songs(for: job.lists[place]).map { $0.song.song },
                               playlistID: job.lists[place].playlistID)
        })
        for (place, playlist) in zip(lists, made.ids) { jobs[index].lists[place].playlistID = playlist }
        var liked = 0
        for list in job.lists where list.isLiked {
            liked += likes.addImported(job.songs(for: list).map { ($0.song.song, $0.addedAt) }, besideOthers: isLater)
        }
        metrics.recordQueueEvent("Import: \(made.songs) songs in playlists, \(liked) liked songs added")
    }
}
