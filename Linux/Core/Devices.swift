import Foundation

/// One queue for all the person's devices, and one of them plays it (LINUX.md, syncing 20 to 24). The device that plays tells the
/// others what it does and saves the queue on the server. The others show it, and what is pressed there is passed on to it.
extension Engine {
    typealias Shared = SharedQueue<Song>
    typealias State = DeviceTalk.State<Song>
    typealias Press = DeviceTalk.Press<Song>

    struct Line {
        var isOpen = false
        /// Who is there now.
        var devices: [String: OtherDevice] = [:]
        /// Everyone who was there.
        var names: [String: OtherDevice] = [:]

        /// What the device that plays said last, and when.
        var state: (words: State, at: ContinuousClock.Instant)?
        var queue: (version: UUID, queue: Shared)?
        var pieces: (version: UUID, data: [Int: String])?
        /// It came before its queue.
        var take: DeviceTalk.Take?
        /// Something was passed on: words from before it don't count, and without an answer the window shows what was.
        var passed: (number: Int, above: Int)?
        var passes = 0

        /// The song, loaded here silently in case the music comes here (26).
        var prepared: (entry: UUID, video: String, link: LinkSource.Link, number: Int64, isReady: Bool)?
        var preparing: Task<Void, Never>?
        /// The entry its link is asked for.
        var prepares: UUID?
        /// The music comes here as soon as there is sound; until then it goes on there.
        var isComing = false
        /// It was sent there; until that device has sound it goes on where it is.
        var goesTo: String?
        var moves = 0

        var telling: Task<Void, Never>?
        var toldAt = ContinuousClock.now
        var toldVersion: UUID?
        var saving: Task<Void, Never>?
        var savedVersion: UUID?
        var savedPlace: QueuePlace?
        var resting: Task<Void, Never>?
    }

    private static let answerIn = Duration.seconds(4)
    /// A device that can't be reached for so long doesn't play any more. A short break of its connection isn't shown.
    private static let grace = Duration.seconds(10)
    private static let saveEvery = 30.0
    /// So long the other device may take until it has sound.
    private static let moveIn = Duration.seconds(10)
    /// What was prepared and not used goes.
    private static let keep = Duration.seconds(60)
    /// The way of a message and the start of the sound.
    private static let lag = 0.1

    // MARK: Who plays

    var other: OtherDevice? { rules?.other.map { line.names[$0] ?? OtherDevice(id: $0, kind: .phone, name: "iPhone") } }

    /// The second that plays now, wherever it does.
    private var second: Double {
        guard rules?.other != nil, isPlaying, !isLoading, problem == nil else { return position }
        return min(told.position + (ContinuousClock.now - told.at).milliseconds / 1000, max(length, told.position))
    }

    /// The one the window names: from the click on, not only once the music is there.
    var shownDevice: OtherDevice? { line.goesTo.flatMap { line.names[$0] } ?? (line.isComing ? nil : other) }

    private func sendDevice() { host.send(["type": "device", "name": shownDevice?.name ?? "", "kind": shownDevice?.kind.rawValue ?? ""]) }

    func otherDevices() -> [[String: Any]] {
        line.devices.values.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
            .map { ["name": "device:" + $0.id, "text": $0.name, "kind": $0.kind.rawValue, "chosen": $0.id == shownDevice?.id] }
    }

    /// An output of the laptop, or another device.
    func choose(_ name: String) {
        if name.hasPrefix("device:") {
            handOver(to: String(name.dropFirst(7)))
        } else {
            sound?.setOutput(name)
            if rules?.other != nil { come() } else if line.goesTo != nil { stayHere() }
            sendOutputs()
        }
    }

    /// The music goes on there; here it stops as soon as that device says so.
    private func handOver(to device: String) {
        guard let rules, rules.other != device, line.goesTo != device, line.devices[device] != nil, let place = place() else { return }
        line.isComing = false
        if isPlaying {
            line.goesTo = device
            giveUpLater()
            sendDevice()
        }
        send(to: device, DeviceTalk.Take(to: device, started: rules.started, version: named(), place: place, plays: isPlaying))
    }

