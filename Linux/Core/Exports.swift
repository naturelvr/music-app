import CVela
import Foundation

// The functions of `VelaCore.h`. `vela_start` comes first and from the main thread, so nothing races for `engine`.
nonisolated(unsafe) private var engine: Engine?

private func tell(_ input: Engine.Input) { engine?.inputs.yield(input) }

@_cdecl("vela_start")
public func start(_ host: UnsafePointer<VelaHost>, _ folder: UnsafePointer<CChar>, _ scale: Double) {
    // Search uses the shared session: no cookies, and nothing on the disk.
    URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, diskPath: nil)
    HTTPCookieStorage.shared.cookieAcceptPolicy = .never
    let new = Engine(host: Host(host: host.pointee), folder: URL(filePath: String(cString: folder)), scale: scale)
    engine = new
    Task.detached { await new.run() }
}

@_cdecl("vela_stop")
public func stop() { engine?.quit() }

@_cdecl("vela_search")
public func search(_ text: UnsafePointer<CChar>) { tell(.search(String(cString: text))) }

@_cdecl("vela_play")
public func play(_ videoID: UnsafePointer<CChar>) { tell(.play(String(cString: videoID))) }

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
