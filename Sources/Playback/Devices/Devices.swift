import Foundation
import Observation

/// One queue for all the person's devices, and one of them plays it (0.59.0, `LINUX.md`, syncing 20 to 26). The device that plays tells
/// the others what it does and saves the queue on the server. The others show it, and what is pressed there is passed on to it.
/// The laptop's side of it: `Linux/Core/Devices.swift`.
@MainActor
@Observable
final class Devices {
    typealias Shared = SharedQueue<Song>
    typealias State = DeviceTalk.State<Song>
    typealias Press = DeviceTalk.Press<Song>

    /// With Vela open now.
    private(set) var others: [OtherDevice] = []
    /// Where the music is, if not here: from the tap on, not only once it is there.
    private(set) var shown: OtherDevice?

    private struct Line {
        var devices: [String: OtherDevice] = [:]
        /// Everyone who was there.
        var names: [String: OtherDevice] = [:]

        /// What the device that plays said last, and when.
        var state: (words: State, at: ContinuousClock.Instant)?
        /// How often something was heard from it.
        var heard = 0
        var queue: (version: UUID, queue: Shared)?
        var pieces: (version: UUID, data: [Int: String])?
        /// It came before its queue.
        var take: DeviceTalk.Take?
        /// Something was passed on: words from before it don't count, and without an answer the screen shows what was.
        var passed: (number: Int, above: Int)?
        var passes = 0
        /// Counts who was seen, and each time the line was closed.
        var sights = 0

        /// The song, loaded here silently in case the music comes here (26).
        var loaded: (entry: UUID, isReady: Bool)?
        var unloading: Task<Void, Never>?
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

    @ObservationIgnored private var line = Line()
    @ObservationIgnored private var rules: PlayingDevice?
    /// The name of the queue as it is here.
    @ObservationIgnored private var named: (version: UUID, contents: QueueContents)?
    /// The song the adopted queue was at.
    @ObservationIgnored private var adoptedEntry: UUID?
    /// Play was pressed before it was known who this is.
    @ObservationIgnored private var early: Date?
    @ObservationIgnored private var wasPlaying = false
    @ObservationIgnored private var isAdopting = false
    /// Play on the lock screen: asks the other device first.
    @ObservationIgnored private var fetching: Task<Void, Never>?

    @ObservationIgnored private weak var player: (any DevicePlayer)?
    @ObservationIgnored private let note: @MainActor (String) -> Void
    @ObservationIgnored var speak: @MainActor (@escaping @Sendable () -> [LiveLine.Words]) -> Void = { _ in }
    @ObservationIgnored var isLineOpen: @MainActor () -> Bool = { false }
    /// The line is needed, or no longer.
    @ObservationIgnored var onNeed: @MainActor () -> Void = {}
    /// The line may be dead: finds out, and connects again.
    @ObservationIgnored var wakeLine: @MainActor () -> Void = {}

    private static let answerIn = Duration.seconds(4)
    /// A device that can't be reached for so long doesn't play any more. A short break of its connection isn't shown.
    private static let grace = Duration.seconds(10)
    private static let saveEvery = 30.0
    /// So long the other device may take until it has sound.
    private static let moveIn = Duration.seconds(10)
    /// What was loaded and not used goes.
    private static let keep = Duration.seconds(60)
    /// The way of a message and the start of the sound.
    private static let lag = 0.1

    init(player: any DevicePlayer, note: @escaping @MainActor (String) -> Void) {
        self.player = player
        self.note = { note("Devices: " + $0) }
    }

    /// Another device plays, or stands there paused.
    var isAway: Bool { rules?.other != nil }
    /// Also in the background: the others show what plays here, and the music may be about to come.
    var needsLine: Bool { !isAway && wasPlaying || fetching != nil || line.isComing }
    /// Kept with the queue.
    var start: QueueStart? {
        if let rules { return rules.starter.isEmpty ? nil : QueueStart(device: rules.starter, started: rules.started) }
        return early == nil ? player?.keptStart : nil
    }

    // MARK: Whose iPhone this is

    /// The person's devices, this one's name among them. Once more for each sign-in.
    func begin(as id: UUID) {
        let me = id.uuidString.lowercased()
        guard rules?.me != me, let player else { return }
        rules = PlayingDevice(me: me)
        if let early {
            rules?.start(now: early)
        } else if let kept = player.keptStart, kept.device == me || kept.device.isEmpty {
            // Began here, so nobody else changed it: it counts from when it began. Otherwise the server knows better.
            _ = rules?.stored(by: me, started: kept.started, whilePlaying: false)
        }
        early = nil
        // What is here now isn't a change made here.
        adoptedEntry = player.ownPlay?.place.entry
        if named == nil { named = (UUID(), player.contents) }
    }

