import CVela
import Foundation

// The functions of `VelaCore.h`. `vela_start` comes first and from the main thread, so nothing races for `engine`.
nonisolated(unsafe) private var vela: (engine: Engine, desk: Desk, pages: Pages, account: Account, home: Home, library: Library, book: SongBook, host: Host, first: FirstStart, imports: ImportDesk)?

private func tell(_ input: Engine.Input) { vela?.engine.inputs.yield(input) }

/// Search and the pages live on the main thread; what comes first is done first.
private func onMain(_ work: @escaping @MainActor (Desk, Pages) -> Void) {
    guard let vela else { return }
    Task { @MainActor in work(vela.desk, vela.pages) }
}

@_cdecl("vela_start")
public func start(_ host: UnsafePointer<VelaHost>, _ folder: UnsafePointer<CChar>, _ details: UnsafePointer<CChar>, _ scale: Double) {
    // Search uses the shared session: no cookies, and nothing on the disk.
    URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, diskPath: nil)
    HTTPCookieStorage.shared.cookieAcceptPolicy = .never
    let host = Host(host: host.pointee), book = SongBook(scale: scale), folder = URL(filePath: String(cString: folder))
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    ServerDetails.read(String(cString: details))
    let library = Library(host: host, book: book, folder: folder)
    let engine = Engine(host: host, book: book, library: library, folder: folder)
    let home = Home(host: host, book: book, library: library, folder: folder)
    let pages = Pages(host: host, book: book, library: library, home: home)
    let account = Account(host: host, library: library, home: home, folder: folder)
    let desk = Desk(host: host, book: book, folder: folder)
    let imports = ImportDesk(host: host, library: library, folder: folder)
    vela = (engine, desk, pages, account, home, library, book, host, FirstStart(host: host, book: book, library: library, home: home), imports)
    Task.detached { await engine.run() }
    onMain { desk, _ in desk.start() }
    Task { @MainActor in
        library.onChange = { names in
            pages.libraryChanged()
            account.changed(names)
            if names.contains(where: { LibraryKind.of($0) == .imported }) { imports.tellNow() }
            if names.contains(LibraryKind.searches.rawValue), let searches = library.contents.searches { desk.take(searches) }
            if names.contains(LibraryKind.settings.rawValue), let settings = library.contents.settings { tell(.synced(Kept.Values(settings))) }
        }
        desk.onEdit = { library.save($0) }
        account.onLine = tell
        account.onAsk = { await engine.saveQueue() }
        account.onLeave = {
            tell(.leave)
            desk.clear()
            imports.removeAll()
        }
        await account.start()
        if Account.shared.person != nil { imports.start() } else { imports.removeAll() }
        // Nobody signed in: nothing of the last person stays.
        tell(Account.shared.person != nil || !ServerDetails.areHere ? .comeBack : .leave)
    }
}

@_cdecl("vela_stop")
public func stop() {
    guard let vela else { return }
    MainActor.assumeIsolated { vela.imports.close() }
    let isDone = DispatchSemaphore(value: 0)
    // The main thread waits here, so nothing in this may need it.
    Task.detached {
        await vela.engine.quit()
        await vela.library.shelf.settled()
        async let queue: Void = vela.engine.saveQueue()
        if await vela.library.shelf.hasChanges { try? await vela.library.shelf.sync() }
        await queue
        isDone.signal()
    }
    // What isn't saved by then is saved at the next start.
    _ = isDone.wait(timeout: .now() + 3)
}

@_cdecl("vela_search")
public func search(_ text: UnsafePointer<CChar>) {
    let text = String(cString: text)
    onMain { desk, _ in desk.search(text) }
}

@_cdecl("vela_opened")
public func opened(_ kind: UnsafePointer<CChar>, _ id: UnsafePointer<CChar>) {
    let kind = String(cString: kind), id = String(cString: id)
    onMain { desk, _ in desk.opened(kind, id) }
}

@_cdecl("vela_forget")
public func forget(_ id: UnsafePointer<CChar>) {
    let id = String(cString: id)
    onMain { desk, _ in id.isEmpty ? desk.forgetAll() : desk.forget(id) }
}

@_cdecl("vela_open")
public func open(_ kind: UnsafePointer<CChar>, _ id: UnsafePointer<CChar>) {
    guard let kind = Pages.Kind(rawValue: String(cString: kind)) else { return }
    let id = String(cString: id)
    onMain { _, pages in pages.open(kind, id) }
}

@_cdecl("vela_more")
public func more(_ artist: UnsafePointer<CChar>, _ group: UnsafePointer<CChar>) {
    guard let group = Pages.Group(rawValue: String(cString: group)) else { return }
    let artist = String(cString: artist)
    onMain { _, pages in pages.more(group, of: artist) }
}