    private func send(to device: String, _ take: DeviceTalk.Take) {
        let me = rules?.me ?? "", pieces = pieces(to: device, from: me)
        Task {
            for piece in pieces { await Voice.shared.say(DeviceTalk.Queue.event, piece) }
            await Voice.shared.say(DeviceTalk.Take.event, take)
        }
    }

    // MARK: Moving without silence (26)

    /// The list of devices opened here.
    func prepareAll() {
        guard let rules, !line.devices.isEmpty, isPlaying else { return }
        Task { await Voice.shared.say(DeviceTalk.Prepare.event, DeviceTalk.Prepare(device: rules.me)) }
        prepare()
    }

    /// Loads the song that plays on the other device, silently.
    private func prepare() {
        guard rules?.other != nil, let state = line.state?.words, state.isPlaying, state.problem == nil else { return }
        let entry = state.place.entry, video = state.song.videoID
        guard line.prepared?.entry != entry, line.prepares != entry else { return }
        forgetSounds()
        sound?.stop()
        line.prepares = entry
        line.preparing = Task {
            let link = await links.linkAhead(for: video)
            guard !Task.isCancelled else { return }
            line.prepares = nil
            guard rules?.other != nil, line.state?.words.place.entry == entry else { return }
            guard let link else { return endMove() }
            sound?.setPaused(true)
            guard let number = sound?.play(link, at: second) else { return endMove() }
            line.prepared = (entry, video, link, number, false)
            try? await Task.sleep(for: Self.keep)
            if !Task.isCancelled, line.prepared?.number == number { unprepare() }
        }
    }

    private func unprepare() {
        guard line.prepared != nil || line.preparing != nil else { return }
        forgetSounds()
        line.preparing = nil
        sound?.stop()
    }

    func isPrepared() {
        guard line.prepared?.isReady == false else { return }
        line.prepared?.isReady = true
        Log.write("devices: prepared")
        goOnComing()
    }

    func prepareFailed(refused: Bool) {
        guard let video = line.prepared?.video else { return }
        unprepare()
        endMove()
        Task { await links.drop(video, refused: refused) }
    }

    /// From the other device to this one.
    private func come() {
        guard !line.isComing, let state = line.state?.words else { return }
        line.goesTo = nil
        guard state.isPlaying else { return takeHere() }
        line.isComing = true
        giveUpLater()
        sendDevice()
        goOnComing()
    }

    /// What is missing until the music can be here: the song's sound and the queue.
    private func goOnComing() {
        guard line.isComing, let state = line.state?.words, rules?.other != nil else { return }
        guard state.isPlaying else { return takeHere() }
        guard let prepared = line.prepared, prepared.entry == state.place.entry else { return prepare() }
        guard prepared.isReady, version == state.version, current?.id == prepared.entry else { return }
        let seconds = min(second + Self.lag, max(length, 0))
        rules?.start(now: .now)
        (line.isComing, line.prepared, line.passed) = (false, nil, nil)
        line.preparing?.cancel()
        line.resting?.cancel()
        // The others have this queue: they needn't wait for it.
        line.toldVersion = version
        goOn(with: placeNow())
        (playing, link, ready, isRelinked) = (prepared.number, prepared.link, nil, false)
        (position, startAt, isLoading, problem) = (seconds, 0, false, nil)
        turn += 1
        sound?.seek(to: seconds)
        setPlaying(true)
        Log.write("devices: the sound is here")
        sendDevice()
    }

    /// What the other device said last, counted on until now.
    private func placeNow() -> QueuePlace? {
        guard let (state, at) = line.state else { return nil }
        var place = state.place
        place.position = second
        if state.isPlaying, !state.isLoading { place.heard = place.heard.map { $0 + (ContinuousClock.now - at).milliseconds / 1000 } }
        return place
    }

