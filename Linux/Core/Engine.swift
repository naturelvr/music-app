import Foundation

/// Search, the songs that play one after the other, and what the window shows of them.
/// Everything that happens comes in through `inputs`, one after the other.
actor Engine {
    enum Input: Sendable {
        case search(String)
        case play(String)
        case toggle, next, previous, retry
        case seek(Double)
        case sound(Sound.Event)
    }

    nonisolated let inputs: AsyncStream<Input>.Continuation
    private let stream: AsyncStream<Input>
    private let host: Host
    private let links: LinkSource
    private let radio = YTMusicRadio()
    /// Screen pixels per point.
    private let scale: Double
    private var sound: Sound?

    init(host: Host, folder: URL, scale: Double) {
        self.host = host
        self.scale = scale
        links = LinkSource(folder: folder)
        (stream, inputs) = AsyncStream.makeStream()
    }

    func run() async {
        let inputs = inputs
        sound = Sound { inputs.yield(.sound($0)) }
        if sound == nil { Log.write("mpv didn't start") }
        for await input in stream { handle(input) }
    }

    nonisolated func quit() { Task { await sound?.quit() } }

    private func handle(_ input: Input) {
        switch input {
        case let .search(text): search(text)
        case let .play(id): play(id)
        case .toggle: toggle()
        case .next: next()
        case .previous: previous()
        case .retry: retry()
        case let .seek(seconds): seek(to: seconds)
        case let .sound(event): heard(event)
        }
    }

    // MARK: Search

    private static let pause = Duration.milliseconds(150)
    private static let fewestLetters = 2
    private var searching: Task<Void, Never>?
    private var found: [Song] = []
    /// What the list shows or waits for. Empty after a failure, so Try again asks again.
    private var query = ""

    private func search(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query != self.query else { return }
        self.query = query
        searching?.cancel()
        guard query.count >= Self.fewestLetters else {
            if query.isEmpty {
                found = []
                host.send(["type": "results", "songs": [Any](), "isEmpty": true])
            }
            return
        }
        searching = Task {
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            host.send(["type": "searching"])
            do {
                let result = try await YTMusicSearch().search(query)
                guard !Task.isCancelled else { return }
                Log.write(String(format: "search: %d songs, %.0f ms, %@", result.songs.count, result.timing.networkMs, result.detail))
                show(result.songs)
            } catch {
                guard !Task.isCancelled else { return }
                Log.write("search: \((error as? SearchError)?.detail ?? "\(error)")")
                self.query = ""
                host.send(["type": "searchFailed", "text": Self.text(of: error)])
            }
        }
    }

    private static func text(of error: any Error) -> String {
        switch error as? SearchError {
        case .offline: noConnection
        case .refused: "YouTube refused the search. Try another VPN server."
        default: "The search didn’t work."
        }
    }

    private func show(_ songs: [Song]) {
        found = songs
        host.send(["type": "results", "isEmpty": false, "songs": songs.map { song in
            ["id": song.videoID, "title": song.title, "artist": song.artist, "length": song.duration ?? "",
             "covers": covers(of: song, points: 48)] as [String: Any]
        }])
    }

    private func covers(of song: Song, points: Double) -> [String] {
        let pixels = Int((points * scale).rounded(.up))
        return song.artworkURL.map { CoverAddress.candidates($0.absoluteString, width: pixels, height: pixels) } ?? []
    }

    // MARK: The songs

    private var queue: [Song] = []
    private var index = 0
    /// Songs mpv has, by the number it gave them: their places in `queue`.
    private var entries: [Int64: Int] = [:]
    /// Counts the songs that were started; an answer for an earlier one is left aside.
    private var turn = 0
    private var loading: Task<Void, Never>?
    private var ahead: Task<Void, Never>?
    /// A second link was asked for already, because the first didn't play.
    private var isRelinked = false
    private var radioPage: String?
    private var isRadioAsked = false
    /// Next was pressed before the similar songs were there.
    private var waitsForRadio = false

    private var current: Song? { queue.indices.contains(index) ? queue[index] : nil }

    private func play(_ id: String) {
        guard let song = found.first(where: { $0.videoID == id }) else { return }
        ahead?.cancel()
        queue = [song]
        index = 0
        radioPage = nil
        isRadioAsked = false
        waitsForRadio = false
        start()
    }

    /// The song at `index`, from its beginning.
    private func start() {
        guard let song = current else { return }
        isRelinked = false
        entries = [:]
        sound?.stop()
        begin(song)
        setPlaying(true)
        load(song)
    }

    /// Shows the song.
    private func begin(_ song: Song) {
        turn += 1
        position = 0
        length = song.durationSeconds ?? 0
        problem = nil
        isLoading = true
        host.send(["type": "song", "id": song.videoID, "title": song.title, "artist": song.artist])
        sendState()
        showCover(of: song)
    }

    private func load(_ song: Song) {
        let turn = turn
        let start = ContinuousClock.now
        loading?.cancel()
        loading = Task {
            do throws(LinkSource.Failure) {
                let link = try await links.link(for: song.videoID)
                guard turn == self.turn, !Task.isCancelled else { return }
                Log.write(String(format: "\"%@\": link after %.0f ms", song.title, (ContinuousClock.now - start).milliseconds))
                if let entry = sound?.play(link) { entries = [entry: index] }
            } catch {
                guard turn == self.turn, !Task.isCancelled else { return }
                fail(await Self.problem(of: error))
            }
        }
    }

    private func next() {
        guard current != nil else { return }
        guard index + 1 < queue.count else {
            // The similar songs aren't there yet.
            waitsForRadio = true
            isLoading = true
            problem = nil
            sound?.stop()
            sendState()
            askRadio()
            return
        }
        index += 1
        if entries.values.contains(index), let song = current {
            // mpv has it already.
            begin(song)
            setPlaying(true)
            isRelinked = false
            sound?.next()
        } else {
            start()
        }
    }

    private static let restartAfter: Double = 3

    private func previous() {
        guard current != nil else { return }
        if problem == nil, position > Self.restartAfter || index == 0 {
            seek(to: 0)
        } else {
            index = max(index - 1, 0)
            start()
        }
    }

    private func retry() {
        guard problem != nil else { return }
        Task {
            await links.freshConnection()
            guard problem != nil else { return }
            start()
        }
    }

    // MARK: Similar songs

    /// Fewer than this left: more are asked for.
    private static let fewestLeft = 3

    private func askRadio() {
        guard let first = queue.first, !isRadioAsked else { return }
        isRadioAsked = true
        let page = radioPage
        Task {
            var songs: [Song] = []
            do {
                let answer = if let page { try await radio.more(for: first.videoID, continuation: page) }
                    else { try await radio.radio(for: first.videoID) }
                guard queue.first?.videoID == first.videoID else { return }
                Log.write("radio: \(answer.detail)")
                radioPage = answer.continuation
                songs = answer.songs
            } catch {
                guard queue.first?.videoID == first.videoID else { return }
                Log.write("radio: \((error as? SearchError)?.detail ?? "\(error)")")
                isRadioAsked = false
                if waitsForRadio {
                    waitsForRadio = false
                    fail((error as? SearchError).map { if case .offline = $0 { Self.noConnection } else { Self.refused } } ?? Self.noConnection)
                }
                return
            }
            isRadioAsked = false
            var known = Set(queue.map(Self.key))
            // Music videos are left out: the list is about songs.
            queue += songs.filter { !$0.isVideo && known.insert(Self.key($0)).inserted }
            if waitsForRadio, index + 1 < queue.count {
                waitsForRadio = false
                next()
            } else {
                prepareNext()
            }
        }
    }

    private static func key(_ song: Song) -> String { SameSong.key(title: song.title, artist: song.artist, album: song.album) }

    /// The next song's link and cover, a moment after this one started.
    private func prepareNext() {
        if queue.count - index <= Self.fewestLeft { askRadio() }
        guard queue.indices.contains(index + 1), !entries.values.contains(index + 1) else { return }
        let place = index + 1, song = queue[place], turn = turn
        ahead?.cancel()
        ahead = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, turn == self.turn, let link = await links.linkAhead(for: song.videoID) else { return }
            guard !Task.isCancelled, turn == self.turn, problem == nil, !entries.values.contains(place) else { return }
            if let entry = sound?.append(link) { entries[entry] = place }
            _ = await cover(of: song)
        }
    }

    // MARK: Playing

    private var position: Double = 0
    private var length: Double = 0
    private var isPlaying = false
    private var isLoading = false
    private var problem: String?

    private func toggle() {
        guard current != nil else { return }
        if problem != nil { retry() } else { setPlaying(!isPlaying) }
    }

    private func setPlaying(_ plays: Bool) {
        isPlaying = plays
        sound?.setPaused(!plays)
        sendState()
    }

    private func seek(to seconds: Double) {
        guard current != nil, problem == nil else { return }
        position = min(max(seconds, 0), max(length, 0))
        if !isLoading { sound?.seek(to: position) }
        sendClock()
    }

    private func heard(_ event: Sound.Event) {
        switch event {
        case let .began(entry):
            guard let place = entries[entry] else { return }
            // The song before it ran out and mpv went on by itself.
            if place != index {
                index = place
                begin(queue[place])
                isRelinked = false
            }
        case .plays:
            guard current != nil, problem == nil, !entries.isEmpty else { return }
            if isLoading {
                Log.write("\"\(queue[index].title)\": plays")
                Task { await links.played() }
            }
            isLoading = false
            sendState()
            prepareNext()
        case let .position(seconds):
            guard !isLoading else { return }
            position = seconds
            sendClockIfNeeded()
        case let .length(seconds):
            guard seconds > 0 else { return }
            length = seconds
            sendClock()
        case let .waits(waits):
            guard problem == nil, !entries.isEmpty, waits != isLoading, waits || position > 0 else { return }
            isLoading = waits
            sendState()
        case let .finished(entry):
            // With a next song in mpv, `began` follows by itself.
            guard entries[entry] == index, !entries.values.contains(index + 1) else { return }
            next()
        case let .failed(entry, refused, reason):
            guard let place = entries[entry], let song = queue.indices.contains(place) ? queue[place] : nil else { return }
            Log.write("\"\(song.title)\" didn't play: \(reason)")
            guard place == index else { return }
            relink(song, refused: refused)
        }
    }

    /// The link didn't play: one new link, then the window says so.
    private func relink(_ song: Song, refused: Bool) {
        let isSecond = isRelinked
        isRelinked = true
        entries = [:]
        isLoading = true
        sendState()
        let turn = turn
        Task {
            await links.drop(song.videoID, refused: refused)
            guard turn == self.turn else { return }
            if isSecond {
                let isOnline = await Connectivity.isOnline()
                fail(refused ? Self.refused : isOnline ? Self.didNotLoad : Self.noConnection)
            } else {
                load(song)
            }
        }
    }

    // MARK: Problems, in the iPhone app's words

    private static let refused = "YouTube refused this song. Try another VPN server."
    private static let noConnection = "No connection. Check your internet and try again."
    private static let didNotLoad = "This song didn’t load. Try again."

    private static func problem(of failure: LinkSource.Failure) async -> String {
        switch failure {
        case .botCheck: refused
        case .ageRestricted: "This song is age-restricted, so it can’t play here."
        case .unavailable: "This song isn’t available on YouTube."
        case .network: noConnection
        case let .other(reason):
            { Log.write("link: \(reason)"); return didNotLoad }()
        }
    }

    private func fail(_ text: String) {
        problem = text
        isLoading = false
        isPlaying = false
        entries = [:]
        sound?.stop()
        sendState()
    }

    // MARK: What the window shows

    /// The place the window counts on from by itself, and since when.
    private var told: (position: Double, at: ContinuousClock.Instant) = (0, .now)

    private func sendState() {
        host.send(["type": "state", "playing": isPlaying, "loading": isLoading, "problem": problem ?? ""])
        sendClock()
    }

    private func sendClock() {
        told = (position, .now)
        host.send(["type": "clock", "position": position, "length": length, "runs": isPlaying && !isLoading && problem == nil])
    }

    /// The window counts by itself; it is told when it would be wrong.
    private func sendClockIfNeeded() {
        let counted = told.position + (isPlaying ? (ContinuousClock.now - told.at).milliseconds / 1000 : 0)
        if abs(counted - position) > 0.15 { sendClock() }
    }

    // MARK: Covers

    private var covers: [String: HighlightColour.HSB] = [:]
    private var coverOrder: [String] = []
    /// As many as the window keeps.
    private static let keptCovers = 4

    private func showCover(of song: Song) {
        let turn = turn
        Task {
            let colour = await cover(of: song)
            guard turn == self.turn else { return }
            guard let colour else {
                host.send(["type": "cover", "id": ""])
                return
            }
            host.send(["type": "cover", "id": song.videoID, "hue": colour.h / 360, "saturation": colour.s, "brightness": colour.v])
        }
    }

    /// Gets the cover, blurs its copy and reads its colour. Nil without a cover.
    private func cover(of song: Song) async -> HighlightColour.HSB? {
        if let known = covers[song.videoID] { return known }
        for address in covers(of: song, points: 540) {
            guard let url = URL(string: address), let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let host = host, id = song.videoID
            let colour = await Task.detached { () -> HighlightColour.HSB? in
                guard host.keep(data, as: "cover-" + id) else { return nil }
                CoverLook.soften("cover-" + id, as: "soft-" + id, host)
                return CoverLook.highlight("cover-" + id, host) ?? HighlightColour.bright(hue: 212, saturation: 0.5)
            }.value
            guard let colour else { continue }
            if covers.updateValue(colour, forKey: id) == nil { coverOrder.append(id) }
            if coverOrder.count > Self.keptCovers { covers[coverOrder.removeFirst()] = nil }
            return colour
        }
        return nil
    }
}
