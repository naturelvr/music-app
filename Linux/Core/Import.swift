import Foundation

/// A playlist to add.
struct ImportedList: Sendable {
    var name: String
    /// In the playlist's order.
    var songs: [Song]
    /// It was added before; nil: the playlist with this name, or a new one.
    var playlistID: UUID?
}

/// Import from Spotify, Apple Music and YouTube Music, by the iPhone's rules (`Sources/Import/ImportModel.swift`): reads links and
/// files, finds the songs on YouTube Music, and adds them when the person says so. An import that isn't finished is saved and goes on
/// the next time Vela is open.
@MainActor
final class ImportDesk {
    /// Why nothing is being found right now.
    enum Waiting {
        case offline
        /// YouTube answers with errors: later again.
        case refused
    }

    /// A file that was opened, and what of it comes along.
    private struct OpenFile {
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

    private let host: Host
    private let library: Library
    private let jobsFile, playsFile: URL
    /// Writes one after the other, away from the window.
    private let disk = DispatchQueue(label: "vela.import")

    /// Oldest first: one after the other.
    private var jobs: [ImportJob] = []
    /// Plays that are added together with the songs, by import.
    private var waitingPlays: [String: ImportedPlays] = [:]
    private var file: OpenFile?
    /// The import whose page is open.
    private var shown: UUID?
    /// The list as the window has it: a long one is only sent again when it changed.
    private var told: ImportJob?
    private var waiting: Waiting? { didSet { if waiting != oldValue { tell() } } }
    private var opening: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var linkProblem: [String] = []
    private var fileProblem: [String] = []
    private var telling: Task<Void, Never>?

    private var work: Task<Void, Never>?
    private var lastSaved = Date.distantPast
    /// Songs being looked up now.
    private var running: Set<Int> = []
    /// Answers since the start, and how often each song failed (with the answers there were then).
    private var answered = 0
    private var failures: [Int: (count: Int, answeredBefore: Int)] = [:]
    private var refusals = 0
    /// YouTube refused once: from then on one search after the other, until Vela is opened again.
    private var isSlow = false
    private var pausedUntil = ContinuousClock.now
    private var nextSearch = ContinuousClock.now
    /// For "About 5 minutes left".
    private var pace: (since: ContinuousClock.Instant, done: Int)?

    /// Searches at the same time.
    private static let searches = 4
    /// Between two searches, so that YouTube doesn't take a long list for a robot: that would also stop the music.
    private static let gap = Duration.milliseconds(200)
    private static let slowGap = Duration.seconds(1)
    private static let videosAtOnce = 100
    private static let pauses: [Duration] = [.seconds(5), .seconds(15), .seconds(45), .seconds(60)]
    private static let saveEvery: TimeInterval = 20
    /// The window hears of progress this often.
    private static let tellEvery = Duration.milliseconds(250)

    nonisolated init(host: Host, library: Library, folder: URL) {
        self.host = host
        self.library = library
        jobsFile = folder.appending(path: "imports.json")
        playsFile = folder.appending(path: "import-plays.json")
    }

    private func job(_ id: UUID) -> ImportJob? { jobs.first { $0.id == id } }

    /// The one that is finding songs.
    private var current: ImportJob? { jobs.first { $0.stage == .finding } }

    // MARK: Opening and closing Vela

    /// Someone is signed in: goes on where it stopped.
    func start() {
        let saved = (try? Data(contentsOf: jobsFile)).flatMap { try? JSONDecoder().decode([ImportJob].self, from: $0) } ?? []
        jobs = saved.filter { !$0.isFinished }
        if saved.contains(where: { $0.plays > 0 }) {
            waitingPlays = (try? Data(contentsOf: playsFile)).flatMap { try? JSONDecoder().decode([String: ImportedPlays].self, from: $0) } ?? [:]
            // Vela was closed while they were being added.
            for job in saved where job.stage == .added { addPlays(job) }
        }
        if !jobs.isEmpty { Log.write("import: \(jobs.count) open") }
        goOn()
        tell()
    }

    private func write(_ value: some Encodable & Sendable, to file: URL) {
        disk.async {
            if let data = try? JSONEncoder().encode(value) { Private.write(data, to: file) }
        }
    }