    /// Signed out.
    func forget() {
        [line.telling, line.saving, line.resting, line.unloading, fetching].forEach { $0?.cancel() }
        if line.loaded != nil { player?.unload() }
        rules = nil
        line = Line()
        (named, adoptedEntry, early, fetching) = (nil, nil, nil, nil)
        wasPlaying = false
        others = []
        show()
    }

    // MARK: Who plays

    private var second: Double {
        guard let (state, at) = line.state else { return 0 }
        guard state.isPlaying, !state.isLoading, state.problem == nil else { return state.place.position }
        let now = state.place.position + DeviceTalk.seconds(since: at)
        return state.length > 0 ? min(now, max(state.length, state.place.position)) : now
    }

    private func device(_ id: String) -> OtherDevice { line.names[id] ?? OtherDevice(id: id, kind: .laptop, name: "Laptop") }

    private func show() {
        let new = line.goesTo.map(device) ?? (line.isComing ? nil : rules?.other.map(device))
        if new != shown { shown = new }
    }

    /// The music goes on there; here it stops as soon as that device says so.
    func handOver(to device: String) {
        guard let rules, rules.other != device, line.goesTo != device, line.devices[device] != nil, let place, let own = player?.ownPlay else { return }
        if line.isComing { endMove() }
        let plays = isAway ? line.state?.words.isPlaying ?? false : own.isPlaying
        if plays {
            line.goesTo = device
            giveUpLater()
            show()
        }
        note("goes to \(self.device(device).name)")
        send(to: device, DeviceTalk.Take(to: device, started: rules.started, version: name(), place: place, plays: plays))
    }

    private func send(to device: String, _ take: DeviceTalk.Take) {
        guard let me = rules?.me, let queue = player?.sharedQueue else { return }
        let version = name()
        speak { Self.pieces(queue, version, to: device, from: me) + [LiveLine.Words(DeviceTalk.Take.event, take)].compactMap { $0 } }
    }

    private func say(_ event: String, _ words: some Encodable & Sendable) {
        speak { [LiveLine.Words(event, words)].compactMap { $0 } }
    }

    // MARK: Moving without silence (26)

    /// The list of devices opened here.
    func prepareAll() {
        guard let rules, !line.devices.isEmpty else { return }
        if isAway { load() } else if player?.ownPlay?.isPlaying == true { say(DeviceTalk.Prepare.event, DeviceTalk.Prepare(device: rules.me)) }
    }

    /// Loads the song that plays on the other device, silently.
    private func load() {
        guard isAway, let player, let state = line.state?.words, state.isPlaying, state.problem == nil else { return }
        let entry = state.place.entry
        guard line.loaded?.entry != entry else { return }
        line.unloading?.cancel()
        line.loaded = (entry, false)
        player.load(at: { [weak self] in self?.second ?? 0 }) { [weak self] isReady in
            guard let self, line.loaded?.entry == entry else { return }
            guard isReady else {
                unload()
                return endMove()
            }
            line.loaded?.isReady = true
            goOnComing()
            guard line.loaded != nil else { return }
            line.unloading = Task {
                try? await Task.sleep(for: Self.keep)
                if !Task.isCancelled { self.unload() }
            }
        }
    }

    private func unload() {
        guard line.loaded != nil else { return }
        line.unloading?.cancel()
        line.loaded = nil
        player?.unload()
    }

    /// From the other device to this one: "This iPhone" in the list, or play on the lock screen, which plays also what is paused there.
    func come(plays: Bool = false) {
        if line.goesTo != nil, !isAway { return stayHere() }
        guard isAway, !line.isComing, let state = line.state?.words else { return }
        line.goesTo = nil
        guard state.isPlaying else { return takeHere(plays: plays) }
        line.isComing = true
        giveUpLater()
        show()
        onNeed()
        goOnComing()
    }

    /// What is missing until the music can be here: the song's sound and the queue.
    private func goOnComing() {
        guard line.isComing, isAway, let player, let state = line.state?.words else { return }
        guard state.isPlaying else { return takeHere(plays: false) }
        guard let loaded = line.loaded, loaded.entry == state.place.entry else { return load() }
        guard loaded.isReady, isHere(state.version) else { return }
        let place = placeNow(), seconds = min(second + Self.lag, max(state.length, 0))
        begin()
        // The others have this queue: they needn't wait for it.
        line.toldVersion = state.version
        line.loaded = nil
        line.unloading?.cancel()
        player.playLoaded(at: seconds, place)
        note("the music is here")
        ended()
    }

