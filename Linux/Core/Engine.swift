import Foundation

/// Search, the songs that play one after the other, and what the window shows of them.
/// Everything that happens comes in through `inputs`, one after the other.
actor Engine {
    enum Input: Sendable {
        case search(String)
        case play(String)
        case toggle, next, previous, retry
        case seek(Double)
        case jump(UUID), move(UUID, to: Int), remove(UUID), clear
        case shuffle, repeats
        case volume(Double), mute
        case outputs, output(String)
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
    /// Volume, kept between starts.
    private let kept: Kept
    private var volume: Double
    private var isMuted = false

    init(host: Host, folder: URL, scale: Double) {
        self.host = host
        self.scale = scale
        links = LinkSource(folder: folder)
        kept = Kept(folder: folder)
        volume = kept.volume
        lyrics = LyricsDesk(host: host)
        (stream, inputs) = AsyncStream.makeStream()
    }

    func run() async {
        let inputs = inputs
        sound = Sound { inputs.yield(.sound($0)) }
        if sound == nil { Log.write("mpv didn't start") }
        setVolume(volume)
        sendModes()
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
        case let .jump(id): jump(to: id)
        case let .move(id, place): move(id, to: place)
        case let .remove(id): remove([id])
        case .clear: clear()
        case .shuffle: toggleShuffle()
        case .repeats: cycleRepeat()
        case let .volume(level): setVolume(level)
        case .mute: toggleMute()
        case .outputs: sendOutputs()
        case let .output(name):
            sound?.setOutput(name)
            sendOutputs()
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

    /// A song's place in the queue: the same song can be there twice.
    private struct Entry {
        let id = UUID()
        let song: Song
    }

    private enum Repeat: String { case off, all, one }

    /// In the order they play.
    private var queue: [Entry] = []
    /// The order without shuffle.
    private var original: [UUID] = []
    private var index = 0
    private var isShuffled = false
    private var repeats = Repeat.off
    /// mpv's number for the song that plays, and for the one it has ready after it.
    private var playing: Int64?
    private var ready: (number: Int64, id: UUID)?
    /// Counts the songs that were started; an answer for an earlier one is left aside.
    private var turn = 0
    private var loading: Task<Void, Never>?
    private var ahead: Task<Void, Never>?
    /// A second link was asked for already, because the first didn't play.
    private var isRelinked = false
    /// The song the similar ones belong to.
    private var seed = ""
    private var radioPage: String?
    private var isRadioAsked = false
    /// There is no more for `seed`.
    private var isRadioOver = false
    /// Songs the similar ones leave out: everything that was in the queue since it began.
    private var known: Set<String> = []
    /// Next was pressed before the similar songs were there.
    private var waitsForRadio = false

    private var current: Entry? { queue.indices.contains(index) ? queue[index] : nil }
    private var wraps: Bool { repeats == .all }

    private func play(_ id: String) {
        guard let song = found.first(where: { $0.videoID == id }) else { return }
        ahead?.cancel()
        queue = [Entry(song: song)]
        original = queue.map(\.id)
        index = 0
        seed = id
        known = [Self.key(song)]
        radioPage = nil
        isRadioAsked = false
        isRadioOver = false
        waitsForRadio = false
        start()
    }

    /// The song at `index`, from its beginning.
    private func start() {
        guard let entry = current else { return }
        isRelinked = false
        forgetSounds()
        sound?.stop()
        begin(entry)
        setPlaying(true)
        load(entry.song)
    }

    private func forgetSounds() {
        playing = nil
        ready = nil
    }

    /// Shows the song.
    private func begin(_ entry: Entry) {
        let song = entry.song
        turn += 1
        position = 0
        length = song.durationSeconds ?? 0
        problem = nil
        isLoading = true
        host.send(["type": "song", "id": song.videoID, "title": song.title, "artist": song.artist,
                   "covers": covers(of: song, points: 50)])
        Task { @MainActor [lyrics] in lyrics.show(song) }
        sendState()
        sendQueue()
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
                playing = sound?.play(link)
                ready = nil
            } catch {
                guard turn == self.turn, !Task.isCancelled else { return }
                fail(await Self.problem(of: error))
            }
        }
    }

    /// The place after the current one, nil at the end.
    private var following: Int? { index + 1 < queue.count ? index + 1 : wraps && !queue.isEmpty ? 0 : nil }

    private func next() {
        guard current != nil else { return }
        guard let place = following else {
            // The similar songs aren't there yet.
            waitsForRadio = true
            isLoading = true
            problem = nil
            forgetSounds()
            sound?.stop()
            sendState()
            askRadio()
            return
        }
        go(to: place)
    }

    private func go(to place: Int) {
        index = place
        if let ready, ready.id == queue[place].id {
            // mpv has it already.
            playing = ready.number
            self.ready = nil
            isRelinked = false
            begin(queue[place])
            setPlaying(true)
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

    // MARK: Changes to the queue, by the iPhone app's rules (`QueueOrdering`)

    private func jump(to id: UUID) {
        // Songs somebody added by hand would move behind the pressed one; nothing adds any yet.
        guard let order = QueueOrdering.jump(to: id, order: queue.map(\.id), current: index, wrap: wraps, isUserAdded: { _ in false }),
              let place = order.firstIndex(of: id) else { return }
        reorder(order)
        go(to: place)
    }

    private func move(_ id: UUID, to place: Int) {
        guard let order = QueueOrdering.move(id, to: place, order: queue.map(\.id), current: index, wrap: wraps) else { return }
        reorder(order)
        if !isShuffled { original = order }
        queueChanged()
    }

    private func remove(_ ids: Set<UUID>) {
        let result = QueueOrdering.remove(ids, order: queue.map(\.id), current: index)
        reorder(result.order)
        index = result.current
        let left = Set(result.order)
        original.removeAll { !left.contains($0) }
        queueChanged()
    }

    /// The bin: every song still to play leaves; other similar ones follow.
    private func clear() { remove(Set(QueueOrdering.shown(order: queue.map(\.id), current: index, wrap: wraps))) }

    private func toggleShuffle() {
        isShuffled.toggle()
        if let current, queue.count > 1 {
            let order = queue.map(\.id)
            if isShuffled {
                original = order
                reorder(QueueOrdering.shuffleOn(order: order, current: index, isUserAdded: { _ in false }) { $0.shuffled() })
            } else {
                original = QueueOrdering.shuffleOff(order: order, current: index, original: original, isUserAdded: { _ in false })
                reorder(original)
            }
            index = queue.firstIndex { $0.id == current.id } ?? 0
        }
        sendModes()
        queueChanged()
    }

    private func cycleRepeat() {
        repeats = switch repeats { case .off: .all; case .all: .one; case .one: .off }
        sendModes()
        queueChanged()
    }

    private func reorder(_ order: [UUID]) {
        let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
        queue = order.compactMap { byID[$0] }
    }

    private func queueChanged() {
        sendQueue()
        prepareNext()
    }

    private func sendQueue() {
        let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0.song) })
        let shown = QueueOrdering.shown(order: queue.map(\.id), current: index, wrap: wraps)
        host.send(["type": "queue", "songs": shown.compactMap { id in
            byID[id].map { ["entry": id.uuidString, "title": $0.title, "artist": $0.artist, "covers": covers(of: $0, points: 48)] as [String: Any] }
        }])
        let next = shown.prefix(Self.lyricsAhead).compactMap { byID[$0] }
        Task { @MainActor [lyrics] in lyrics.prepare(next) }
    }

    private func sendModes() { host.send(["type": "modes", "shuffle": isShuffled, "repeat": repeats.rawValue]) }

    // MARK: Similar songs

    /// Fewer than this left: more are asked for.
    private static let fewestLeft = 3

    private func askRadio() {
        guard let current, !isRadioAsked, !wraps else { return }
        if isRadioOver {
            // Similar to the song that plays now, once.
            guard current.song.videoID != seed else {
                if waitsForRadio { end() }
                return
            }
            seed = current.song.videoID
            radioPage = nil
            isRadioOver = false
        }
        isRadioAsked = true
        let page = radioPage, seed = seed
        Task {
            var songs: [Song] = []
            do {
                let answer = if let page { try await radio.more(for: seed, continuation: page) }
                    else { try await radio.radio(for: seed) }
                guard self.seed == seed else { return }
                Log.write("radio: \(answer.detail)")
                radioPage = answer.continuation
                songs = answer.songs
            } catch {
                guard self.seed == seed else { return }
                Log.write("radio: \((error as? SearchError)?.detail ?? "\(error)")")
                isRadioAsked = false
                if waitsForRadio {
                    waitsForRadio = false
                    fail((error as? SearchError).map { if case .offline = $0 { Self.noConnection } else { Self.refused } } ?? Self.noConnection)
                }
                return
            }
            isRadioAsked = false
            // Music videos are left out: the list is about songs.
            let new = songs.filter { !$0.isVideo && known.insert(Self.key($0)).inserted }.map { Entry(song: $0) }
            isRadioOver = radioPage == nil || new.isEmpty
            queue += new
            original += new.map(\.id)
            if !new.isEmpty { sendQueue() }
            if waitsForRadio, new.isEmpty {
                askRadio()
            } else if waitsForRadio {
                waitsForRadio = false
                next()
            } else if !new.isEmpty {
                prepareNext()
            }
        }
    }

    /// Nothing comes after the last song: it stands at its beginning.
    private func end() {
        waitsForRadio = false
        isLoading = false
        isPlaying = false
        position = 0
        sendState()
    }

    private static func key(_ song: Song) -> String { SameSong.key(title: song.title, artist: song.artist, album: song.album) }

    /// The next song's link and cover, a moment after this one started. Another song than the one mpv
    /// has ready: that one goes.
    private func prepareNext() {
        if !wraps, queue.count - index <= Self.fewestLeft { askRadio() }
        // A song that repeats is started again when it is over.
        let place = repeats == .one ? nil : following
        let next = place.flatMap { $0 == index ? nil : queue[$0] }
        if let ready {
            if ready.id == next?.id { return }
            self.ready = nil
            sound?.dropNext()
        }
        ahead?.cancel()
        guard let next, !isLoading, problem == nil else { return }
        let turn = turn
        ahead = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, turn == self.turn, let link = await links.linkAhead(for: next.song.videoID) else { return }
            guard !Task.isCancelled, turn == self.turn, problem == nil, ready == nil else { return }
            if let number = sound?.append(link) { ready = (number, next.id) }
            _ = await cover(of: next.song)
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
        if problem != nil {
            retry()
        } else if playing == nil, !isLoading {
            start()
        } else {
            setPlaying(!isPlaying)
        }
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
        case let .began(number):
            // The song before it ran out and mpv went on by itself.
            guard let ready, ready.number == number, let place = queue.firstIndex(where: { $0.id == ready.id }) else { return }
            index = place
            playing = number
            self.ready = nil
            isRelinked = false
            begin(queue[place])
        case .plays:
            guard let current, problem == nil, playing != nil else { return }
            if isLoading {
                Log.write("\"\(current.song.title)\": plays")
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
            guard problem == nil, playing != nil, waits != isLoading, waits || position > 0 else { return }
            isLoading = waits
            sendState()
        case let .finished(number):
            // With a next song in mpv, `began` follows by itself.
            guard number == playing, ready == nil else { return }
            if repeats == .one { start() } else { next() }
        case let .failed(number, refused, reason):
            Log.write("song \(number) didn't play: \(reason)")
            if number == ready?.number { ready = nil }
            guard number == playing, let current else { return }
            relink(current.song, refused: refused)
        }
    }

    /// The link didn't play: one new link, then the window says so.
    private func relink(_ song: Song, refused: Bool) {
        let isSecond = isRelinked
        isRelinked = true
        forgetSounds()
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

    // MARK: Volume and outputs

    private func setVolume(_ level: Double) {
        volume = min(max(level, 0), 1)
        isMuted = false
        applyVolume()
        kept.volume = volume
    }

    private func toggleMute() {
        // At nothing there is no sound to come back to.
        if volume == 0 { return setVolume(0.5) }
        isMuted.toggle()
        applyVolume()
    }

    private func applyVolume() {
        sound?.setVolume(isMuted ? 0 : volume)
        host.send(["type": "volume", "level": volume, "muted": isMuted])
    }

    private func sendOutputs() {
        guard let sound else { return }
        host.send(["type": "outputs", "outputs": sound.outputs().map { ["name": $0.name, "text": $0.text, "kind": $0.kind.rawValue, "chosen": $0.isChosen] as [String: Any] }])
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
        forgetSounds()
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

    // MARK: Lyrics

    private let lyrics: LyricsDesk
    /// Of so many songs after this one the lyrics are fetched early.
    private static let lyricsAhead = 2

    // MARK: Covers

    private var covers: [String: CoverLook.Highlight] = [:]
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
            host.send(["type": "cover", "id": song.videoID, "colour": [colour.bright.h / 360, colour.bright.s, colour.bright.v],
                       "ink": [colour.ink.h / 360, colour.ink.s, colour.ink.v]])
        }
    }

    /// Gets the cover, softens a copy and reads its colour. Nil without a cover.
    private func cover(of song: Song) async -> CoverLook.Highlight? {
        if let known = covers[song.videoID] { return known }
        for address in covers(of: song, points: 540) {
            guard let url = URL(string: address), let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let host = host, id = song.videoID
            let colour = await Task.detached { () -> CoverLook.Highlight? in
                guard host.keep(data, as: "cover-" + id) else { return nil }
                CoverLook.soften("cover-" + id, as: "soft-" + id, host)
                return CoverLook.highlight("cover-" + id, host) ?? CoverLook.Highlight(hue: 212, saturation: 0.5)
            }.value
            guard let colour else { continue }
            if covers.updateValue(colour, forKey: id) == nil { coverOrder.append(id) }
            if coverOrder.count > Self.keptCovers { covers[coverOrder.removeFirst()] = nil }
            return colour
        }
        return nil
    }
}
