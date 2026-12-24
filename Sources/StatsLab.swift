import SwiftUI

/// Test branch only: a made-up listening history of six years, to look at the statistics.
@MainActor
enum StatsLab {
    nonisolated static let isOn = ProcessInfo.processInfo.environment["STATS"] == "1"

    private static func say(_ s: String) { QueueTest.log("STATS \(s)") }

    /// The picture that is shared, at full size.
    static func keep(_ image: UIImage?) {
        guard isOn, let data = image?.pngData() else { return }
        try? data.write(to: .documentsDirectory.appending(path: "shared.png"))
        say("picture \(image.map { "\($0.size) x\($0.scale)" } ?? "-")")
    }

    private struct Dice: RandomNumberGenerator {
        var state: UInt64 = 7
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    private static let songs: [(String, String, String)] = [
        ("Blinding Lights", "The Weeknd", "After Hours"), ("Save Your Tears", "The Weeknd", "After Hours"), ("Starboy", "The Weeknd, Daft Punk", "Starboy"),
        ("Kill Bill", "SZA", "SOS"), ("Snooze", "SZA", "SOS"), ("Good Days", "SZA", "SOS"),
        ("Do I Wanna Know?", "Arctic Monkeys", "AM"), ("R U Mine?", "Arctic Monkeys", "AM"), ("505", "Arctic Monkeys", "Favourite Worst Nightmare"),
        ("Mr. Brightside", "The Killers", "Hot Fuss"), ("Somebody Told Me", "The Killers", "Hot Fuss"),
        ("Creep", "Radiohead", "Pablo Honey"), ("Karma Police", "Radiohead", "OK Computer"), ("No Surprises", "Radiohead", "OK Computer"),
        ("Someone Like You", "Adele", "21"), ("Hello", "Adele", "25"), ("Zombie", "The Cranberries", "No Need To Argue"),
        ("Linger", "The Cranberries", "Everybody Else Is Doing It, So Why Can't We?"), ("Bohemian Rhapsody", "Queen", "A Night At The Opera"),
        ("Video Games", "Lana Del Rey", "Born To Die"), ("Summertime Sadness", "Lana Del Rey", "Born To Die"), ("Too Sweet", "Hozier", "Unheard"),
        ("Take Me to Church", "Hozier", "Hozier"), ("Wonderwall", "Oasis", "(What's The Story) Morning Glory?"), ("Billie Jean", "Michael Jackson", "Thriller"),
        ("Levitating (feat. DaBaby)", "Dua Lipa", "Future Nostalgia"), ("Espresso", "Sabrina Carpenter", "Espresso"), ("As It Was", "Harry Styles", "Harry's House"),
        ("Heat Waves", "Glass Animals", "Dreamland"), ("Redbone", "Childish Gambino", "Awaken, My Love!"),
    ]

    static func run() async {
        let model = AppModel.shared
        var dice = Dice()
        let now = Int(Date().timeIntervalSince1970), day = 86_400
        var spotify = ImportedPlays()
        let many = songs.map { ImportedPlays.Song(title: $0.0, artist: $0.1, album: $0.2) }
            + (0..<1500).map { ImportedPlays.Song(title: "Nobody's song \($0)", artist: "Nobody \($0 % 260)", album: "Album \($0 % 400)") }
        for _ in 0..<60_000 {
            // The first songs far more often, evenings, more in some months.
            let place = Double.random(in: 0..<1, using: &dice)
            let song = many[place < 0.35 ? Int(pow(place / 0.35, 2) * Double(songs.count)) : Int(pow((place - 0.35) / 0.65, 1.5) * Double(many.count))]
            let ago = Int(pow(Double.random(in: 0..<1, using: &dice), 1.3) * Double(2100 * day)) + 6 * day
            let hour = [8, 9, 13, 17, 18, 20, 21, 21, 22, 22, 22, 23, 0].randomElement(using: &dice)!
            let start = (now - ago) / day * day + (hour - 1) * 3600 + Int.random(in: 0..<3600, using: &dice)
            let isShort = Int.random(in: 0..<12, using: &dice) == 0
            spotify.add(song, start: start, seconds: isShort ? .random(in: 2..<29, using: &dice) : .random(in: 120..<260, using: &dice), end: isShort ? .skipped : .finished)
        }
        let began = ContinuousClock.now
        await model.imports.history.add(spotify, from: .spotify)
        say("60,000 plays added in \(Int((ContinuousClock.now - began).milliseconds)) ms")

        // Vela's own: some plays from before the log, and the last days.
        for (n, name) in ["Blinding Lights The Weeknd", "Kill Bill SZA", "Not Like Us Kendrick Lamar", "Creep Radiohead", "Birds of a Feather Billie Eilish"].enumerated() {
            var found: [Song] = []
            do { found = try await YTMusicSearch().filtered(name, inVideos: false).map { ImportCandidate($0).song } } catch { say("search: \(error)") }
            guard let song = found.first else { say("not found: \(name)"); continue }
            for k in 0..<(9 - n) {
                let at = Date().addingTimeInterval(-Double(day) * (k < 4 ? 20 + Double(k) : Double(k - 4)) - Double(n) * 900)
                model.history.record(song, at: at)
                if k >= 4 { model.history.log.heard(model.history.log.start(song, byAutoplay: false, at: at), seconds: k == 5 ? 12 : 190, endedByNext: k == 5) }
            }
        }
        for round in 1...2 {
            let began = ContinuousClock.now
            await model.stats.refresh()
            say("counted in \(Int((ContinuousClock.now - began).milliseconds)) ms (\(round))")
        }
        guard let edition = model.stats.edition else { return say("no numbers") }
        for period in StatsPeriod.shown + [.own(from: edition.today - 400, to: edition.today - 300)] {
            let began = ContinuousClock.now
            let report = edition.book.report(period.days(today: edition.today), today: edition.today)
            say("\(period): \(report.plays) plays, \(report.minutes) min, songs \(report.songs.count), artists \(report.artists.count), albums \(report.albums.count), bars \(report.bars.values.count) \(report.bars.unit), new \(report.newArtists?.count ?? -1), skipped \(report.skipped.count), no time \(report.withoutTime), no date \(report.withoutDate) | \(Int((ContinuousClock.now - began).milliseconds)) ms")
            say("  songs \(report.songs.byPlays.prefix(5).map { "\(edition.book.songs[$0.item].shown.title) \($0.plays)" })")
            say("  artists \(report.artists.byPlays.prefix(4).map { "\(edition.book.artists[$0.item].name) \($0.plays)" }), albums \(report.albums.byPlays.prefix(4).map { "\(edition.book.albums[$0.item].title) \($0.plays)" })")
        }
        say("years \(edition.years.map { "\($0.year): \($0.time), longest \($0.longestDay.map { "\(StatsStrings.longestDay($0.day, seconds: $0.seconds))" } ?? "-")" })")
        for copy in edition.book.songs.prefix(6).map(\.shown) { say("copy \(copy.title) – \(copy.artist) id \(copy.videoID.isEmpty ? "-" : "known") cover \(copy.artworkURL == nil ? "-" : "yes") album \(copy.album ?? "-")") }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("vela.stats" as CFString), nil, nil, true)
        say("READY")
    }
}