    /// The music was sent away and isn't there yet.
    private func stayHere() {
        guard let device = line.goesTo, let rules else { return }
        line.goesTo = nil
        self.rules?.start(now: .now)
        Task { await Voice.shared.say(DeviceTalk.Stay.event, DeviceTalk.Stay(to: device, device: rules.me)) }
        changed()
        sendDevice()
    }

    private func giveUpLater() {
        line.moves += 1
        let move = line.moves
        Task {
            try? await Task.sleep(for: Self.moveIn)
            if line.moves == move { endMove() }
        }
    }

    /// It didn't come about: the music is where it was.
    private func endMove(tells: Bool = true) {
        guard line.isComing || line.goesTo != nil else { return }
        // It may have been sent from there.
        if tells, line.isComing, let rules, let other = rules.other {
            Task { await Voice.shared.say(DeviceTalk.Stay.event, DeviceTalk.Stay(to: other, device: rules.me)) }
        }
        Log.write("devices: not moved")
        (line.isComing, line.goesTo) = (false, nil)
        sendDevice()
    }

    /// Paused there, paused here.
    private func takeHere() {
        let seconds = second
        rules?.start(now: .now)
        line.isComing = false
        goOn(with: line.state?.words.place)
        unprepare()
        rest(at: seconds)
        sendDevice()
    }

    /// The song counts as heard once, also when it moves.
    func goOn(with place: QueuePlace?) {
        guard let place, let play = place.play, place.entry == current?.id else { return logged = nil }
        logged = Logged(id: play, entry: place.entry, seconds: place.heard ?? 0, written: place.heard ?? 0)
    }

    /// The song stands here, paused.
    private func rest(at seconds: Double) {
        (position, startAt, isPlaying, isLoading, problem) = (seconds, seconds, false, false, nil)
        sendState()
    }

    /// The other device is closed, away, or paused for long: play now plays here (22).
    private func leaveOther() {
        guard rules?.other != nil else { return }
        let seconds = second
        goOn(with: placeNow())
        rules?.leave()
        unprepare()
        (line.passed, line.isComing, line.goesTo) = (nil, false, nil)
        line.resting?.cancel()
        rest(at: seconds)
        sendDevice()
    }

    func forgetDevices() {
        [line.telling, line.saving, line.resting, line.preparing].forEach { $0?.cancel() }
        rules = nil
        line = Line()
        sendDevice()
    }

    /// Play was pressed here, or the queue of a device that is away was changed here.
    func claim(_ input: Input, _ wasPlaying: Bool) {
        touch(input)
        guard let rules, rules.other == nil, current != nil else { return }
        let isNew: Bool
        switch input {
        case .play, .playList: isNew = true
        case .add, .toggle, .next, .previous, .retry, .seek, .jump, .move, .remove, .clear, .shuffle, .repeats:
            isNew = rules.starter != rules.me || isPlaying && !wasPlaying
        default: isNew = false
        }
        guard isNew else { return }
        self.rules?.start(now: .now)
        changed()
    }

    // MARK: Passing on

