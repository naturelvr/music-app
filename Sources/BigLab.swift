import SwiftUI

/// Test branch only: a very large library (100 playlists, 20,000 songs, 100,000 imported plays), and how long the main
/// thread stands still while it is used. BIG=make writes it, BIG=use uses it, BIG=backup makes a backup.
@MainActor
enum BigLab {
    nonisolated static let mode = ProcessInfo.processInfo.environment["BIG"]

    private static func say(_ s: String) { QueueTest.log("BIG \(s)") }

    /// SIZE=small: a library as most have it, for comparison.
    nonisolated static let isSmall = ProcessInfo.processInfo.environment["SIZE"] == "small"

    /// Notes every time the main thread doesn't answer for more than 30 ms, and what it was doing.
    static func watch() {
        StallSampler.begin()
        let thread = Thread {
            // The first time without holding it: whatever Swift sets up once.
            StallSampler.take(0, hold: false)
            _ = StallSampler.report(1)
            while true {
                let answered = DispatchSemaphore(value: 0), began = ContinuousClock.now
                DispatchQueue.main.async { answered.signal() }
                var looks = 0
                if answered.wait(timeout: .now() + .milliseconds(16)) == .timedOut {
                    while looks < StallSampler.most, answered.wait(timeout: .now() + .milliseconds(4)) == .timedOut {
                        StallSampler.take(looks, hold: true)
                        looks += 1
                    }
                    if looks == StallSampler.most { answered.wait() }
                }
                let ms = (ContinuousClock.now - began).milliseconds
                if ms > 30 { QueueTest.log("MAIN stood still \(Int(ms)) ms | \(StallSampler.report(looks))") }
                Thread.sleep(forTimeInterval: 0.004)
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    nonisolated private static func write(_ value: some Encodable, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return QueueTest.log("BIG couldn't write \(name)") }
        for end in [".json", ".copy.json"] { try? data.write(to: .applicationSupportDirectory.appending(path: name + end), options: .atomic) }
        QueueTest.log("BIG \(name): \(data.count / 1024) KB")
    }

    /// Before the app's own objects exist.
    static func begin() {
        guard let mode else { return }
        watch()
        if mode == "make" { make() }
        if mode == "use" { Task { await use() } }
        if mode == "backup" { Task { await backup() } }
    }

    private static func make() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        let covers = URL.cachesDirectory.appending(path: "BigCovers")
        try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        for i in 0..<60 { try? QueueTest.picture(i, isWhite: false).write(to: covers.appending(path: "\(i).jpg")) }
        let now = Date()
        func song(_ n: Int) -> Song {
            Song(videoID: String(format: "big%08d", n), title: "Song number \(n) of the very large library", artist: "Artist \(n % 1900)", album: "Album \(n % 4000)",
                 duration: "\(2 + n % 3):\(10 + n % 50)", artworkURL: covers.appending(path: "\(n % 60).jpg"))
        }
        let own = URL.applicationSupportDirectory.appending(path: "PlaylistCovers")
        try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        var next = 0
        let playlists = (0..<(isSmall ? 8 : 100)).map { p -> Playlist in
            let count = isSmall ? 40 : p == 0 ? 3000 : p == 1 ? 1000 : 163
            let id = UUID()
            var file: String?
            if p >= 2, p < 32 {
                file = "\(id.uuidString)-1.jpg"
                let format = UIGraphicsImageRendererFormat(); format.scale = 1
                let image = UIImage(data: QueueTest.picture(p, isWhite: false))
                let data = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 1200), format: format).jpegData(withCompressionQuality: 0.85) { _ in
                    image?.draw(in: CGRect(x: 0, y: 0, width: 1200, height: 1200))
                }
                try? data.write(to: own.appending(path: file!))
            }
            let songs = (0..<count).map { k in PlaylistSong(song: song(next + k), addedAt: now.addingTimeInterval(-Double(p) * 4000 - Double(k))) }
            next += count
            return Playlist(id: id, name: "Playlist \(p + 1)", createdAt: now.addingTimeInterval(-Double(p) * 86_400), songs: songs, description: nil, coverFile: file)
        }
        write(playlists, "playlists")
        write((0..<(isSmall ? 60 : 3000)).map { n -> LikedSongs.Entry in
            let s = song(n * 5)
            return .init(videoID: s.videoID, title: s.title, artist: s.artist, album: s.album, duration: s.duration, artworkURL: s.artworkURL, isExplicit: false, likedAt: now.addingTimeInterval(-Double(n) * 600))
        }, "liked-songs")
        write((0..<(isSmall ? 100 : 500)).map { n -> PlayHistory.Entry in
            let s = song(n * 7)
            return .init(videoID: s.videoID, title: s.title, artist: s.artist, album: s.album, duration: s.duration, artworkURL: s.artworkURL, playCount: 1 + 500 / (n + 1), lastPlayed: now.addingTimeInterval(-Double(n) * 900))
        }, "play-history")
        var plays = ImportedPlays()
        for k in 0..<(isSmall ? 500 : 100_000) {
            let n = (k * 7919) % 9000
            plays.add(.init(title: "Song number \(n) of the very large library", artist: "Artist \(n % 1900)", album: "Album \(n % 4000)"),
                      start: Int(now.timeIntervalSince1970) - 2_000_000 - k * 1500, seconds: 60 + k % 200, end: .finished)
        }
        var history = ImportedHistory()
        _ = history.add(plays, from: .spotify)
        write(history, "imported-history")
        // A sound for the first songs of the first playlist.
        try? FileManager.default.createDirectory(at: SavedSongs.folder, withIntermediateDirectories: true)
        for n in 0..<60 {
            guard let source = Bundle.main.url(forResource: "tune\(n % 4 + 1)", withExtension: "m4a") else { continue }
            try? FileManager.default.copyItem(at: source, to: SavedSongs.folder.appending(path: song(n).videoID + ".m4a"))
        }
        let log = PlayLog()
        for k in 0..<(isSmall ? 300 : 3000) { log.heard(log.start(song(k % 700), byAutoplay: k % 3 == 0, at: now.addingTimeInterval(-Double(k) * 1200)), seconds: 180) }
        Task {
            say("log: \(await log.text().utf8.count / 1024) KB")
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("vela.big" as CFString), nil, nil, true)
            say("MADE")
        }
    }

    private static func use() async {
        while AppModel.shared.metrics.launchMs == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let model = AppModel.shared
        say("from the process to the first screen \(Int(model.metrics.launchMs ?? 0)) ms, \(model.playlists.all.count) playlists, \(model.playlists.all.map(\.songs.count).reduce(0, +)) songs, \(model.likes.entries.count) liked")
        for _ in 0..<40 {
            let memory = MemoryProbe.read()
            say(String(format: "memory %.0f MB, peak %.0f MB", memory?.currentMB ?? 0, memory?.peakMB ?? 0))
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// The parts of a launch, each on its own, and a backup as the weekly one makes it.
    private static func backup() async {
        try? await Task.sleep(for: .seconds(6))
        let model = AppModel.shared
        func time(_ name: String, _ work: () -> Void) {
            let began = ContinuousClock.now
            work()
            say("\(name): \(Int((ContinuousClock.now - began).milliseconds)) ms")
        }
        time("open playlists again") { _ = Playlists() }
        time("open liked again") { _ = LikedSongs() }
        time("open history again") { _ = PlayHistory() }
        try? await Task.sleep(for: .seconds(1))
        let backup = Backup(playlists: model.playlists, likes: model.likes, collections: model.collections, history: model.history, imported: model.imports.history)
        var began = ContinuousClock.now
        let ready = await backup.isLoaded(), empty = await backup.isEmpty()
        say("backup: loaded \(ready), empty \(empty), in \(Int((ContinuousClock.now - began).milliseconds)) ms")
        began = ContinuousClock.now
        let data = try? await backup.make()
        say("backup: \((data?.count ?? 0) / 1024) KB in \(Int((ContinuousClock.now - began).milliseconds)) ms")
        try? await Task.sleep(for: .seconds(1))
        time("one song added") { if let song = model.likes.songs.first { _ = model.playlists.add(Song(videoID: "bigbigbig01", title: song.title, artist: song.artist, album: nil, duration: "3:00", artworkURL: nil), to: model.playlists.all[0].id) } }
        time("every collage") { for p in model.playlists.all { _ = p.collage } }
        time("sort 3,000 songs by title") { _ = model.playlists.all[0].sortedSongs(.title) }
        try? await Task.sleep(for: .seconds(2))
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("vela.big" as CFString), nil, nil, true)
        say("DONE")
    }
}