    private func save() {
        lastSaved = .now
        write(jobs, to: jobsFile)
    }

    private func savePlays() { write(waitingPlays, to: playsFile) }

    /// Vela closes. Returns when everything is on the disk.
    func close() {
        if !jobs.isEmpty { save() }
        disk.sync {}
    }

    /// Signed out: the open imports and everything they brought. What was added goes with the library.
    func removeAll() {
        stop()
        opening?.cancel()
        reading?.cancel()
        (opening, reading, file, shown, linkProblem, fileProblem) = (nil, nil, nil, nil, [], [])
        jobs = []
        waitingPlays = [:]
        disk.async { [jobsFile, playsFile] in
            for file in [jobsFile, playsFile] { try? FileManager.default.removeItem(at: file) }
        }
        tell()
    }

    // MARK: What the window asks

    func act(_ action: String, _ first: String, _ second: String) {
        switch action {
        case "link": open(link: first)
        case "leaveLink":
            opening?.cancel()
            (opening, linkProblem) = (nil, [])
        case "files": open(first.split(separator: "\n").compactMap { URL(string: String($0)) }.filter(\.isFileURL))
        case "list": choose(first)
        case "liked": file?.likedToo.toggle()
        case "plays": file?.playsToo.toggle()
        case "startFile": startFile()
        case "job": (shown, told) = (UUID(uuidString: first), nil)
        case "add": add()
        case "pick": if let shown, let place = Int(first) { pick(second.isEmpty ? nil : second, at: place, of: shown) }
        case "remove":
            if let shown { remove(shown) }
            shown = nil
        case "removeHistory": if let service = ImportService(rawValue: first) { library.removeImported(service) }
        default: break
        }
        tellNow()
    }

    private func go(_ page: String, _ id: UUID? = nil) {
        (shown, told) = (id, nil)
        tellNow()
        host.send(["type": "importGo", "page": page])
    }

    // MARK: Starting

    /// Reads the playlist behind a link and starts finding its songs.
    private func open(link: String) {
        guard opening == nil else { return }
        linkProblem = []
        opening = Task {
            do throws(ImportRequests.Problem) {
                let found = try await ImportRequests.playlist(link)
                guard !Task.isCancelled else { return }
                opening = nil
                go("job", start(found))
            } catch {
                guard !Task.isCancelled else { return }
                Log.write("import: the link: \(error)")
                (opening, linkProblem) = (nil, ImportTexts.problem(error))
                tellNow()
            }
        }
    }

    private func start(_ found: ImportRequests.Found) -> UUID {
        // The same link again: its import is still open.
        if let open = jobs.first(where: { !$0.isFinished && $0.isFromLink(of: found.service, found.playlist) }) { return open.id }
        var job = ImportJob(service: found.service, isFromFile: false, playlists: [found.playlist])
        job.isCut = found.playlist.isCut
        job.total = found.playlist.total
        job.goneSongs = found.goneSongs
        for place in job.songs.indices {
            guard let candidate = job.songs[place].videoID.flatMap({ found.known[$0] }) else { continue }
            job.answer(place, with: [ImportChoice(candidate: candidate)])
        }
        Log.write("import: \(found.service.name) link, \(job.songs.count) songs, \(job.done) known")
        begin(job)
        return job.id
    }

    /// Reads the files a person chose.
    private func open(_ files: [URL]) {
        guard reading == nil, !files.isEmpty else { return }
        fileProblem = []
        reading = Task {
            do {
                let contents = try await ImportFiles.read(files)
                guard !Task.isCancelled else { return }
                (reading, file) = (nil, OpenFile(contents))
                go("file")
            } catch {
                guard !Task.isCancelled else { return }
                Log.write("import: the file: \(error)")
                (reading, fileProblem) = (nil, ImportTexts.problem(error as? ImportFileProblem))
                tellNow()
            }
        }
    }

    /// One playlist of the file, by its place, or all of them.
    private func choose(_ list: String) {
        guard let file else { return }
        let all = Set(file.contents.playlists.indices)
        if let place = Int(list) {
            self.file?.chosen.formSymmetricDifference([place])
        } else {
            self.file?.chosen = file.chosen == all ? [] : all
        }
    }