    /// Paused there, paused here.
    private func takeHere(plays: Bool) {
        let place = placeNow(), seconds = second
        begin()
        unload()
        if plays { player?.playHere(at: seconds, place) } else { player?.standHere(at: seconds, place) }
        ended()
    }

    /// From now on it is this iPhone that plays.
    private func begin(above: Int = 0) {
        rules?.start(now: .now, above: above)
        (line.isComing, line.goesTo, line.passed) = (false, nil, nil)
        line.resting?.cancel()
    }

    private func ended() {
        show()
        onNeed()
        changed()
    }

    /// What the other device said last, counted on until now.
    private func placeNow() -> QueuePlace? {
        guard let (state, at) = line.state else { return nil }
        var place = state.place
        place.position = second
        if state.isPlaying, !state.isLoading, state.problem == nil { place.heard = place.heard.map { $0 + DeviceTalk.seconds(since: at) } }
        return place
    }

    /// The music was sent away and isn't there yet.
    private func stayHere() {
        guard let device = line.goesTo, let me = rules?.me else { return }
        begin()
        say(DeviceTalk.Stay.event, DeviceTalk.Stay(to: device, device: me))
        ended()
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
        if tells, line.isComing, let rules, let other = rules.other { say(DeviceTalk.Stay.event, DeviceTalk.Stay(to: other, device: rules.me)) }
        note("not moved")
        (line.isComing, line.goesTo) = (false, nil)
        show()
        onNeed()
    }

    /// The other device is closed, away, or paused for long: play now plays here (22).
    private func leaveOther() {
        guard isAway else { return }
        let place = placeNow(), seconds = second
        note("\(shown?.name ?? "the other one") is gone")
        rules?.leave()
        (line.passed, line.isComing, line.goesTo) = (nil, false, nil)
        line.resting?.cancel()
        unload()
        player?.standHere(at: seconds, place)
        show()
        onNeed()
    }

    // MARK: Play on the lock screen

    /// The music comes from the other device to this iPhone (Nikola, 26 Dec 2026). The iPhone may have slept: first it asks
    /// where the music is by now. False: nobody else plays.
    func fetch() -> Bool {
        guard fetching == nil, !line.isComing else { return true }
        // Asleep, and there is another device: the music may have gone on there since.
        guard isAway || rules != nil && !isLineOpen() && !line.names.isEmpty else { return false }
        player?.stayAwake(true)
        let heard = line.heard, limit = isAway ? 40 : 20
        fetching = Task {
            wakeLine()
            onNeed()
            ask()
            var waited = 0
            while !Task.isCancelled, line.heard == heard, waited < limit {
                try? await Task.sleep(for: .milliseconds(100))
                waited += 1
                // The line was dead, and is there again only now.
                if waited == 25 { ask() }
            }
            guard !Task.isCancelled else { return }
            if isAway, line.heard == heard { leaveOther() }
            if isAway {
                come(plays: true)
            } else if player?.ownPlay?.isPlaying == false {
                player?.goOn()
            }
            fetching = nil
            while line.isComing { try? await Task.sleep(for: .milliseconds(200)) }
            player?.stayAwake(false)
            onNeed()
        }
        return true
    }

    // MARK: Passing on

    /// True: another device does it.
    func passes(_ button: Press.Button, entry: UUID? = nil, place: Int? = nil, seconds: Double? = nil, songs: [Song]? = nil) -> Bool {
        guard let to = rules?.other else { return false }
        if let songs {
            // Many fit into one message only in parts.
            let parts = stride(from: 0, to: songs.count, by: 300).map { Press(to: to, button: button, songs: Array(songs[$0..<min($0 + 300, songs.count)])) }
            speak { parts.compactMap { LiveLine.Words(Press.event, $0) } }
        } else {
            say(Press.event, Press(to: to, button: button, entry: entry, place: place, seconds: seconds))
        }
        waitForAnswer(above: 0)
        return true
    }

    /// Another queue was chosen here and stands in the player: the other device plays it (Nikola, 26 Dec 2026).
    func passQueue() {
        guard let rules, let to = rules.other, let own = player?.ownPlay else { return }
        if line.isComing { endMove() }
        unload()
        send(to: to, DeviceTalk.Take(to: to, started: rules.started, version: name(), place: QueuePlace(entry: own.place.entry, position: 0), plays: true))
        waitForAnswer(above: rules.started)
    }

