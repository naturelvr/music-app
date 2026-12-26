import SwiftUI

/// Test branch only: autoplay with a made-up taste and YouTube Music's real radios. The sound is made up.
@MainActor
enum AutoplayLab {
    nonisolated static let isOn = ProcessInfo.processInfo.environment["AUTOPLAY"] == "1"

    nonisolated static let gives = ProcessInfo.processInfo.environment["GIVE"] == "1"

    /// Gives any song a made-up sound, so that nothing depends on what YouTube lets GitHub's Macs play.
    nonisolated static func give(_ id: String) {
        guard isOn || gives, id.count == 11 else { return }
        let file = SavedSongs.folder.appending(path: id + ".m4a")
        guard !FileManager.default.fileExists(atPath: file.path),
              let source = Bundle.main.url(forResource: "tune\(Int(id.utf8.reduce(0) { $0 + UInt32($1) } % 4) + 1)", withExtension: "m4a") else { return }
        try? FileManager.default.copyItem(at: source, to: file)
    }

    private static var player: Player { AppModel.shared.player }
    private static func say(_ s: String) { QueueTest.log("AUTO \(s)") }
    private static func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static func find(_ name: String, video: Bool = false) async -> Song? {
        let song = (try? await YTMusicSearch().filtered(name, inVideos: video))?.first.map { ImportCandidate($0).song }
        if song == nil { say("not found: \(name)") }
        return song
    }

    private static func coming() -> [QueueEntry] {
        guard let at = player.currentIndex else { return [] }
        return player.queue.dropFirst(at + 1).filter { $0.source == .autoplay && !$0.isSkipped }
    }

    private static func list(_ title: String) {
        let artists = Dictionary(grouping: coming().compactMap(\.song), by: { SameSong.artistKey($0.artist) }).mapValues(\.count)
        say("\(title): now \(player.nowPlaying?.title ?? "-") [\(player.state)], \(coming().count) coming, most by one artist \(artists.values.max() ?? 0)")
        for (i, entry) in coming().enumerated() {
            guard let song = entry.song else { continue }
            say("  \(i + 1). \(song.title) – \(song.artist) | \(song.isVideo ? "VIDEO " : "")\(song.duration ?? "no length") \(song.artworkURL == nil ? "NO COVER" : "")")
        }
    }

    private static func waitForSongs(_ count: Int) async -> Double {
        let began = ContinuousClock.now
        while coming().count < count, ContinuousClock.now - began < .seconds(25) { await wait(0.05) }
        return (ContinuousClock.now - began).milliseconds
    }

    static func run() async {
        await wait(3)
        let log = AppModel.shared.history.log
        let day = 86_400.0
        for (n, name) in ["Save Your Tears The Weeknd", "Starboy The Weeknd", "Die For You The Weeknd", "The Hills The Weeknd",
                          "Mr. Brightside The Killers", "Somebody Told Me The Killers", "Take On Me a-ha", "Feel Good Inc. Gorillaz"].enumerated() {
            guard let song = await find(name) else { continue }
            for k in 0..<4 {
                let at = Date().addingTimeInterval(-day * Double(1 + n + k * 5))
                log.heard(log.start(song, byAutoplay: false, at: at), seconds: 200)
            }
        }
        for name in ["Levitating Dua Lipa", "Don't Start Now Dua Lipa", "New Rules Dua Lipa", "Heat Waves Glass Animals"] {
            guard let song = await find(name) else { continue }
            for k in 0..<4 {
                let at = Date().addingTimeInterval(-day * Double(1 + k) - 5000)
                log.heard(log.start(song, byAutoplay: true, at: at), seconds: 6, endedByNext: true)
            }
        }
        for name in ["Creep Radiohead", "Bitter Sweet Symphony The Verve", "Blue Monday New Order"] {
            if let song = await find(name), !AppModel.shared.likes.isLiked(song.videoID) { AppModel.shared.likes.toggle(song) }
        }
        guard let first = await find("Blinding Lights The Weeknd") else { return say("DONE without a song") }

        say("--- a song")
        player.playSingle(first, context: "Search")
        say("first songs after \(Int(await waitForSongs(1))) ms")
        say("the rest after \(Int(await waitForSongs(20))) ms more")
        await wait(2)
        list("from \(first.title) – \(first.artist)")
        let out = coming().compactMap(\.song).filter { $0.artist.contains("Dua Lipa") || $0.title.hasPrefix("Heat Waves") }
        say("skipped ones that came: \(out.count) (should be 0)")

        say("--- two early skips of one artist")
        let groups = Dictionary(grouping: coming(), by: { SameSong.artistKey($0.song?.artist ?? "") }).filter { $0.value.count >= 2 }
        if let (artist, songs) = groups.max(by: { $0.value.count < $1.value.count }) {
            player.moveUpcoming(songs[1].id, to: 0)
            player.moveUpcoming(songs[0].id, to: 0)
            let after = coming().dropFirst(2).first { SameSong.artistKey($0.song?.artist ?? "") != artist }
            say("\(artist) has \(songs.count) songs, the first other song after them is \(after?.title ?? "-")")
            await wait(2)
            player.next(); await wait(5); say("plays \(player.nowPlaying?.title ?? "-") [\(player.state)]")
            player.next(); await wait(5); say("plays \(player.nowPlaying?.title ?? "-") [\(player.state)]")
            player.next(); await wait(3); say("plays \(player.nowPlaying?.title ?? "-") [\(player.state)], should be \(after?.title ?? "-")")
            say("songs of \(artist) left: \(coming().filter { SameSong.artistKey($0.song?.artist ?? "") == artist }.count) (should be 0)")
        } else { say("no artist has two songs") }

        say("--- one heard for 33 s, then on to the end of the list")
        await wait(33)
        for _ in 0..<12 { player.next(); await wait(1.5) }
        await wait(12)
        list("after 12 songs")

        say("--- a music video")
        if let video = await find("Mr. Brightside The Killers official video", video: true) {
            say("video \(video.videoID) \(video.title)")
            player.playSingle(video, context: "Search")
            _ = await waitForSongs(20)
            await wait(2)
            list("from the video \(video.title)")
        }
        say("--- quickly past songs with moving covers, none saved")
        await MovingCovers.shared.clear()
        var moving: [Song] = []
        for name in ["STAY The Kid LAROI", "Espresso Sabrina Carpenter", "Stressed Out twenty one pilots", "I Ain't Worried OneRepublic",
                     "Kill Bill SZA", "Blinding Lights The Weeknd", "Dracula Tame Impala"] {
            if let song = await find(name) { moving.append(song) }
        }
        player.playList(moving + moving, startAt: 0, context: "Moving covers")
        for _ in 0..<(moving.count * 2 - 1) { await wait(3); player.next() }
        await wait(20)
        say("after skipping: \(player.nowPlaying?.title ?? "-") [\(player.state)]")

        for line in AppModel.shared.metrics.autoplayLog { say("WHY \(line)") }
        if let taste = player.taste { for line in await taste.weekLines() { say("WEEK \(line)") } }
        say("DONE")
    }
}