    /// "Continue" under what is in the file.
    private func startFile() {
        guard let file, !file.isNothingChosen else { return }
        let contents = file.contents
        var job = ImportJob(service: contents.service, isFromFile: true, playlists: file.chosen.sorted().map { contents.playlists[$0] },
                            liked: file.likedToo ? contents.liked : nil)
        if file.playsToo, !contents.plays.isEmpty {
            job.plays = contents.plays.counted
            waitingPlays[job.id.uuidString] = contents.plays
            savePlays()
        }
        Log.write("import: \(contents.service.name) file, \(job.lists.count) lists, \(job.songs.count) songs, \(job.plays) plays")
        begin(job)
        go("job", job.id)
        self.file = nil
    }

    private func begin(_ job: ImportJob) {
        jobs.removeAll(where: \.isFinished)
        jobs.append(job)
        save()
        goOn()
    }

    /// Out of the list. What was added stays.
    private func remove(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        let wasFinding = current?.id == id
        jobs.remove(at: index)
        if waitingPlays.removeValue(forKey: id.uuidString) != nil { savePlays() }
        save()
        if wasFinding { stop() }
        goOn()
    }

    // MARK: Finding

    private func goOn() {
        guard work == nil, let job = current else { return }
        running = []
        failures = [:]
        refusals = 0
        work = Task {
            await find(job.id)
            guard !Task.isCancelled else { return }
            work = nil
            pace = nil
            waiting = nil
            save()
            goOn()
            tell()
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
                group.addTask { await self.worker(number, of: id) }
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
            if song.seconds == nil, let page = song.spotifyID, let known = await ImportRequests.spotifySong(page) {
                song.seconds = known.seconds
                song.isExplicit = known.isExplicit
                change(id) { $0.correct(place, seconds: known.seconds, isExplicit: known.isExplicit) }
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
        if Date.now.timeIntervalSince(lastSaved) > Self.saveEvery { save() }
        tell()
    }

    private func worked() {
        answered += 1
        refusals = 0
        waiting = nil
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
            Log.write("import: YouTube refused, pause \(refusals): \(BrowseFailure.detail(error))")
        case .http, nil:
            // This song's answer can't be read. While others can, it is the song: after three times it counts as not found.
            for place in places {
                var failure = failures[place] ?? (count: 0, answeredBefore: answered)
                failure.count += 1
                failures[place] = failure
                if failure.count >= 3, answered > failure.answeredBefore || failure.count >= 8 {
                    Log.write("import: no answer for song \(place): \(BrowseFailure.detail(error))")
                    change(id) { $0.answer(place, with: []) }
                }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    // MARK: Adding

    private func pick(_ videoID: String?, at place: Int, of id: UUID) {
        guard job(id)?.canPick(place) == true else { return }
        change(id) { $0.pick(videoID, at: place) }
        // The rest is already in the library.
        if videoID != nil, job(id)?.stage == .added { addSongs(id) }
        save()
    }

    /// "Add 81 songs". Only adds what is missing.
    private func add() {
        guard library.canChange, let id = shown, let job = job(id), job.stage == .ready else { return }
        addSongs(id)
        // Saved once the songs are in the library.
        change(id) { $0.stage = .added }
        addPlays(job)
    }

    private func addPlays(_ job: ImportJob) {
        guard let plays = waitingPlays[job.id.uuidString] else { return }
        Task {
            await library.add(plays, from: job.service)
            // Only now: if Vela is closed before, the plays are still there.
            waitingPlays[job.id.uuidString] = nil
            savePlays()
        }
    }

    private func addSongs(_ id: UUID) {
        guard let job = job(id) else { return }
        let isLater = job.stage == .added
        let places = job.lists.indices.filter { !job.lists[$0].isLiked }
        let lists = places.map { place in
            ImportedList(name: job.lists[place].name, songs: job.songs(for: job.lists[place]).map(\.song.song), playlistID: job.lists[place].playlistID)
        }
        let liked = job.lists.filter(\.isLiked).flatMap { job.songs(for: $0) }.map { (song: $0.song.song, likedAt: $0.addedAt) }
        Task {
            let ids = await library.add(lists, liked: liked, besideOthers: isLater)
            change(id) { job in
                for (place, playlist) in zip(places, ids) { job.lists[place].playlistID = playlist }
            }
            save()
            Log.write("import: \(lists.count) playlists and \(liked.count) liked songs are in the library")
        }
    }

    // MARK: What the window shows

    /// Not more often than it can be read.
    private func tell() {
        guard telling == nil else { return }
        telling = Task {
            try? await Task.sleep(for: Self.tellEvery)
            guard !Task.isCancelled else { return }
            tellNow()
        }
    }

    func tellNow() {
        telling?.cancel()
        telling = nil
        let open = jobs.filter { !$0.isFinished }
        let imported = library.contents.imported
        let running = current ?? open.first
        host.send(["type": "import", "isOpening": opening != nil, "isReading": reading != nil, "linkProblem": linkProblem, "fileProblem": fileProblem,
                   "jobs": open.map { ["id": $0.id.uuidString, "name": $0.name, "line": ImportTexts.status($0, isCurrent: $0.id == current?.id)] },
                   "status": running.map { ImportTexts.status($0, isCurrent: $0.id == current?.id) } ?? "",
                   "history": ImportService.allCases.compactMap { service in
                       imported[service].map { ["service": service.rawValue, "name": service.name, "line": ImportTexts.plays($0.plays, $0.span)] }
                   },
                   "file": file.map(page) ?? [:]])
        guard let job = shown.flatMap(job), job.stage == .finding || job != told else { return }
        told = job
        host.send(page(job))
    }

    private func page(_ file: OpenFile) -> [String: Any] {
        let contents = file.contents, isSpotify = contents.service == .spotify
        var page: [String: Any] = ["service": contents.service.name, "unread": ImportTexts.unread(contents), "canGoOn": !file.isNothingChosen]
        if !contents.playlists.isEmpty {
            page["lists"] = contents.playlists.enumerated().map { place, list in
                ["name": list.name, "songs": ImportTexts.songs(list.songs.count), "isChosen": file.chosen.contains(place)] as [String: Any]
            }
            page["line"] = ImportTexts.playlists(contents.playlists)
            page["value"] = file.chosen.isEmpty ? "None" : file.chosen.count == contents.playlists.count ? "All"
                : ImportTexts.progress(file.chosen.count, of: contents.playlists.count)
        }
        if let liked = contents.liked {
            let songs = ImportTexts.songs(liked.songs.count)
            page["liked"] = ["title": isSpotify ? "Liked Songs" : "Songs in your library", "line": isSpotify ? songs : songs + ", for Liked Songs",
                             "isOn": file.likedToo] as [String: Any]
        }
        if !contents.plays.isEmpty {
            page["plays"] = ["title": "Listening history", "line": ImportTexts.plays(contents.plays.counted, contents.plays.span),
                             "isOn": file.playsToo] as [String: Any]
        }
        return page
    }

    /// Covers go as they are: the window asks for the right size (`vela_covers`) for the rows it shows. For thousands it takes seconds.
    private func page(_ job: ImportJob) -> [String: Any] {
        var page: [String: Any] = ["type": "importJob", "id": job.id.uuidString, "title": job.name, "service": job.service.rawValue, "isFromFile": job.isFromFile]
        if job.stage == .finding {
            page["isFinding"] = true
            page["sub"] = job.isFromFile ? "Finding songs"
                : job.service.name + ", " + ImportTexts.songs(max(job.total ?? 0, job.songs.count + job.goneSongs))
            page["done"] = ImportTexts.progress(job.done, of: job.songs.count)
            page["part"] = Double(job.done) / Double(max(job.songs.count, 1))
            page["foot"] = ImportTexts.finding(waiting, minutesLeft: job.isFromFile ? minutesLeft(job) : nil)
            page["rows"] = job.isFromFile ? label("Playlists", lists(job)) : label("Found", job.found.map { row(job, $0, isTicked: true) })
            return page
        }
        let isAdded = job.stage == .added, found = job.found, toCheck = job.toCheck, missing = job.missing
        page["isAdded"] = isAdded
        page["sub"] = isAdded ? ImportTexts.addedLine(job) : "Look through it, then add it."
        if !job.songs.isEmpty {
            page["tiles"] = [(found.count, isAdded ? "added" : "found"), (toCheck.count, "to check"), (missing.count, "not found")]
                .map { [ImportTexts.number($0.0), $0.1] }
        }
        let playlist = job.lists.first?.playlistID?.uuidString ?? ""
        if !isAdded {
            page["button"] = job.songsToAdd > 0 || job.plays > 0 ? ImportTexts.add(job) : ""
        } else {
            page["button"] = job.isFromFile ? "Open library" : playlist.isEmpty ? "" : "Open playlist"
            page["playlist"] = job.isFromFile ? "" : playlist
        }
        let isCut = job.isCut && !isAdded
        page["cut"] = isCut ? ImportTexts.cut(job) : ""
        page["foot"] = isCut ? "" : isAdded ? ImportTexts.addedFoot(job) : ImportTexts.foot(job)
        page["rows"] = label("To check", toCheck.map { row(job, $0) }) + label("Not found", missing.map { row(job, $0) })
            + label(isAdded ? "Added" : "Found", found.map { row(job, $0) })
        page["canLeaveOut"] = isAdded && !toCheck.isEmpty
        return page
    }

    private func label(_ title: String, _ rows: [[String: Any]]) -> [[String: Any]] { rows.isEmpty ? [] : [["label": title]] + rows }

    /// "About 5 minutes left"; nil: too early to say, or it waits.
    private func minutesLeft(_ job: ImportJob) -> Int? {
        guard waiting == nil, current?.id == job.id, let pace else { return nil }
        return ImportJob.minutesLeft(done: job.done - pace.done, of: job.songs.count - pace.done, after: (ContinuousClock.now - pace.since).milliseconds / 1000)
    }

    /// The playlists of a file while their songs are being found.
    private func lists(_ job: ImportJob) -> [[String: Any]] {
        let turn = job.lists.firstIndex { job.doneCount(in: $0) < $0.songs.count }
        return job.lists.enumerated().map { place, list in
            let done = job.doneCount(in: list), all = list.songs.count, isDone = done == all, isLater = !isDone && place != turn
            var row: [String: Any] = ["title": list.isLiked ? "Liked Songs" : list.name, "isTicked": isDone, "isDim": isLater]
            row["line"] = isDone ? ImportTexts.progress(job.foundCount(in: list), of: all) + " found"
                : !isLater ? "Finding, " + ImportTexts.progress(done, of: all)
                : place - 1 == turn ? "Next" : ImportTexts.songs(all)
            switch CollageSelection.make(covers: isLater ? [] : job.covers(of: list)) {
            case .placeholder: break
            case let .single(address): row["cover"] = address
            case let .grid(addresses): row["grid"] = addresses
            }
            return row
        }
    }

    private func row(_ job: ImportJob, _ place: Int, isTicked: Bool = false) -> [String: Any] {
        let song = job.songs[place], answer = job.answers[place]
        var row: [String: Any] = ["place": place, "isTicked": isTicked]
        if let found = answer?.song {
            row["title"] = found.title
            row["line"] = found.artist
            row["cover"] = found.artworkURL ?? ""
            if !isTicked { row["length"] = found.duration ?? "" }
        } else if answer?.isToCheck == true, let first = answer?.choices.first {
            row["title"] = song.title
            row["line"] = first.doubt.map(ImportTexts.reason) ?? ""
            row["cover"] = first.candidate.artworkURL ?? ""
        } else {
            let list = job.isFromFile ? job.listNames(of: place).first ?? "Liked Songs" : ""
            row["title"] = song.title.isEmpty ? "Removed from YouTube" : song.title
            row["line"] = [song.artist, list].filter { !$0.isEmpty }.joined(separator: " • ")
        }
        if job.canPick(place), let choices = answer?.choices {
            row["asked"] = ImportTexts.asked(job.service, song)
            row["choices"] = choices.map(\.candidate).map { version in
                ["id": version.videoID, "title": version.title, "line": [version.artist, version.duration].compactMap { $0 }.joined(separator: " • "),
                 "cover": version.artworkURL ?? ""]
            }
        }
        return row
    }
}
