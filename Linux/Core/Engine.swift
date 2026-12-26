import Foundation

/// The songs that play one after the other, and what the window shows of them.
/// Everything that happens comes in through `inputs`, one after the other.
actor Engine {
    enum Input: Sendable {
        /// One song; similar ones follow.
        case play(Song)
        /// A list, from the song at `place`; nil: any. `shuffles` nil: as it was.
        case playList([Song], place: Int?, shuffles: Bool?)
        /// Add to Queue.
        case add([Song])
        case toggle, next, previous, retry
        case seek(Double)
        case jump(UUID), move(UUID, to: Int), remove(UUID), clear
        case shuffle, repeats
        case volume(Double), mute
        /// Minutes, -1: the end of the track, 0: off. And the time is up.
        case sleep(Int), sleepOver
        /// Vela was opened: what was there when it was closed.
        case comeBack
        case outputs, prepare, output(String)
        case autoplay(Bool), evenVolume(Bool), accent(String), libraryIsGrid(Bool), libraryByTitle(Bool)
        /// Chosen on another device.
        case synced(Kept.Values)
        case sound(Sound.Event)
        /// A version of a song that isn't sure (Import); the same again: stops it. And its window closed.
        case listen(String), listeningOver, listeningSound(Sound.Event)
        /// Signed out: nothing of the person's music stays.
        case leave
        /// On the live line under this name; the line broke; who else is there; what they say.
        case joined(String), lineBroken, devices([String: OtherDevice]), talk(String, Data)
    }

    nonisolated let inputs: AsyncStream<Input>.Continuation
    private let stream: AsyncStream<Input>
    let host: Host
    let links: LinkSource
    private let radio = YTMusicRadio()
    let book: SongBook
    var sound: Sound?
    private let kept: Kept
    let folder: URL
    private let library: Library
    private var volume: Double
    private var isMuted = false

    init(host: Host, book: SongBook, library: Library, folder: URL) {
        self.host = host
        self.book = book
        self.library = library
        links = LinkSource(folder: folder)
        kept = Kept(folder: folder)
        self.folder = folder
        volume = kept.values.volume ?? 1
        lyrics = LyricsDesk(host: host)
        (stream, inputs) = AsyncStream.makeStream()
    }

    func run() async {
        let inputs = inputs
        sound = Sound { inputs.yield(.sound($0)) }
        if sound == nil { Log.write("mpv didn't start") }
        sound?.isEven = kept.values.evenVolume ?? true
        setVolume(volume)
        sendModes()
        sendSettings()
        for await input in stream { handle(input) }
    }

    func quit() async {
        stopHearing()
        writeHeard()
        keep()
        sound?.quit()
        await sayGoodbye()
    }

    private func handle(_ input: Input) {
        guard !passOn(input) else { return }
        let wasPlaying = isPlaying
        act(on: input)
        wake(input)
        claim(input, wasPlaying)
        if isPlaying, !wasPlaying { queueStarted() }
    }

    func act(on input: Input) {
        switch input {
        case let .play(song): play(song)
        case let .playList(songs, place, shuffles): play(songs, from: place, shuffles: shuffles)
        case let .add(songs): add(songs)
        case .toggle: toggle()
        case .next:
            writeHeard(endedByNext: true)
            next()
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
        case let .sleep(minutes): setSleep(minutes)
        case .sleepOver: fallAsleep()
        case .comeBack: comeBack()
        case .outputs: sendOutputs()
        case .prepare: prepareAll()
        case let .output(name): choose(name)
        case let .autoplay(isOn): setAutoplay(isOn)
        case let .evenVolume(isOn): setEvenVolume(isOn)
        case let .accent(colour):
            kept.values.accent = colour
            sendSettings()
        case let .libraryIsGrid(isOn):
            kept.values.libraryIsGrid = isOn
            sendSettings()
        case let .libraryByTitle(isOn):
            kept.values.libraryByTitle = isOn
            sendSettings()
        case let .synced(values): take(values)
        case let .sound(event): heard(event)
        case let .listen(id): listen(to: id)
        case .listeningOver: listeningOver()
        case let .listeningSound(event): heardListening(event)
        case .leave: leave()
        case let .joined(me): joined(as: me)
        case .lineBroken: lineBroke()
        case let .devices(devices): see(devices)
        case let .talk(event, data): hear(event, data)
        }
    }

    private func covers(of song: Song, points: Double) -> [String] { book.covers(song.artworkURL?.absoluteString, width: points) }

    // MARK: The songs

    /// A song's place in the queue: the same song can be there twice.
    struct Entry {
        enum Source { case own, added, similar }
        var id = UUID()
        let song: Song
        var source = Source.own
        /// Autoplay brought it, but it was clicked.
        var isPicked = false
    }

    typealias Repeat = SharedQueue<Song>.Repeat

    /// In the order they play.
    var queue: [Entry] = [] { didSet { version = nil } }
    /// The order without shuffle.
    var original: [UUID] = [] { didSet { version = nil } }
    var index = 0
    var isShuffled = false { didSet { version = nil } }
    /// The queue began as a list, not with one song.
    var isList = false { didSet { version = nil } }
    var repeats = Repeat.off { didSet { version = nil } }
    /// mpv's number for the song that plays, and for the one it has ready after it.
    var playing: Int64?
    var ready: (number: Int64, id: UUID, link: LinkSource.Link)?
    /// The link that plays.
    var link: LinkSource.Link?
    /// Counts the songs that were started; an answer for an earlier one is left aside.
    var turn = 0
    var loading: Task<Void, Never>?
    var ahead: Task<Void, Never>?
    /// A second link was asked for already, because the first didn't play.
    var isRelinked = false
    /// The song the similar ones belong to. Empty: the last of the list, once few are left.
    var seed = ""
    private var radioPage: String?
    private var isRadioAsked = false
    /// There is no more for `seed`.
    private var isRadioOver = false
    /// Songs the similar ones leave out: everything that was in the queue since it began.
    private var known: Set<String> = []
    /// Next was pressed before the similar songs were there.
    var waitsForRadio = false
    /// Where the song begins when it is loaded: it was heard up to there before.
    var startAt: Double = 0
    /// The song the window shows.
    var shown: UUID?

    var current: Entry? { queue.indices.contains(index) ? queue[index] : nil }
    private var wraps: Bool { repeats == .all }

    private func play(_ song: Song) {
        lineUp(song)
        start()
    }

    private func play(_ songs: [Song], from place: Int?, shuffles: Bool?) {
        if lineUp(songs, from: place, shuffles: shuffles) { start() }
    }

    func lineUp(_ song: Song) {
        fill([song], from: 0)
        isList = false
        seed = song.videoID
    }

    /// False: there is nothing to play.
    func lineUp(_ songs: [Song], from place: Int?, shuffles: Bool?) -> Bool {
        guard let place = place ?? songs.indices.randomElement(), songs.indices.contains(place) else { return false }
        fill(songs, from: place)
        isList = true
        if let shuffles { isShuffled = shuffles }
        if isShuffled {
            reorder(QueueOrdering.shuffleOn(order: original, current: place, isUserAdded: { _ in false }) { $0.shuffled() })
            index = 0
        }
        sendModes()
        return true
    }

    /// A new queue.
    private func fill(_ songs: [Song], from place: Int) {
        queue = songs.map { Entry(song: $0) }
        original = queue.map(\.id)
        index = place
        seed = ""
        filled()
    }

    /// `queue` is another one: the similar songs begin anew.
    func filled() {
        ahead?.cancel()
        known = Set(queue.map { Self.key($0.song) })
        radioPage = nil
        isRadioAsked = false
        isRadioOver = false
        waitsForRadio = false
    }

    private func leave() {
        forgetDevices()
        setSleep(0)
        (logged, hearsSince, startAt, shown) = (nil, nil, 0, nil)
        turn += 1
        loading?.cancel()
        forgetSounds()
        sound?.stop()
        fill([], from: 0)
        (position, length, problem, isLoading) = (0, 0, nil, false)
        setPlaying(false)
        host.send(["type": "song", "id": "", "title": "", "artist": "", "covers": [String]()])
        host.send(["type": "cover", "id": ""])
        host.send(["type": "queue", "songs": [Any]()])
        forgetKept()
    }

    /// The song at `index`, from its beginning or from where it was heard before.
    func start(at seconds: Double = 0) {
        guard let entry = current else { return }
        startAt = seconds
        isRelinked = false
        forgetSounds()
        sound?.stop()
        begin(entry)
        setPlaying(true)
        load(entry.song)
    }

    func forgetSounds() {
        line.prepared = nil
        line.preparing?.cancel()
        line.prepares = nil
        playing = nil
        ready = nil
        link = nil
    }

    /// Shows the song.
    private func begin(_ entry: Entry) {
        turn += 1
        position = startAt
        length = entry.song.durationSeconds ?? 0
        problem = nil
        isLoading = true
        // A song that goes on here is there already.
        if startAt == 0 || shown != entry.id { show(entry) }
        sendState()
        sendQueue()
    }

    func show(_ entry: Entry) {
        let song = entry.song
        shown = entry.id
        host.send(["type": "song", "id": song.videoID, "title": song.title, "artist": song.artist,
                   "covers": covers(of: song, points: 50)])
        Task { @MainActor [lyrics] in lyrics.show(song) }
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
                playing = sound?.play(link, at: startAt)
                self.link = link
                ready = nil
            } catch {
                guard turn == self.turn, !Task.isCancelled else { return }
                fail(await Self.problem(of: error))
            }
        }
    }

    /// The place after the current one, nil at the end.
    var following: Int? { index + 1 < queue.count ? index + 1 : wraps && !queue.isEmpty ? 0 : nil }

    private func next() {
        guard current != nil else { return }
        guard let place = following else {
            problem = nil
            forgetSounds()
            sound?.stop()
            guard isAutoplaying else { return end() }
            // The similar songs aren't there yet.
            waitsForRadio = true
            isLoading = true
            sendState()
            askRadio()
            return
        }
        go(to: place)
    }

    private func go(to place: Int) {
        index = place
        startAt = 0
        if let ready, ready.id == queue[place].id {
            // mpv has it already.
            playing = ready.number
            link = ready.link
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
            start(at: startAt)
        }
    }

    // MARK: Changes to the queue, by the iPhone app's rules (`QueueOrdering`)

    private func ids(_ source: Entry.Source) -> Set<UUID> { Set(queue.filter { $0.source == source }.map(\.id)) }

    /// Right after the song that plays, behind those added before.
    func add(_ songs: [Song]) {
        guard let current else { return play(songs, from: 0, shuffles: false) }
        let new = songs.map { Entry(song: $0, source: .added) }, added = ids(.added), order = queue.map(\.id)
        queue += new
        reorder(QueueOrdering.insertUserAdded(new.map(\.id), into: order, after: current.id, isUserAdded: added.contains))
        original = isShuffled
            ? QueueOrdering.insertUserAdded(new.map(\.id), into: original, after: current.id, isUserAdded: added.contains) : queue.map(\.id)
        known.formUnion(songs.map(Self.key))
        queueChanged()
    }

    private func jump(to id: UUID) {
        guard let order = QueueOrdering.jump(to: id, order: queue.map(\.id), current: index, wrap: wraps, isUserAdded: ids(.added).contains),
              let place = order.firstIndex(of: id) else { return }
        reorder(order)
        queue[place].isPicked = true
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
            let order = queue.map(\.id), added = ids(.added), similar = isList ? ids(.similar) : []
            if isShuffled {
                original = order
                reorder(QueueOrdering.shuffleOn(order: order, current: index, isUserAdded: added.contains) {
                    // The list's own songs stay before the similar ones.
                    QueueOrdering.listFirst($0.shuffled(), isAutoplay: similar.contains)
                })
            } else {
                original = QueueOrdering.shuffleOff(order: order, current: index, original: original, isUserAdded: added.contains)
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
        // A repeated list is only the list.
        if wraps, isList { withdrawSimilar() } else { queueChanged() }
    }

    /// The similar songs still to play leave.
    private func withdrawSimilar() {
        let gone = queue[(index + 1)...].filter { $0.source == .similar }
        known.subtract(gone.map { Self.key($0.song) })
        remove(Set(gone.map(\.id)))
    }

    private func reorder(_ order: [UUID]) {
        let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
        queue = order.compactMap { byID[$0] }
    }

    private func queueChanged() {
        sendQueue()
        prepareNext()
    }

    func sendQueue() {
        changed()
        let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0.song) })
        let shown = QueueOrdering.shown(order: queue.map(\.id), current: index, wrap: wraps)
        host.send(["type": "queue", "songs": shown.compactMap { id in
            byID[id].map { ["entry": id.uuidString, "title": $0.title, "artist": $0.artist, "covers": covers(of: $0, points: 48)] as [String: Any] }
        }])
        let next = shown.prefix(Self.lyricsAhead).compactMap { byID[$0] }
        Task { @MainActor [lyrics] in lyrics.prepare(next) }
    }

    func sendModes() {
        changed()
        host.send(["type": "modes", "shuffle": isShuffled, "repeat": repeats.rawValue])
    }

    // MARK: Similar songs

    private var isAutoplaying: Bool { (kept.values.autoplay ?? true) && !wraps }

    private func setAutoplay(_ isOn: Bool) {
        kept.values.autoplay = isOn
        sendSettings()
        guard current != nil, rules?.other == nil else { return }
        if isOn { prepareNext() } else { withdrawSimilar() }
    }

    /// Fewer than this left: more are asked for.
    private static let fewestLeft = 3

    private func askRadio() {
        guard let current, let last = queue.last, !isRadioAsked, isAutoplaying, rules?.other == nil else { return }
        if seed.isEmpty { seed = last.song.videoID }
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
                // Another device plays by now: the queue is that one's.
                guard self.seed == seed, rules?.other == nil else { return }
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
            // Switched off in the meantime: none of them.
            guard isAutoplaying else {
                if waitsForRadio { end() }
                return
            }
            // Music videos are left out: the list is about songs.
            let new = songs.filter { !$0.isVideo && known.insert(Self.key($0)).inserted }.map { Entry(song: $0, source: .similar) }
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
    func prepareNext() {
        if queue.count - index <= Self.fewestLeft { askRadio() }
        // A song that repeats is started again when it is over; after one that ends the evening nothing may begin.
        let place = repeats == .one || rest.choice == -1 ? nil : following
        let next = place.flatMap { $0 == index ? nil : queue[$0] }
        if let ready {
            if ready.id == next?.id { return }
            self.ready = nil
            sound?.dropNext()
        }
        ahead?.cancel()
        guard let next, playing != nil, !isLoading, problem == nil else { return }
        let turn = turn
        ahead = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, turn == self.turn, let link = await links.linkAhead(for: next.song.videoID) else { return }
            guard !Task.isCancelled, turn == self.turn, problem == nil, ready == nil else { return }
            if let number = sound?.append(link) { ready = (number, next.id, link) }
            _ = await cover(of: next.song)
        }
    }

    // MARK: Playing

    var position: Double = 0
    var length: Double = 0
    var listening = Listening()
    var isPlaying = false { didSet { if oldValue, !isPlaying { pausedAt = .now } } }
    var pausedAt = ContinuousClock.now
    var isLoading = false
    var problem: String?

    func toggle() {
        guard current != nil else { return }
        if problem != nil {
            retry()
        } else if playing == nil, !isLoading {
            start(at: startAt)
        } else {
            setPlaying(!isPlaying)
        }
    }

    func setPlaying(_ plays: Bool) {
        isPlaying = plays
        sound?.setPaused(!plays)
        sendState()
    }

    private func seek(to seconds: Double) {
        guard current != nil, problem == nil else { return }
        position = min(max(seconds, 0), max(length, 0))
        if playing == nil { startAt = position } else if !isLoading { sound?.seek(to: position) }
        sendClock()
    }

    private func heard(_ event: Sound.Event) {
        switch event {
        case let .began(number):
            // The song before it ran out and mpv went on by itself.
            guard let ready, ready.number == number, let place = queue.firstIndex(where: { $0.id == ready.id }) else { return }
            index = place
            playing = number
            link = ready.link
            self.ready = nil
            isRelinked = false
            begin(queue[place])
        case .plays:
            if line.prepared != nil { return isPrepared() }
            guard let current, problem == nil, playing != nil else { return }
            if isLoading {
                Log.write("\"\(current.song.title)\": plays")
                Task { await links.played() }
            }
            isLoading = false
            startAt = 0
            if logged?.entry != current.id { startPlay(current) }
            sendState()
            prepareNext()
        case let .position(seconds):
            guard !isLoading, playing != nil else { return }
            position = seconds
            sendClockIfNeeded()
            savePlaceIfDue()
            keepIfDue()
        case let .length(seconds):
            guard seconds > 0, playing != nil else { return }
            length = seconds
            sendClock()
        case let .waits(waits):
            guard problem == nil, playing != nil, waits != isLoading, waits || position > 0 else { return }
            isLoading = waits
            sendState()
        case let .finished(number):
            // With a next song in mpv, `began` follows by itself.
            guard number == playing, ready == nil else { return }
            if rest.choice == -1 { restAtEnd() } else if repeats == .one { start() } else { next() }
        case let .failed(number, refused, reason):
            Log.write("song \(number) didn't play: \(reason)")
            if number == ready?.number { ready = nil }
            if number == line.prepared?.number { return prepareFailed(refused: refused) }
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

    // MARK: The person's history, as `Sources/Playback/Player/PlayerEvents.swift`

    struct Logged {
        var id = UUID()
        let entry: UUID
        var seconds = 0.0
        var written = 0.0
    }
    var logged: Logged?
    var hearsSince: ContinuousClock.Instant?

    /// A song's first sound. The same place in the queue counts once.
    private func startPlay(_ entry: Entry) {
        stopHearing()
        writeHeard()
        let play = Logged(entry: entry.id)
        logged = play
        library.played(entry.song, play.id, byAutoplay: entry.source == .similar && !entry.isPicked, at: .now)
    }

    func stopHearing() {
        if let since = hearsSince { logged?.seconds += (ContinuousClock.now - since).milliseconds / 1000 }
        hearsSince = nil
    }

    /// Pauses say it again; a total is written once.
    func writeHeard(endedByNext: Bool = false) {
        // Next before the song's first sound: the play logged last is another one.
        if endedByNext, logged?.entry != current?.id { return }
        guard var play = logged else { return }
        let seconds = play.seconds + (hearsSince.map { (ContinuousClock.now - $0).milliseconds / 1000 } ?? 0)
        guard endedByNext || seconds.rounded() != play.written.rounded() else { return }
        library.heard(play.id, seconds: seconds, endedByNext: endedByNext)
        play.written = seconds
        logged = play
    }

    // MARK: Volume and outputs

    private func setVolume(_ level: Double) {
        volume = min(max(level, 0), 1)
        isMuted = false
        applyVolume()
        kept.values.volume = volume
    }

    private func toggleMute() {
        // At nothing there is no sound to come back to.
        if volume == 0 { return setVolume(0.5) }
        isMuted.toggle()
        applyVolume()
    }

    var heardVolume: Double { isMuted ? 0 : volume * rest.level }

    func applyVolume() {
        sound?.setVolume(heardVolume)
        listening.sound?.setVolume(heardVolume)
        host.send(["type": "volume", "level": volume, "muted": isMuted])
    }

    private func setEvenVolume(_ isOn: Bool) {
        kept.values.evenVolume = isOn
        sendSettings()
        sound?.isEven = isOn
        if let link { sound?.evenOut(link) }
        // The next song was loaded the old way.
        if ready != nil {
            ready = nil
            sound?.dropNext()
            prepareNext()
        }
    }

    private func take(_ values: Kept.Values) {
        if let isOn = values.autoplay, isOn != (kept.values.autoplay ?? true) { setAutoplay(isOn) }
        if let isOn = values.evenVolume, isOn != (kept.values.evenVolume ?? true) { setEvenVolume(isOn) }
        if let accent = values.accent { kept.values.accent = accent }
        if let isGrid = values.libraryIsGrid { kept.values.libraryIsGrid = isGrid }
        if let isByTitle = values.libraryByTitle { kept.values.libraryByTitle = isByTitle }
        sendSettings()
    }

    private func sendSettings() {
        let values = kept.values
        host.send(["type": "settings", "autoplay": values.autoplay ?? true, "evenVolume": values.evenVolume ?? true, "accent": values.accent ?? "#0091ff",
                   "libraryIsGrid": values.libraryIsGrid ?? true, "libraryByTitle": values.libraryByTitle ?? false])
    }

    func sendOutputs() {
        guard let sound else { return }
        host.send(["type": "outputs", "output": sound.outputs().first { $0.isChosen }?.text ?? "", "devices": otherDevices(), "outputs": sound.outputs().map {
            ["name": $0.name, "text": $0.text, "kind": $0.kind.rawValue, "chosen": $0.isChosen && shownDevice == nil] as [String: Any]
        }])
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
    var told: (position: Double, at: ContinuousClock.Instant) = (0, .now)

    func sendState() {
        if isPlaying, !isLoading, problem == nil, playing != nil {
            if hearsSince == nil { hearsSince = .now }
        } else {
            stopHearing()
            if !isPlaying { writeHeard() }
        }
        host.send(["type": "state", "playing": isPlaying, "loading": isLoading, "problem": problem ?? ""])
        sendClock()
    }

    func sendClock() {
        changed()
        told = (position, .now)
        host.send(["type": "clock", "position": position, "length": length, "runs": isPlaying && !isLoading && problem == nil])
    }

    /// The window counts by itself; it is told when it would be wrong.
    private func sendClockIfNeeded() {
        let counted = told.position + (isPlaying ? (ContinuousClock.now - told.at).milliseconds / 1000 : 0)
        if abs(counted - position) > 0.15 { sendClock() }
    }

    /// The sleep timer (`Sleep.swift`).
    var rest = Rest()
    /// What is kept on the laptop (`Resume.swift`).
    var keeping = Keeping()
    /// What came back when Vela was opened, until something is pressed.
    var left: Left?

    // MARK: The person's other devices (`Devices.swift`)

    /// Who plays. Nil without an account that syncs.
    var rules: PlayingDevice?
    var line = Line()
    /// Names the queue as it is now for the others; nil: it changed since.
    var version: UUID?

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