    private func waitForAnswer(above: Int) {
        line.passes += 1
        let number = line.passes
        line.passed = (number, above)
        Task {
            try? await Task.sleep(for: Self.answerIn)
            guard line.passed?.number == number else { return }
            note("no answer")
            line.passed = nil
            showState()
            wakeLine()
            ask()
        }
    }

    private func pressed(_ press: Press) {
        guard let rules, press.to == rules.me, !isAway else { return }
        note("\(press.button.rawValue) was pressed there")
        player?.press(press)
        // Also when nothing changed.
        tellOthers()
    }

    // MARK: The line

    func hear(_ event: LiveLine.Event) {
        switch event {
        case .joined:
            line.toldVersion = nil
            Task {
                ask()
                await fetchQueue()
                changed()
            }
        case .broken: see([:])
        case .news: break
        case let .devices(devices): see(devices)
        case let .talk(event, data): hear(event, data)
        }
    }

    /// Vela is open again, or was closed for others. Who can't be reached from now on doesn't play.
    func lineStarts() { see([:]) }

    /// The iPhone goes to sleep: what the other device plays stays on the screen until Vela is opened again.
    func lineStops() {
        line.devices = [:]
        line.sights += 1
        others = []
        (line.isComing, line.goesTo) = (false, nil)
        unload()
        show()
    }

    private func ask() {
        guard let me = rules?.me else { return }
        say(DeviceTalk.Ask.event, DeviceTalk.Ask(device: me))
    }

    private func see(_ devices: [String: OtherDevice]) {
        line.devices = devices
        line.sights += 1
        line.names.merge(devices) { $1 }
        let sorted = devices.values.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        if others != sorted { others = sorted }
        show()
        guard let gone = rules?.other, devices[gone] == nil else { return }
        let sight = line.sights
        Task {
            try? await Task.sleep(for: Self.grace)
            if line.sights == sight, rules?.other == gone, fetching == nil { leaveOther() }
        }
    }

    private func hear(_ event: String, _ data: Data) {
        func words<Words: Decodable>(_ type: Words.Type) -> Words? {
            let words = try? JSONDecoder().decode(type, from: data)
            if words == nil { note("\(event) can't be read") }
            return words
        }
        switch event {
        case State.event: words(State.self).map(heard)
        case DeviceTalk.Queue.event: words(DeviceTalk.Queue.self).map(heard)
        case DeviceTalk.Take.event: words(DeviceTalk.Take.self).map(take)
        case Press.event: words(Press.self).map(pressed)
        case DeviceTalk.Prepare.event: load()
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
        guard let rules, let player else { return }
        if let passed = line.passed, state.device == rules.other, passed.above > 0, state.started <= passed.above { return }
        // Asked before: the rules can't be read while they change.
        let plays = !isAway && player.ownPlay?.isPlaying == true
        let answer = self.rules?.heard(from: state.device, started: state.started, isPlaying: state.isPlaying, rested: state.rested, whilePlaying: plays)
        switch answer {
        case .object:
            line.toldVersion = nil
            tellOthers(anyway: true)
        case .follow:
            line.state = (state, .now)
            line.heard += 1
            line.passed = nil
            if line.goesTo == state.device { line.goesTo = nil }
            wasPlaying = false
            showState()
            // Paused for so long that play plays here.
            if !isAway { player.standHere(at: second, placeNow()) }
            if self.rules?.other != rules.other {
                note("\(self.rules?.other.map { device($0).name } ?? "this iPhone") plays")
                onNeed()
            }
            show()
            waitForRest(state)
        case .nothing, nil: break
        }
    }

    private func waitForRest(_ state: State) {
        line.resting?.cancel()
        guard let device = rules?.other, !state.isPlaying else { return }
        line.resting = Task {
            try? await Task.sleep(for: .seconds(PlayingDevice.rest - (state.rested ?? 0)))
            if !Task.isCancelled, rules?.other == device { leaveOther() }
        }
    }

    /// The queue on the screen is the one with this name.
    private func isHere(_ version: UUID) -> Bool { named?.version == version && named?.contents == player?.contents }

    /// The screen shows what was heard last.
    private func showState() {
        guard let (state, at) = line.state, let player else { return }
        if !isHere(state.version) {
            if let queue = line.queue, queue.version == state.version {
                adopt(queue.queue, state.version, at: state.place.entry)
            } else {
                // Only the song until its queue is here.
                let old = player.sharedQueue
                adopt(Shared(entries: [.init(id: state.place.entry, song: state.song, source: .list)], original: [state.place.entry], isList: old.isList,
                             isShuffled: old.isShuffled, repeats: old.repeats), nil, at: state.place.entry)
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    if line.state?.words.version == state.version, !isHere(state.version), rules?.other == state.device { ask() }
                }
            }
        }
        adoptedEntry = state.place.entry
        player.follow(AwayPlay(isPlaying: state.isPlaying, isLoading: state.isLoading, problem: state.problem, position: state.place.position, at: at,
                               length: state.length), at: state.place.entry)
        if let loaded = line.loaded, loaded.entry != state.place.entry, !line.isComing { unload() }
        goOnComing()
    }