    /// True: another device does it.
    func passOn(_ input: Input) -> Bool {
        guard let rules, let to = rules.other else { return false }
        func press(_ button: Press.Button, entry: UUID? = nil, place: Int? = nil, seconds: Double? = nil) {
            Task { await Voice.shared.say(Press.event, Press(to: to, button: button, entry: entry, place: place, seconds: seconds)) }
        }
        var above = 0
        switch input {
        case .volume, .mute: return true
        case .play, .playList:
            if case let .play(song) = input { lineUp(song) }
            if case let .playList(songs, place, shuffles) = input, !lineUp(songs, from: place, shuffles: shuffles) { return true }
            guard let current else { return true }
            above = rules.started
            (position, length, problem, isLoading, isPlaying) = (0, current.song.durationSeconds ?? 0, nil, true, true)
            turn += 1
            show(current)
            sendState()
            sendQueue()
            send(to: to, DeviceTalk.Take(to: to, started: above, version: named(), place: QueuePlace(entry: current.id, position: 0), plays: true))
        case let .add(songs):
            // Many fit into one message only in parts.
            Task {
                for start in stride(from: 0, to: songs.count, by: 300) {
                    await Voice.shared.say(Press.event, Press(to: to, button: .add, songs: Array(songs[start..<min(start + 300, songs.count)])))
                }
            }
        case .toggle:
            guard current != nil else { return true }
            if problem != nil {
                press(.retry)
            } else {
                press(isPlaying ? .pause : .play)
                position = second
                isPlaying.toggle()
                sendState()
            }
        case .next: press(.next)
        case .previous: press(.previous)
        case .retry: press(.retry)
        case let .seek(seconds):
            press(.seek, seconds: seconds)
            position = min(max(seconds, 0), max(length, 0))
            sendClock()
        case let .jump(id): press(.jump, entry: id)
        case let .move(id, place): press(.move, entry: id, place: place)
        case let .remove(id): press(.remove, entry: id)
        case .clear: press(.clear)
        case .shuffle: press(.shuffle)
        case .repeats: press(.repeats)
        default: return false
        }
        line.passes += 1
        let number = line.passes
        line.passed = (number, above)
        Task {
            try? await Task.sleep(for: Self.answerIn)
            guard line.passed?.number == number else { return }
            Log.write("devices: no answer")
            line.passed = nil
            showState()
            sendQueue()
            sendModes()
            await ask()
        }
        return true
    }

    private func pressed(_ press: Press) {
        guard let rules, press.to == rules.me, rules.other == nil else { return }
        let input: Input? = switch press.button {
        case .play: isPlaying ? nil : .toggle
        case .pause: isPlaying ? .toggle : nil
        case .next: .next
        case .previous: .previous
        case .retry: .retry
        case .seek: press.seconds.map { .seek($0) }
        case .jump: press.entry.map { .jump($0) }
        case .move: press.entry.flatMap { id in press.place.map { .move(id, to: $0) } }
        case .remove: press.entry.map { .remove($0) }
        case .clear: .clear
        case .shuffle: .shuffle
        case .repeats: .repeats
        case .add: press.songs.map { .add($0) }
        }
        Log.write("devices: \(press.button.rawValue) was pressed there")
        if let input {
            let wasPlaying = isPlaying
            act(on: input)
            claim(input, wasPlaying)
        }
        // Also when nothing changed.
        tellOthers()
    }

    // MARK: The line

    func joined(as me: String) {
        line.isOpen = true
        line.toldVersion = nil
        if rules?.me != me {
            rules = PlayingDevice(me: me)
            if let left {
                // Began here, so nobody else changed it: it counts from when it began. Otherwise the server knows better.
                if left.starter == me { _ = rules?.stored(by: me, started: left.started, whilePlaying: false) }
            } else if current != nil {
                // It began before the line was there.
                rules?.start(now: .now)
            }
        }
        Task {
            await ask()
            await fetchQueue()
            changed()
        }
    }

    private func ask() async {
        guard let me = rules?.me else { return }
        await Voice.shared.say(DeviceTalk.Ask.event, DeviceTalk.Ask(device: me))
    }

    func lineBroke() {
        line.isOpen = false
        see([:])
    }

    func see(_ devices: [String: OtherDevice]) {
        line.devices = devices
        line.names.merge(devices) { $1 }
        guard let gone = rules?.other, devices[gone] == nil else { return }
        Task {
            try? await Task.sleep(for: Self.grace)
            if rules?.other == gone, line.devices[gone] == nil { leaveOther() }
        }
    }

