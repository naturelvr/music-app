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