    /// `version` nil: it isn't the whole queue.
    private func adopt(_ queue: Shared, _ version: UUID?, at entry: UUID) {
        guard let player else { return }
        isAdopting = true
        player.adopt(queue, at: entry)
        isAdopting = false
        adoptedEntry = entry
        named = (version ?? UUID(), player.contents)
    }

    private func heard(_ piece: DeviceTalk.Queue) {
        guard piece.to == nil || piece.to == rules?.me else { return }
        if line.pieces?.version != piece.version { line.pieces = (piece.version, [:]) }
        line.pieces?.data[piece.piece] = piece.data
        guard let all = line.pieces?.data, all.count == piece.pieces else { return }
        line.pieces = nil
        guard let shared = Self.unpack((0..<piece.pieces).compactMap { all[$0] }.joined()) else { return note("the queue can't be read") }
        line.queue = (piece.version, shared)
        if let waiting = line.take, waiting.version == piece.version { return take(waiting) }
        if isAway, line.passed?.above ?? 0 == 0, line.state?.words.version == piece.version { showState() }
    }

    /// The music goes on here.
    private func take(_ take: DeviceTalk.Take) {
        guard take.to == rules?.me, let player else { return }
        // The song plays on elsewhere until it has sound here.
        if take.plays, isAway, let state = line.state?.words, state.isPlaying, state.place.entry == take.place.entry {
            line.take = nil
            return come()
        }
        guard let queue = line.queue, queue.version == take.version else { return line.take = take }
        guard queue.queue.entries.contains(where: { $0.id == take.place.entry }) else { return line.take = nil }
        line.take = nil
        unload()
        begin(above: take.started)
        adopt(queue.queue, queue.version, at: take.place.entry)
        note("the music comes here")
        if take.plays { player.playHere(at: take.place.position, take.place) } else { player.standHere(at: take.place.position, take.place) }
        ended()
    }

    // MARK: Telling the others

    private var place: QueuePlace? {
        // The play belongs to the device that has the sound.
        isAway ? placeNow() : player?.ownPlay?.place
    }

    /// The name of the queue as it is now.
    private func name() -> UUID {
        let contents = player?.contents ?? QueueContents()
        if let named, named.contents == contents { return named.version }
        let new = UUID()
        named = (new, contents)
        return new
    }

    nonisolated private static func pack(_ queue: Shared) -> String { LibraryParcel.pack("queue", (try? JSONEncoder().encode(queue)) ?? Data()) }

    nonisolated private static func unpack(_ text: String) -> Shared? {
        LibraryParcel.unpack("queue", text).flatMap { try? JSONDecoder().decode(Shared.self, from: $0) }.flatMap { $0.entries.isEmpty ? nil : $0 }
    }

    nonisolated private static func pieces(_ queue: Shared, _ version: UUID, to device: String?, from me: String) -> [LiveLine.Words] {
        let pieces = DeviceTalk.pieces(of: pack(queue))
        return pieces.enumerated().compactMap {
            LiveLine.Words(DeviceTalk.Queue.event, DeviceTalk.Queue(device: me, to: device, version: version, piece: $0, pieces: pieces.count, data: $1))
        }
    }

    /// Something is another now: the others hear it at once, the server after a moment.
    func changed() {
        guard let player, !isAway, !isAdopting else { return }
        let own = player.ownPlay, plays = own?.isPlaying == true
        if plays != wasPlaying {
            wasPlaying = plays
            if plays {
                // Play was pressed here.
                if rules == nil { early = .now } else if line.goesTo == nil { rules?.start(now: .now) }
            }
            onNeed()
        }
        guard let rules, let own else { return }
        if rules.starter != rules.me {
            // The queue of a device that is away was changed here.
            guard own.place.entry != adoptedEntry || named?.contents != player.contents else { return }
            self.rules?.start(now: .now)
        }
        tellOthers()
        saveSoon()
    }

