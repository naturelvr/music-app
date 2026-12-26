import AVFoundation
import AVKit
import MediaPlayer
import SwiftUI
import UIKit

/// Test branch only: fills the queue with made-up songs, and writes the app's own log to a file.
@MainActor
enum QueueTest {
    nonisolated static let logURL = URL.documentsDirectory.appending(path: "queuetest.txt")

    /// As it was before the fix, to see the difference.
    static let isOld = ProcessInfo.processInfo.environment["OLD"] == "1"

    nonisolated static func log(_ s: String) {
        // Tells the UI test, which slows the app down when it keeps looking at the screen.
        if s.hasPrefix("DJ ") && s.contains(" -> ") && !s.contains("planned") || s.hasPrefix("Crossfade ") && s.contains(": started") {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("vela.mix" as CFString), nil, nil, true)
        }
        let line = "\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(s)\n"
        if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: logURL) }
    }

    /// Real names, so that their moving covers are found; the sound is made up.
    private static let songs: [(title: String, artist: String, album: String?, cover: String)] = [
        ("Kill Bill", "SZA", "SOS", "stripes"),
        ("Blinding Lights", "The Weeknd", "Blinding Lights", "stripes"),
        ("Hello", "Adele", nil, "https://yt3.googleusercontent.com/LRj9RZOKcS7PrG-NvXKnwSekCqXNWMItrnuF6WXmr3MeujS1HxqjiATe6H5HCM6-hoHNYncjmlIovaaH=w120-h120-l90-rj"),
        ("Creep", "Radiohead", nil, "https://yt3.googleusercontent.com/-h_EmlrGLsJwhih3lVHGDmK3CAmLdpqEIeerAuJ71qmJeZ_5zYf9ElWIEBNiB_6_CbXh4qHchBpOqhCu=w120-h120-l90-rj"),
        ("Just A Girl", "No Doubt", nil, "https://yt3.googleusercontent.com/SVfQZMgh6T3yY-VDLqcMW7rcAdOCpw7Q6lygH2-fyC1ejh7j-GK7uQIbBMz2kixySGd9MxLmcmrYamBbSw=w120-h120-s-l90-rj"),
        ("Nothing Like It", "Nobody At All", nil, "white"),
    ]

    static func start() {
        let env = ProcessInfo.processInfo.environment
        guard let scenario = env["QUEUE_TEST"] else { return }
        log("=== \(scenario) ===")
        StuckWatch.start()
        // The lock screen's buttons can't be pressed in a UI test (0.59.0).
        for name in ["vela.lock.play", "vela.lock.pause"] {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, name, _, _ in
                let plays = (name?.rawValue as String?) == "vela.lock.play"
                Task { @MainActor in
                    let player = AppModel.shared.player
                    QueueTest.log("LOCK SCREEN \(plays ? "play" : "pause"): \(plays ? player.remotePlay() : player.remotePause())")
                }
            }, name as CFString, nil, .deliverImmediately)
        }
        if env["AGAIN"] == "1" { watchLockScreen(); return watchPlayer() }
        // Nothing left from the test before.
        if env["KEEP"] != "1" {
            for file in (try? FileManager.default.contentsOfDirectory(at: .applicationSupportDirectory, includingPropertiesForKeys: nil)) ?? []
            where file.lastPathComponent.hasPrefix("import") { try? FileManager.default.removeItem(at: file) }
        }
        BigLab.begin()
        // These tests begin on Home.
        Profile.shared.finishFirstStart()
        let defaults = UserDefaults.standard
        defaults.set(AutoplayLab.isOn || env["SIMILAR"] == "1", forKey: PlaybackSettings.autoplayKey)
        defaults.set(env["CROSSFADE"] == "1", forKey: PlaybackSettings.crossfadeKey)
        defaults.set(Int(env["LENGTH"] ?? "6") ?? 6, forKey: PlaybackSettings.crossfadeLengthKey)
        let covers = URL.cachesDirectory.appending(path: "TestCovers")
        try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: SavedSongs.folder, withIntermediateDirectories: true)
        var entries: [QueueStore.Entry] = []
        for (i, song) in songs.enumerated() {
            let id = String(format: "testsong%03d", i + 1)
            var address = URL(string: song.cover)
            if !song.cover.hasPrefix("http") {
                let cover = covers.appending(path: "\(song.cover)\(i).jpg")
                try? picture(i, isWhite: song.cover == "white").write(to: cover)
                address = cover
            }
            let file = SavedSongs.folder.appending(path: id + ".m4a")
            if !FileManager.default.fileExists(atPath: file.path), let source = Bundle.main.url(forResource: "tune\(i % 4 + 1)", withExtension: "m4a") {
                do { try FileManager.default.copyItem(at: source, to: file) } catch { log("copy \(error)") }
            }
            LyricsCache.write(id, Lyrics(sync: .line, source: .lrclibLine, lines: (0..<24).map {
                LyricLine(text: "\(song.title), line number \($0 + 1)", start: Double($0) * 4, end: Double($0 + 1) * 4, words: [])
            }), isFinal: true)
            let made = Song(videoID: id, title: song.title, artist: song.artist, album: song.album, duration: "1:40", artworkURL: address)
            entries.append(.init(id: UUID(), videoID: id, song: made, source: .list, query: nil, position: i + 1))
        }
        let current = entries[(Int(env["SONG"] ?? "1") ?? 1) - 1].id
        let position = Double(env["POSITION"] ?? "0") ?? 0
        let saved = QueueStore.Saved(context: QueueContext(kind: .list, name: "Test"), entries: entries, playOrder: entries.map(\.id),
                                     currentID: current, history: [], position: position, shuffle: false, repeatMode: .off, radio: nil)
        let store = QueueStore()
        store.save(saved) { QueueTest.log("the queue wasn't saved: \($0)") }
        store.savePosition(.init(currentID: current, position: position))
        store.finishWriting()
        log("saved queue")
        watchLockScreen()
        if AutoplayLab.gives { watchPlayer() }
        if let text = env["PASTE"] { UIPasteboard.general.string = text }
        if AutoplayLab.isOn { Task { await AutoplayLab.run() } }
        if StatsLab.isOn { Task { await StatsLab.run() } }
        if env["SOURCES"] == "1" { Task { await sources() } }
        if env["LINKS"] == "1" { Task { await links() } }
        Task {
            // How an import goes, once a second.
            var last = ""
            while true {
                let imports = AppModel.shared.imports
                let now = imports.jobs.map { "\($0.name) \($0.stage) \($0.done)/\($0.songs.count), \($0.found.count) found, \($0.toCheck.count) to check, \($0.missing.count) not" }.joined(separator: " | ") + " \(imports.waiting.map { "\($0)" } ?? "")"
                if now != last { log("IMPORT \(now)") }
                last = now
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// What plays, here and as shown, whenever it changes, and that the sound moves on.
    private static func watchPlayer() {
        Task {
            // Does Apple's invisible button fill its place?
            func all(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(all) }
            var last = ""
            while true {
                let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
                let now = windows.flatMap(all).filter { $0 is AVRoutePickerView }.map { v in "\(v.convert(v.bounds, to: nil)) in it \(all(v).dropFirst().map { "\(type(of: $0)) \($0.frame)" })" }.joined(separator: " | ")
                if now != last { log("ROUTE \(now)") }
                last = now
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        Task {
            var last = "", n = 0
            while true {
                let p = AppModel.shared.player, sound = p.player
                let now = "\(p.nowPlaying?.title ?? "-") [\(p.state), shown \(p.shownState)] away \(p.away != nil) on \(p.devices?.shown?.name ?? "this iPhone"), others \(p.devices?.others.count ?? 0), \(p.queue.count) songs, \(p.queue.filter { $0.source == .autoplay }.count) similar, rate \(sound.rate), volume \(sound.volume), loaded \(p.loaded != nil), mix \(p.mixing != nil)"
                n += 1
                if now != last || n % 40 == 0 { log("PLAYER \(now), at \(String(format: "%.1f", p.elapsedSeconds)), sound at \(String(format: "%.1f", sound.currentTime().seconds)) of \((sound.currentItem?.asset as? AVURLAsset)?.url.lastPathComponent ?? "-")") }
                last = now
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Stands in for iOS's file picker.
    static var file: URL? {
        ProcessInfo.processInfo.environment["QUEUE_TEST"] == "file" ? Bundle.main.url(forResource: "spotify", withExtension: "zip") : nil
    }

    /// Public playlists by link: does the app read as many songs as the service shows?
    private static func links() async {
        try? await Task.sleep(for: .seconds(3))
        for link in lists {
            let began = ContinuousClock.now
            do {
                let found = try await ImportRequests.playlist(link)
                let songs = found.playlist.songs
                log("LINK \(found.service.name) | \(found.playlist.name) | \(songs.count) songs, total \(found.playlist.total.map(String.init) ?? "-"), cut \(found.playlist.isCut), known \(found.known.count), gone \(found.goneSongs), no length \(songs.count { $0.seconds == nil }) | \(Int((ContinuousClock.now - began).milliseconds)) ms")
            } catch { log("LINK \(link): \(error)") }
        }
        for bad in ["https://open.spotify.com/playlist/0000000000000000000000", "https://music.apple.com/us/playlist/x/pl.u-0000000000000", "https://music.youtube.com/playlist?list=PL0000000000000000000000000000000", "https://open.spotify.com/album/1DFixLWuPkv3KT3TnV35m3", "hello"] {
            do { log("BAD LINK \(bad): \(try await ImportRequests.playlist(bad).playlist.name)") } catch { log("BAD LINK \(bad): \(error)") }
        }
        log("LINKS done")
    }

    private static let lists = [
        "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=test",
        "https://open.spotify.com/playlist/37i9dQZF1DWXRqgorJj26U?si=test",
        "https://open.spotify.com/playlist/3sdwnhiQOKojcM530XPLuK?si=test",
        "https://open.spotify.com/playlist/5z0tHY2U3IEWLuM21l8VeQ?si=test",
        "https://open.spotify.com/playlist/6qI2GFUaf3GCeecJ3huGxB?si=test",
        "https://open.spotify.com/playlist/4LkPKi3xJSkyCehTLECSjw?si=test",
        "https://open.spotify.com/playlist/7MRwqEjIGniaqkhLGedmJP?si=test",
        "https://open.spotify.com/playlist/76A1kbZ55g8IgbYfQltwvb?si=test",
        "https://open.spotify.com/playlist/31j5XgIgxPeHeugNaDFw5W?si=test",
        "https://open.spotify.com/playlist/6kdA9BRSGJU5kIQDr5iprt?si=test",
        "https://music.apple.com/us/playlist/top-100-usa/pl.606afcbb70264d2eb2b51d8dbcfa6a12",
        "https://music.apple.com/us/playlist/pl.u-leyl1rRuMY866jb",
        "https://music.apple.com/us/playlist/flamenco-fusion-spanish-guitar-instrumentals/pl.u-jV890pNIdqEaz96",
        "https://music.apple.com/us/playlist/my-favorite-oldies/pl.u-Ymb0vyMiPLK0k7P",
        "https://music.apple.com/ua/playlist/best-r-b-songs-of-the-80s-vol-1/pl.c25143468d0046d191523f40bb1e6667",
        "https://music.apple.com/us/playlist/timbaland-the-producers/pl.47cc6264acfe4d779be9de36b0360c77",
        "https://music.apple.com/bs/playlist/music-from-widows-bay/pl.41a5d811e2e342f081547509906331ec",
        "https://music.apple.com/ca/playlist/apple-music-list/pl.41fda5adbf9b4db4ba1a2c0a76099ef9",
        "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb",
        "https://music.youtube.com/playlist?list=PLU7uXMuA6kQUsQJIMhdCix8vOrT95BhCA",
        "https://music.youtube.com/playlist?list=PLU7uXMuA6kQWfJLtp9QI4x4T-azBIfvoH",
        "https://music.youtube.com/playlist?list=PLTXkaUnrt0LeCIQ2TX5LT3iu9-SdnDSU9",
        "https://music.youtube.com/playlist?list=PL-2qgfAlbeV_oU4MHaQEjXoUNpCJG7xul",
        "https://music.youtube.com/playlist?list=PL4RB0VjTCncRVVlzyz2Uf84djtT_DLhVe",
        "https://music.youtube.com/playlist?list=PLSvWIm9Yll8I",
        "https://music.youtube.com/playlist?list=PLplXQ2cg9B_rwkVy_F5GX7LkXYQhs3BFg",
        "https://music.youtube.com/playlist?list=PLGBuKfnErZlAdX8X5LC9ODeHaxoxTuV2z",
        "https://music.youtube.com/playlist?list=PLkpn4UHlnIHnfh9Ye0ysC__1f29F2Bnv1",
        "https://music.youtube.com/playlist?list=PLOHoVaTp8R7ccrQM3EpCTVDdwHhXrJhXS",
    ]

    /// What iOS gets for the lock screen, whenever it changes.
    private static func watchLockScreen() {
        log("animated artwork keys: \(MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys)")
        Task {
            var last = ""
            while true {
                let info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                let now = "\(info[MPMediaItemPropertyTitle] ?? "-"), of \(info[MPMediaItemPropertyPlaybackDuration] ?? "-") s, rate \(info[MPNowPlayingInfoPropertyPlaybackRate] ?? "-"), cover \(info[MPMediaItemPropertyArtwork] != nil), moving \(info[MPNowPlayingInfoProperty3x4AnimatedArtwork] != nil)"
                if now != last { log("LOCK \(now), at \(info[MPNowPlayingInfoPropertyElapsedPlaybackTime] ?? "-")") }
                last = now
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// The real sources, for well-known songs, and what the lock screen would get of one cover.
    private static func sources() async {
        let metrics = Metrics()
        let lyrics = LyricsService(metrics: metrics)
        let wanted: [(String, String, String?, String)] = [
            ("Blinding Lights", "The Weeknd", "After Hours", "3:20"), ("Kill Bill", "SZA", "SOS", "2:34"),
            ("Creep", "Radiohead", "Pablo Honey", "3:59"), ("Just A Girl", "No Doubt", "Tragic Kingdom", "3:29"),
            ("STAY", "The Kid LAROI, Justin Bieber", "STAY", "2:22"), ("Bohemian Rhapsody", "Queen", "A Night At The Opera", "5:55"),
            ("Nothing Like It At All", "Nobody Anybody Knows", nil, "3:00"),
        ]
        for (i, w) in wanted.enumerated() {
            let song = Song(videoID: "source\(i)", title: w.0, artist: w.1, album: w.2, duration: w.3, artworkURL: nil)
            let began = ContinuousClock.now
            lyrics.load(for: song)
            while lyrics.status == .loading { try? await Task.sleep(for: .milliseconds(20)) }
            let result = switch lyrics.status {
            case let .loaded(found): "\(found.source.rawValue) \(found.sync.rawValue), \(found.lines.count) lines, credit \(found.source.credit.name)"
            case .none: "none"
            case let .failed(why): "failed \(why)"
            case .loading: "loading"
            }
            log("LYRICS \(w.0): \(result), \(Int((ContinuousClock.now - began).milliseconds)) ms")
        }
        let covers = MovingCovers.shared
        let found = await covers.find(.init(title: "Kill Bill", artist: "SZA", album: "SOS"))
        guard let id = found.albumID else { return log("COVER none") }
        _ = await covers.start(id)
        let early = await covers.firstPicture(id)
        let video = await covers.video(id)
        let picture = await covers.firstPicture(id)
        log("COVER \(id): first \(early.map { "\($0.size)" } ?? "-"), video \(video.file?.lastPathComponent ?? "-") \(video.note ?? ""), saved picture \(picture.map { "\($0.size)" } ?? "-")")
        let whole = await covers.whole(id)
        log("COVER whole \(whole.cover != nil) \(whole.note ?? "")")
    }

    static func picture(_ i: Int, isWhite: Bool) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 900, height: 900), format: format).jpegData(withCompressionQuality: 0.9) { c in
            (isWhite ? UIColor.white : UIColor(hue: CGFloat(i) * 0.37, saturation: 0.7, brightness: 0.9, alpha: 1)).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 900, height: 900))
            for k in 0..<9 {
                UIColor(hue: CGFloat(k) / 9, saturation: isWhite ? 0.1 : 0.8, brightness: isWhite ? 0.93 : 0.7, alpha: 1).setFill()
                c.fill(CGRect(x: k * 100, y: 900 - k * 90, width: 60, height: 900))
            }
        }
    }
}