@_cdecl("vela_account")
public func account(_ action: UnsafePointer<CChar>, _ first: UnsafePointer<CChar>, _ second: UnsafePointer<CChar>) {
    guard let vela else { return }
    let action = String(cString: action), first = String(cString: first), second = String(cString: second)
    Task { @MainActor in if !vela.first.act(action, first, second) { vela.account.act(action, first, second) } }
}

@_cdecl("vela_import")
public func `import`(_ action: UnsafePointer<CChar>, _ first: UnsafePointer<CChar>, _ second: UnsafePointer<CChar>) {
    guard let vela else { return }
    let action = String(cString: action), first = String(cString: first), second = String(cString: second)
    switch action {
    case "listen": tell(.listen(first))
    case "listeningOver": tell(.listeningOver)
    default: Task { @MainActor in vela.imports.act(action, first, second) }
    }
}

@_cdecl("vela_covers")
public func covers(_ address: UnsafePointer<CChar>, _ points: Double) -> UnsafeMutablePointer<CChar>? {
    strdup((vela?.book.covers(String(cString: address), width: points) ?? []).joined(separator: "\n"))
}

@_cdecl("vela_home_again")
public func homeAgain() {
    guard let home = vela?.home else { return }
    Task { @MainActor in home.again() }
}

@_cdecl("vela_copy_link")
public func copyLink(_ kind: UnsafePointer<CChar>, _ id: UnsafePointer<CChar>) {
    let id = String(cString: id)
    let link = switch String(cString: kind) {
    case "artist": ShareLinks.artist(id)
    case "album": ShareLinks.album(id)
    case "playlist": ShareLinks.playlist(id)
    default: ShareLinks.song(id)
    }
    vela?.host.send(["type": "copy", "text": link])
}

@_cdecl("vela_play")
public func play(_ videoID: UnsafePointer<CChar>) {
    if let song = vela?.book[String(cString: videoID)] { tell(.play(song)) }
}

private func songs(_ videoIDs: UnsafePointer<CChar>) -> [Song] {
    String(cString: videoIDs).split(separator: "\n").compactMap { vela?.book[String($0)] }
}

@_cdecl("vela_play_list")
public func playList(_ videoIDs: UnsafePointer<CChar>, _ place: Int32, _ shuffles: Int32) {
    tell(.playList(songs(videoIDs), place: place < 0 ? nil : Int(place), shuffles: shuffles < 0 ? nil : shuffles == 1))
}

@_cdecl("vela_add")
public func add(_ videoIDs: UnsafePointer<CChar>) {
    let songs = songs(videoIDs)
    if !songs.isEmpty { tell(.add(songs)) }
}

@_cdecl("vela_add_page")
public func addPage(_ kind: UnsafePointer<CChar>, _ id: UnsafePointer<CChar>) {
    guard let kind = Pages.Kind(rawValue: String(cString: kind)) else { return }
    let id = String(cString: id)
    onMain { _, pages in
        Task {
            let songs = await pages.songs(kind, id)
            if !songs.isEmpty { tell(.add(songs)) }
        }
    }
}

@_cdecl("vela_set")
public func set(_ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>) {
    let value = String(cString: value), isOn = value == "true"
    let field: String, saved: SyncValue
    switch String(cString: name) {
    case "autoplay":
        tell(.autoplay(isOn))
        (field, saved) = ("autoplay", .yes(isOn))
    case "evenVolume":
        tell(.evenVolume(isOn))
        (field, saved) = ("evenVolume", .yes(isOn))
    case "accent":
        tell(.accent(value))
        (field, saved) = ("values.accentColorHex", .text(value.filter { $0 != "#" }.uppercased()))
    case "libraryIsGrid":
        tell(.libraryIsGrid(isOn))
        (field, saved) = ("values.library.layout", .text(isOn ? "grid" : "list"))
    case "libraryByTitle":
        tell(.libraryByTitle(isOn))
        (field, saved) = ("values." + PlaylistSort.libraryKey, .text((isOn ? PlaylistSort.title : .recentlyAdded).rawValue))
    default: return
    }
    guard let library = vela?.library else { return }
    Task { @MainActor in library.set(field, saved) }
}

extension Kept.Values {
    /// What the account's settings say; nil: nothing, so the laptop's own stays.
    init(_ settings: SyncValue) {
        func isOn(_ name: String) -> Bool? { if case let .yes(isOn) = settings[name] { isOn } else { nil } }
        func text(_ name: String) -> String? { settings["values"]?[name]?.text }
        autoplay = isOn("autoplay")
        evenVolume = isOn("evenVolume")
        accent = text("accentColorHex").flatMap(AccentHex.saved).map { "#" + AccentHex.format($0).lowercased() }
        libraryIsGrid = text("library.layout").map { $0 == "grid" }
        libraryByTitle = text(PlaylistSort.libraryKey).map { $0 == PlaylistSort.title.rawValue }
    }
}

