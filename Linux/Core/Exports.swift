import CVela
import Foundation

// The functions of `VelaCore.h`. `vela_start` comes first and from the main thread, so nothing races for `engine`.
nonisolated(unsafe) private var vela: (engine: Engine, desk: Desk, pages: Pages, account: Account, home: Home, book: SongBook, host: Host)?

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
    let engine = Engine(host: host, book: book, folder: folder)
    let library = Library(host: host, book: book, folder: folder)
    let home = Home(host: host, book: book, library: library, folder: folder)
    let pages = Pages(host: host, book: book, library: library, home: home)
    let account = Account(host: host, library: library, home: home, folder: folder)
    let desk = Desk(host: host, book: book, folder: folder)
    vela = (engine, desk, pages, account, home, book, host)
    Task.detached { await engine.run() }
    onMain { desk, _ in desk.start() }
    Task { @MainActor in
        library.onChange = { pages.libraryChanged() }
        account.onLeave = {
            tell(.leave)
            desk.forgetAll()
        }
        await account.start()
    }
}

@_cdecl("vela_stop")
public func stop() { vela?.engine.quit() }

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
    guard let account = vela?.account else { return }
    let action = String(cString: action), first = String(cString: first), second = String(cString: second)
    Task { @MainActor in account.act(action, first, second) }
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
    let value = String(cString: value)
    switch String(cString: name) {
    case "autoplay": tell(.autoplay(value == "true"))
    case "evenVolume": tell(.evenVolume(value == "true"))
    case "accent": tell(.accent(value))
    case "libraryIsGrid": tell(.libraryIsGrid(value == "true"))
    case "libraryByTitle": tell(.libraryByTitle(value == "true"))
    default: break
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

@_cdecl("vela_mute")
public func mute() { tell(.mute) }

@_cdecl("vela_outputs")
public func outputs() { tell(.outputs) }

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