    /// Not more often than four times a second. `anyway`: someone asked who isn't in the list yet.
    private func tellOthers(anyway: Bool = false) {
        guard isLineOpen(), anyway || !line.devices.isEmpty, line.telling == nil else { return }
        let pause = max(0.03, 0.25 - DeviceTalk.seconds(since: line.toldAt))
        line.telling = Task {
            try? await Task.sleep(for: .seconds(pause))
            guard !Task.isCancelled else { return }
            line.telling = nil
            line.toldAt = .now
            guard let rules, rules.starter == rules.me, !isAway, let player, let own = player.ownPlay else { return }
            let version = name(), me = rules.me
            let queue = line.toldVersion == version ? nil : player.sharedQueue
            line.toldVersion = version
            let state = State(device: me, started: rules.started, version: version, song: own.song, place: own.place, length: own.length,
                              isPlaying: own.isPlaying, isLoading: own.isLoading, problem: own.problem,
                              rested: own.isPlaying ? nil : own.pausedSince.map { max(-$0.timeIntervalSinceNow, 0) } ?? 0)
            speak { (queue.map { Self.pieces($0, version, to: nil, from: me) } ?? []) + [LiveLine.Words(State.event, state)].compactMap { $0 } }
        }
    }

    // MARK: The queue on the server

    func savePlaceIfDue() {
        guard !isAway, let own = player?.ownPlay else { return }
        if abs(own.place.position - (line.savedPlace?.position ?? 0)) >= Self.saveEvery { saveSoon() }
    }

    private func saveSoon(after seconds: Double = 2) {
        guard line.saving == nil else { return }
        line.saving = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            line.saving = nil
            await save()
        }
    }

    /// Only the device that plays saves.
    func save() async {
        guard let rules, rules.starter == rules.me, !isAway, let player, let place else { return }
        let version = name(), isWhole = version != line.savedVersion
        guard isWhole || place.entry != line.savedPlace?.entry || abs(place.position - (line.savedPlace?.position ?? 0)) >= 1 else { return }
        let words = String(decoding: (try? JSONEncoder().encode(place)) ?? Data(), as: UTF8.self), queue = isWhole ? player.sharedQueue : nil
        let data = await Task.detached(priority: .utility) { queue.map(Self.pack) }.value
        do throws(ServerProblem) {
            let call = ServerCall.saveQueue(device: rules.me, started: rules.started, version: version, data: data, place: words)
            let answer = try await AccountServer.shared.send(call, for: Int.self)
            guard self.rules?.me == rules.me else { return }
            if answer == rules.started {
                (line.savedVersion, line.savedPlace) = (version, place)
            } else if answer == 0 {
                line.savedVersion = nil
                saveSoon()
            } else if self.player?.ownPlay?.isPlaying == true, !isAway {
                // Play was pressed later on a device that isn't there now. This one plays.
                self.rules?.start(now: .now, above: answer)
                changed()
            }
        } catch {
            note("the queue isn't saved: \(error)")
        }
    }

    /// Where the music stopped last, on any device (20).
    private func fetchQueue() async {
        do throws(ServerProblem) {
            // The songs only if they are needed: this is asked each time Vela is opened.
            guard let age = try await AccountServer.shared.send(.queueAge, for: [ServerQueueAge].self).first,
                  let before = rules, !isAway, (age.started, age.device) > (before.started, before.starter) else { return }
            guard let saved = try await AccountServer.shared.send(.queue, for: [ServerQueue].self).first else { return }
            let shared = await Task.detached(priority: .userInitiated) { Self.unpack(saved.data) }.value
            guard let shared, let place = try? JSONDecoder().decode(QueuePlace.self, from: Data(saved.place.utf8)),
                  shared.entries.contains(where: { $0.id == place.entry }), let player else { return }
            let plays = player.ownPlay?.isPlaying == true
            guard rules?.stored(by: saved.device, started: saved.started, whilePlaying: plays) == true else { return }
            adopt(shared, saved.version, at: place.entry)
            (line.savedVersion, line.savedPlace) = (saved.version, place)
            player.standHere(at: place.position, place)
            note("the queue came from the account")
        } catch {
            note("no queue: \(error)")
        }
    }
}