    func hear(_ event: String, _ data: Data) {
        func words<Words: Decodable>(_ type: Words.Type) -> Words? {
            let words = try? JSONDecoder().decode(type, from: data)
            if words == nil { Log.write("devices: \(event) can't be read") }
            return words
        }
        switch event {
        case State.event: words(State.self).map(heard)
        case DeviceTalk.Queue.event: words(DeviceTalk.Queue.self).map(heard)
        case DeviceTalk.Take.event: words(DeviceTalk.Take.self).map(take)
        case Press.event: words(Press.self).map(pressed)
        case DeviceTalk.Prepare.event: prepare()
        case DeviceTalk.Stay.event:
            if words(DeviceTalk.Stay.self)?.to == rules?.me { endMove(tells: false) }
        case DeviceTalk.Ask.event:
            line.toldVersion = nil
            tellOthers(anyway: true)
        case DeviceTalk.Bye.event:
            if let device = words(DeviceTalk.Bye.self)?.device, device == rules?.other { leaveOther() }
        default: break
        }
    }

    // MARK: Hearing the device that plays

    private func heard(_ state: State) {
        guard let rules else { return }
        if let passed = line.passed, state.device == rules.other, passed.above > 0, state.started <= passed.above { return }
        let answer = self.rules?.heard(from: state.device, started: state.started, isPlaying: state.isPlaying, rested: state.rested,
                                       whilePlaying: isPlaying && rules.other == nil)
        switch answer {
        case .object:
            line.toldVersion = nil
            tellOthers(anyway: true)
        case .follow:
            if rules.other == nil { quiet() }
            line.state = (state, .now)
            line.passed = nil
            if line.goesTo == state.device { line.goesTo = nil }
            showState()
            if self.rules?.other == nil { rest(at: position) }
            if self.rules?.other != rules.other {
                Log.write("devices: \(other?.name ?? "this one") plays")
                sendDevice()
            }
            waitForRest(state)
        case .nothing, nil: break
        }
    }

    /// The sound here ends.
    private func quiet() {
        stopHearing()
        writeHeard()
        logged = nil
        loading?.cancel()
        ahead?.cancel()
        waitsForRadio = false
        turn += 1
        forgetSounds()
        sound?.stop()
    }

    private func waitForRest(_ state: State) {
        line.resting?.cancel()
        guard let device = rules?.other, !state.isPlaying else { return }
        line.resting = Task {
            try? await Task.sleep(for: .seconds(PlayingDevice.rest - (state.rested ?? 0)))
            if !Task.isCancelled, rules?.other == device { leaveOther() }
        }
    }