/// Changes to the library. The iPhone's own rules apply; nothing happens as long as it can only be read.
@_cdecl("vela_change")
public func change(_ action: UnsafePointer<CChar>, _ id: UnsafePointer<CChar>, _ first: UnsafePointer<CChar>, _ second: UnsafePointer<CChar>, _ third: UnsafePointer<CChar>) {
    guard let vela else { return }
    let action = String(cString: action), id = String(cString: id), first = String(cString: first), second = String(cString: second), third = String(cString: third)
    Task { @MainActor in
        let library = vela.library, isOn = first == "true"
        guard library.canChange else { return }
        switch action {
        case "song": if let song = vela.book[id] { library.like(song, isOn) }
        case "artist", "album", "playlist":
            guard let thing = await vela.pages.thing(action, id) else { return }
            library.keep(thing, isOn)
        case "new":
            let new = library.newPlaylist(first, with: vela.book[id])
            // Its page shows what the library has.
            await library.arrived()
            vela.host.send(["type": "made", "id": new.id.uuidString, "title": new.name])
        default:
            guard let playlist = UUID(uuidString: id) else { return }
            switch action {
            case "put": if let song = vela.book[second] { library.put(song, in: playlist, isOn) }
            case "order": library.reorder(playlist, opened: first.split(separator: "\n").map(String.init), order: second.split(separator: "\n").map(String.init))
            case "details":
                let cover = third.isEmpty ? nil : URL(string: third).flatMap { try? Data(contentsOf: $0) }.flatMap { vela.host.square($0, side: 1200) }
                library.details(playlist, name: first, description: second, cover: cover)
            case "delete": library.delete(playlist)
            default: break
            }
        }
    }
}

@_cdecl("vela_storage")
public func storage(_ clears: Int32) {
    guard let host = vela?.host else { return }
    Task.detached {
        if clears == 1 { Storage.clear() }
        host.send(["type": "storage", "size": Storage.text(Storage.size())])
    }
}

@_cdecl("vela_toggle")
public func toggle() { tell(.toggle) }

@_cdecl("vela_next")
public func next() { tell(.next) }

@_cdecl("vela_previous")
public func previous() { tell(.previous) }

@_cdecl("vela_seek")
public func seek(_ seconds: Double) { tell(.seek(seconds)) }

@_cdecl("vela_retry")
public func retry() { tell(.retry) }

private func tell(_ entry: UnsafePointer<CChar>, _ input: (UUID) -> Engine.Input) {
    if let id = UUID(uuidString: String(cString: entry)) { tell(input(id)) }
}

@_cdecl("vela_jump")
public func jump(_ entry: UnsafePointer<CChar>) { tell(entry) { .jump($0) } }

@_cdecl("vela_move")
public func move(_ entry: UnsafePointer<CChar>, _ place: Int32) { tell(entry) { .move($0, to: Int(place)) } }

@_cdecl("vela_remove")
public func remove(_ entry: UnsafePointer<CChar>) { tell(entry) { .remove($0) } }

@_cdecl("vela_clear")
public func clear() { tell(.clear) }

@_cdecl("vela_shuffle")
public func shuffle() { tell(.shuffle) }

@_cdecl("vela_repeat")
public func repeats() { tell(.repeats) }

@_cdecl("vela_volume")
public func volume(_ level: Double) { tell(.volume(level)) }

@_cdecl("vela_sleep")
public func sleep(_ minutes: Int32) { tell(.sleep(Int(minutes))) }

@_cdecl("vela_mute")
public func mute() { tell(.mute) }

@_cdecl("vela_outputs")
public func outputs() { tell(.outputs) }

@_cdecl("vela_prepare")
public func prepare() { tell(.prepare) }

@_cdecl("vela_output")
public func output(_ name: UnsafePointer<CChar>) { tell(.output(String(cString: name))) }

// Swift's main queue, which the iPhone app's own classes run on. On Linux nothing empties it unless the
// window's loop does: it watches the handle and calls `vela_main_run`.
@_silgen_name("_dispatch_get_main_queue_port_4CF")
private func mainQueueHandle() -> Int32
@_silgen_name("_dispatch_main_queue_callback_4CF")
private func emptyMainQueue(_ message: UnsafeMutableRawPointer?)

@_cdecl("vela_main_handle")
public func mainHandle() -> Int32 { mainQueueHandle() }

@_cdecl("vela_main_run")
public func mainRun() {
    var count: UInt64 = 0
    _ = read(mainQueueHandle(), &count, 8)
    emptyMainQueue(nil)
}