    /// The window shows what was heard last.
    private func showState() {
        guard let (state, at) = line.state else { return }
        if version != state.version {
            if let queue = line.queue, queue.version == state.version {
                adopt(queue.queue, state.version)
            } else {
                // Only the song until its queue is here.
                adopt(Shared(entries: [.init(id: state.place.entry, song: state.song, source: .list)], original: [state.place.entry], isList: isList,
                             isShuffled: isShuffled, repeats: repeats), nil)
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    if line.state?.words.version == state.version, version != state.version, rules?.other == state.device { await ask() }
                }
            }
        }
        let old = index
        index = queue.firstIndex { $0.id == state.place.entry } ?? 0
        if let current, shown != current.id {
            turn += 1
            show(current)
            sendQueue()
        } else if index != old {
            sendQueue()
        }
        let runs = state.isPlaying && !state.isLoading && state.problem == nil
        let seconds = state.place.position + (runs ? (ContinuousClock.now - at).milliseconds / 1000 : 0)
        (position, length, problem) = (state.length > 0 ? min(seconds, state.length) : seconds, state.length, state.problem)
        (isPlaying, isLoading) = (state.isPlaying, state.isLoading)
        sendState()
        if let prepared = line.prepared, prepared.entry != state.place.entry, !line.isComing { unprepare() }
        goOnComing()
    }

    func adopt(_ shared: Shared, _ version: UUID?) {
        queue = shared.entries.map { entry in
            let source: Entry.Source = switch entry.source { case .list: .own; case .userAdded: .added; case .autoplay: .similar }
            return Entry(id: entry.id, song: entry.song, source: source, isPicked: entry.isPicked ?? false)
        }
        (original, isList, isShuffled, repeats, seed) = (shared.original, shared.isList, shared.isShuffled, shared.repeats, shared.seed ?? "")
        index = min(index, max(queue.count - 1, 0))
        filled()
        self.version = version
        // Stars and playlists take songs from there.
        for entry in queue { _ = book.row(entry.song) }
        sendModes()
        sendQueue()
    }

    private func heard(_ piece: DeviceTalk.Queue) {
        guard piece.to == nil || piece.to == rules?.me else { return }
        if line.pieces?.version != piece.version { line.pieces = (piece.version, [:]) }
        line.pieces?.data[piece.piece] = piece.data
        guard let all = line.pieces?.data, all.count == piece.pieces else { return }
        line.pieces = nil
        guard let shared = Self.unpack((0..<piece.pieces).compactMap { all[$0] }.joined()) else { return Log.write("devices: the queue can't be read") }
        line.queue = (piece.version, shared)
        if let waiting = line.take, waiting.version == piece.version { return take(waiting) }
        if rules?.other != nil, line.passed?.above ?? 0 == 0, line.state?.words.version == piece.version { showState() }
    }

    /// The music goes on here.
    private func take(_ take: DeviceTalk.Take) {
        guard take.to == rules?.me else { return }
        // The song plays on elsewhere until it has sound here.
        if take.plays, rules?.other != nil, let state = line.state?.words, state.isPlaying, state.place.entry == take.place.entry {
            line.take = nil
            return come()
        }
        guard let queue = line.queue, queue.version == take.version else { return line.take = take }
        line.take = nil
        line.isComing = false
        quiet()
        adopt(queue.queue, queue.version)
        index = self.queue.firstIndex { $0.id == take.place.entry } ?? 0
        rules?.start(now: .now, above: take.started)
        line.passed = nil
        line.resting?.cancel()
        goOn(with: take.place)
        if take.plays {
            start(at: take.place.position)
        } else {
            pausedAt = .now
            standBy(at: take.place.position)
        }
        sendDevice()
    }

    /// The song at `index` is shown, paused.
    func standBy(at seconds: Double) {
        guard let current else { return }
        length = current.song.durationSeconds ?? 0
        turn += 1
        if shown != current.id { show(current) }
        rest(at: seconds)
        sendQueue()
    }

    // MARK: Telling the others

    func place() -> QueuePlace? {
        guard let current else { return nil }
        // The play belongs to the device that has the sound.
        if rules?.other != nil {
            var place = line.state?.words.place ?? QueuePlace(entry: current.id, position: 0)
            place.position = second
            return place
        }
        var place = QueuePlace(entry: current.id, position: playing == nil ? max(position, startAt) : position)
        if let logged, logged.entry == current.id {
            place.play = logged.id
            place.heard = logged.seconds + (hearsSince.map { (ContinuousClock.now - $0).milliseconds / 1000 } ?? 0)
        }
        return place
    }

    /// The name of the queue as it is now.
    func named() -> UUID {
        if let version { return version }
        let new = UUID()
        version = new
        return new
    }

    func shared() -> Shared {
        Shared(entries: queue.map { entry in
            let source: Shared.Source = switch entry.source { case .own: .list; case .added: .userAdded; case .similar: .autoplay }
            return .init(id: entry.id, song: entry.song, source: source, isPicked: entry.isPicked ? true : nil)
        }, original: original, isList: isList, isShuffled: isShuffled, repeats: repeats, seed: seed.isEmpty ? nil : seed)
    }

    private func pack() -> String { Packing.pack("queue", (try? JSONEncoder().encode(shared())) ?? Data()) }

    private static func unpack(_ text: String) -> Shared? {
        Packing.unpack("queue", text).flatMap { try? JSONDecoder().decode(Shared.self, from: $0) }
    }

    private func pieces(to device: String?, from me: String) -> [DeviceTalk.Queue] {
        let version = named(), pieces = DeviceTalk.pieces(of: pack())
        return pieces.enumerated().map { DeviceTalk.Queue(device: me, to: device, version: version, piece: $0, pieces: pieces.count, data: $1) }
    }

    /// Something is another now: the others hear it at once, the server after a moment.
    func changed() {
        keepSoon()
        guard let rules, rules.starter == rules.me, rules.other == nil else { return }
        tellOthers()
        saveSoon()
    }

    /// Not more often than four times a second. `anyway`: someone asked who isn't in the list yet.
    private func tellOthers(anyway: Bool = false) {
        guard line.isOpen, anyway || !line.devices.isEmpty, line.telling == nil else { return }
        let pause = max(30, 250 - (ContinuousClock.now - line.toldAt).milliseconds)
        line.telling = Task {
            try? await Task.sleep(for: .milliseconds(pause))
            guard !Task.isCancelled else { return }
            line.telling = nil
            line.toldAt = .now
            guard let rules, rules.starter == rules.me, rules.other == nil, let current, let place = place() else { return }
            let version = named()
            let pieces = line.toldVersion == version ? [] : pieces(to: nil, from: rules.me)
            line.toldVersion = version
            let state = State(device: rules.me, started: rules.started, version: version, song: current.song, place: place, length: length,
                              isPlaying: isPlaying, isLoading: isLoading, problem: problem,
                              rested: isPlaying ? nil : (ContinuousClock.now - pausedAt).milliseconds / 1000)
            for piece in pieces { await Voice.shared.say(DeviceTalk.Queue.event, piece) }
            await Voice.shared.say(State.event, state)
        }
    }

    func sayGoodbye() async {
        if let rules, line.isOpen { await Voice.shared.say(DeviceTalk.Bye.event, DeviceTalk.Bye(device: rules.me)) }
    }

    // MARK: The queue on the server

    func savePlaceIfDue() {
        if rules != nil, abs(position - (line.savedPlace?.position ?? 0)) >= Self.saveEvery { saveSoon() }
    }

    private func saveSoon() {
        guard line.saving == nil else { return }
        line.saving = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            line.saving = nil
            await saveQueue()
        }
    }

    /// Only the device that plays saves.
    func saveQueue() async {
        guard let rules, rules.starter == rules.me, rules.other == nil, let place = place() else { return }
        let version = named(), isWhole = version != line.savedVersion
        guard isWhole || place.entry != line.savedPlace?.entry || abs(place.position - (line.savedPlace?.position ?? 0)) >= 1 else { return }
        let words = String(decoding: (try? JSONEncoder().encode(place)) ?? Data(), as: UTF8.self)
        let call = ServerCall.saveQueue(device: rules.me, started: rules.started, version: version, data: isWhole ? pack() : nil, place: words)
        do throws(ServerProblem) {
            let answer = try await AccountServer.shared.send(call, for: Int.self)
            guard self.rules?.me == rules.me else { return }
            if answer == rules.started {
                (line.savedVersion, line.savedPlace) = (version, place)
            } else if answer == 0 {
                line.savedVersion = nil
                saveSoon()
            } else if isPlaying, self.rules?.other == nil {
                // Play was pressed later on a device that isn't there now. This one plays.
                self.rules?.start(now: .now, above: answer)
                changed()
            }
        } catch {
            Log.write("devices: the queue isn't saved: \(error)")
        }
    }

    /// Where the music stopped last, on any device (20).
    private func fetchQueue() async {
        do throws(ServerProblem) {
            guard let saved = try await AccountServer.shared.send(.queue, for: [SavedQueue].self).first, let shared = Self.unpack(saved.data),
                  let place = try? JSONDecoder().decode(QueuePlace.self, from: Data(saved.place.utf8)), !shared.entries.isEmpty,
                  rules?.stored(by: saved.device, started: saved.started, whilePlaying: isPlaying) == true else { return }
            quiet()
            adopt(shared, saved.version)
            index = queue.firstIndex { $0.id == place.entry } ?? 0
            (line.savedVersion, line.savedPlace) = (saved.version, place)
            goOn(with: place)
            standBy(at: place.position)
            pausedAt = .now
        } catch {
            Log.write("devices: no queue: \(error)")
        }
    }
}
