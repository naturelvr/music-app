import Foundation
import Testing
@testable import ImportLogic

private func song(_ title: String, _ artist: String, _ seconds: Double? = 200, album: String? = nil, explicit: Bool? = false) -> ImportSong {
    ImportSong(title: title, artist: artist, album: album, seconds: seconds, isExplicit: explicit)
}

private func candidate(_ title: String, _ artist: String, _ duration: String? = "3:20", album: String? = nil, explicit: Bool = false,
                       kind: ImportCandidate.Kind = .song, id: String = "a") -> ImportCandidate {
    ImportCandidate(videoID: id, title: title, artist: artist, album: album, duration: duration, isExplicit: explicit, kind: kind)
}

private func choices(_ song: ImportSong, _ candidates: ImportCandidate...) -> [ImportChoice] {
    let judge = ImportMatch.Judge(song)
    let ranked = candidates.enumerated().compactMap { place, candidate in
        var candidate = candidate
        candidate.videoID = "video\(place)"
        return judge.ranked(candidate, place: place)
    }
    return ImportMatch.choices(ranked, for: song)
}

private func isSure(_ song: ImportSong, _ found: ImportCandidate) -> Bool {
    let all = choices(song, found)
    return all.count == 1 && all[0].doubt == nil
}

@Suite("Import: names")
struct ImportNameTests {
    @Test func foldingMakesNamesEqual() {
        #expect(ImportText.fold("Beyoncé & JAY-Z") == "beyonce jay z")
        #expect(ImportText.fold("Македонија") == "makedonija")
        #expect(ImportText.fold("Ќерка ѓавол й") == "kjerka gjavol j")
        #expect(ImportText.fold("Don’t Stop") == "dont stop")
        #expect(ImportText.fold("Björk Røyksopp Łódź") == "bjork royksopp lodz")
        #expect(ImportText.fold("ＦＵＬＬ　Width") == "full width")
        #expect(ImportText.fold("뉴진스 (NewJeans)") == "뉴진스 newjeans")
        #expect(ImportText.fold("And") == "and")
        #expect(ImportText.isSame("saska", "sashka"))
        #expect(ImportText.isClose("everythinggoes", "everythinqgoes"))
        #expect(!ImportText.isClose("halo", "hala"))
    }

    @Test func titlesComeApart() {
        let one = ImportName.pieces(of: "Zombie (Live) [2018 Remaster] - Single Edit")
        #expect(one.core == "Zombie")
        #expect(one.extras == ["Single Edit", "Live", "2018 Remaster"])
        let two = ImportName.pieces(of: "No Love ft. Lil Wayne")
        #expect(two.core == "No Love")
        #expect(two.extras == ["feat Lil Wayne"])
        #expect(ImportName.pieces(of: "- Song").core == "- Song")
        #expect(ImportName.pieces(of: "Anti-Hero").core == "Anti-Hero")
        #expect(ImportName.artists(in: "A, B & C feat. D x E") == ["A", "B", "C", "D", "E"])
        #expect(ImportName.artists(in: "Florence and the Machine") == ["Florence", "the Machine"])
        #expect(ImportName.artists(in: "X") == ["X"])
    }

    @Test func versionsAreRead() {
        #expect(ImportName(title: "Zombie (Live at Wembley)", artist: "A").versions == ["live"])
        #expect(ImportName(title: "Zombie - 2011 Remaster", artist: "A").versions.isEmpty)
        #expect(ImportName(title: "Love Story (Taylor’s Version)", artist: "A").versions == ["re-recorded"])
        #expect(ImportName(title: "Halo - Tiësto Mix", artist: "A").versions == ["remix"])
        #expect(ImportName(title: "Detroit Rock City", artist: "A Tribute to Kiss").versions == ["cover"])
        #expect(ImportName(title: "Song", artist: "A", album: "MTV Unplugged").albumVersions == ["acoustic"])
        #expect(ImportName(title: "Another Brick, Pt. 2", artist: "A").numbers == ["2"])
        #expect(ImportName.isMasked("F**k You", "Fuck You"))
        #expect(!ImportName.isMasked("F**k You", "Thank You"))
    }
}

@Suite("Import: is it the same song?")
struct ImportMatchTests {
    @Test func theSameSongIsSure() {
        #expect(isSure(song("Zombie", "The Cranberries", 306), candidate("Zombie", "The Cranberries", "5:06")))
        #expect(isSure(song("Smells Like Teen Spirit - Remastered 2021", "Nirvana", 301), candidate("Smells Like Teen Spirit", "Nirvana", "5:02")))
        #expect(isSure(song("No Love (feat. Lil Wayne)", "Eminem", 299), candidate("No Love", "Eminem & Lil Wayne", "5:00")))
        #expect(isSure(song("Чија си", "Влатко Стефановски"), candidate("Čija si", "Vlatko Stefanovski")))
        #expect(isSure(song("September", "Earth, Wind & Fire", 215), candidate("September", "Earth, Wind & Fire", "3:36")))
        #expect(isSure(song("F**k You", "Lily Allen", 213), candidate("Fuck You", "Lily Allen", "3:34")))
    }

    @Test func otherSongsAreLeftOut() {
        #expect(choices(song("Zombie", "The Cranberries"), candidate("Dreams", "The Cranberries")).isEmpty)
        #expect(choices(song("Zombie", "The Cranberries", 306), candidate("Zombie", "Bad Wolves", "4:15")).isEmpty)
    }

    @Test func otherVersionsAreNeverSure() {
        let live = choices(song("Don't Speak", "No Doubt", 263), candidate("Don't Speak (Live)", "No Doubt", "5:03"))
        #expect(live.first?.doubt == ImportDoubt(version: "live", secondsOff: 40))
        #expect(!isSure(song("Halo", "Beyoncé", 261), candidate("Halo (Karaoke Version)", "Beyoncé", "4:21")))
        #expect(!isSure(song("Love Story (Taylor's Version)", "Taylor Swift", 235), candidate("Love Story", "Taylor Swift", "3:55")))
        #expect(!isSure(song("Detroit Rock City", "KISS", 229), candidate("Detroit Rock City", "A Tribute to Peter Criss & Kiss", "3:49")))
        #expect(!isSure(song("Another Brick in the Wall, Pt. 2", "Pink Floyd", 238), candidate("Another Brick in the Wall, Pt. 1", "Pink Floyd", "3:58")))
        // Only the album says "live": sure when the length agrees, not when it doesn't.
        #expect(isSure(song("Alive", "A", 200), candidate("Alive", "A", "3:20", album: "Live in Paris")))
        #expect(!isSure(song("Alive", "A", 196), candidate("Alive", "A", "3:20", album: "Live in Paris")))
    }

    @Test func lengthDecides() {
        #expect(!isSure(song("Dreams", "Fleetwood Mac", 257), candidate("Dreams", "Fleetwood Mac", "5:00")))
        let far = choices(song("Dreams", "Fleetwood Mac", 257), candidate("Dreams", "Fleetwood Mac", "5:00"))
        #expect(far.first?.doubt == ImportDoubt(secondsOff: 43))
    }

    @Test func videosAndOtherArtistsAreMarked() {
        let video = choices(song("Zombie", "The Cranberries", 306), candidate("Zombie", "The Cranberries", "5:28", kind: .officialVideo))
        #expect(video.first?.doubt == ImportDoubt(video: .official, secondsOff: 22))
        #expect(isSure(song("Zombie", "The Cranberries", 306), candidate("Zombie", "The Cranberries", "5:07", kind: .officialVideo)))
        let upload = choices(song("Лено мори", "Анета и Молика", 209),
                             candidate("ANETA I MOLIKA - LENO MORI (Official Video)", "IN MEDIA GROUP", "3:29", kind: .video))
        #expect(upload.first?.doubt == ImportDoubt(video: .upload))
        let other = choices(song("Linger", "The Cranberries", 274), candidate("Linger", "Royel Otis", "4:35"))
        #expect(other.first?.doubt == ImportDoubt(isOtherArtist: true))
    }

    @Test func explicitVersionsAreKept() {
        let explicit = song("Song", "Artist", explicit: true)
        #expect(choices(explicit, candidate("Song", "Artist")).first?.doubt == ImportDoubt(maybeClean: true))
        let both = choices(explicit, candidate("Song", "Artist"), candidate("Song", "Artist", explicit: true))
        #expect(both.count == 1 && both[0].doubt == nil && both[0].candidate.isExplicit)
        #expect(isSure(song("Song", "Artist", explicit: nil), candidate("Song", "Artist")))
    }

    @Test func theAlbumsVersionComesFirst() {
        let all = choices(song("Song", "Artist", album: "Album (Deluxe)"), candidate("Song", "Artist", album: "Hits"),
                          candidate("Song", "Artist", album: "Album"))
        #expect(all.map(\.candidate.album) == ["Album"])
    }

    @Test func doubtfulOnesAreAtMostThree() {
        let found = choices(song("Song", "Artist", 100), candidate("Song", "Artist", "3:20"), candidate("Song", "Artist", "3:30"),
                            candidate("Song (Live)", "Artist", "3:40"), candidate("Song", "Artist", "2:00"))
        #expect(found.map(\.candidate.duration) == ["2:00", "3:20", "3:30"])
    }

    @Test func withoutALengthVersionsHaveToAgree() {
        let unknown = song("Song", "Artist", nil, album: "Album", explicit: nil)
        #expect(choices(unknown, candidate("Song", "Artist", "3:20"), candidate("Song", "Artist", "3:24")).count == 1)
        #expect(choices(unknown, candidate("Song", "Artist", "3:20"), candidate("Song", "Artist", "3:24")).first?.doubt == nil)
        let apart = choices(unknown, candidate("Song", "Artist", "3:20"), candidate("Song", "Artist", "4:24"))
        #expect(apart.count == 2 && apart[0].doubt == ImportDoubt(isLengthUnknown: true))
        let sameAlbum = choices(unknown, candidate("Song", "Artist", "3:20"), candidate("Song", "Artist", "4:24", album: "Album"))
        #expect(sameAlbum.map(\.candidate.duration) == ["4:24"])
    }

    @Test func questionsForYouTube() {
        let all = ImportMatch.queries(for: song("F**k It (I Don't Want You Back)", "Eamon"))
        #expect(all.map(\.text) == ["F**k It (I Don't Want You Back) Eamon", "It Eamon", "It Eamon"])
        #expect(all.map(\.inVideos) == [false, false, true])
        #expect(ImportMatch.queries(for: song("Halo", "Beyoncé")).count == 2)
    }
}

@Suite("Import: links")
struct ImportLinkTests {
    private let id = "37i9dQZF1DXcBWIGoYBM5M"

    @Test func spotify() {
        for text in ["https://open.spotify.com/playlist/\(id)?si=abc", "open.spotify.com/playlist/\(id)",
                     "https://open.spotify.com/intl-de/playlist/\(id)", "https://open.spotify.com/user/me/playlist/\(id)",
                     "spotify:playlist:\(id)", "Listen to this: https://open.spotify.com/playlist/\(id)\nenjoy"] {
            #expect(ImportLink(text) == .spotify(id))
        }
        #expect(ImportLink("https://open.spotify.com/album/\(id)") == .other(.spotify))
        #expect(ImportLink("https://open.spotify.com/playlist/short") == .other(.spotify))
        #expect(ImportLink("https://spotify.link/AbCdEf?x=1") == URL(string: "https://spotify.link/AbCdEf").map(ImportLink.short))
    }

    @Test func apple() throws {
        let page = try #require(URL(string: "https://music.apple.com/mk/playlist/pl.u-AbC123def"))
        #expect(ImportLink("https://music.apple.com/mk/playlist/road-trip/pl.u-AbC123def?l=en") == .apple(page))
        let bare = try #require(URL(string: "https://music.apple.com/us/playlist/pl.f4d106fed2bd41149aaacabb233eb5eb"))
        #expect(ImportLink("https://music.apple.com/playlist/pl.f4d106fed2bd41149aaacabb233eb5eb") == .apple(bare))
        #expect(ImportLink("https://music.apple.com/library/playlist/p.AbCdEfG") == .other(.apple))
        #expect(ImportLink("https://music.apple.com/us/album/x/123") == .other(.apple))
    }

    @Test func anythingElse() {
        #expect(ImportLink("road trip") == nil)
        #expect(ImportLink("https://example.com/playlist/\(id)") == nil)
        #expect(ImportLink("https://open.spotify.com.example.com/playlist/\(id)") == nil)
        #expect(ImportLink("") == nil)
    }
}

/// Autoplay plays the song, not its music video (0.50.0).
@Suite struct SongOfAVideoTests {
    /// The best song among the candidates, asked the way the app does it.
    private func found(_ title: String, by artist: String, among candidates: [ImportCandidate]) -> String? {
        for wanted in ImportMatch.readings(title: title, artist: artist) {
            let judge = ImportMatch.Judge(wanted)
            let ranked = candidates.enumerated().compactMap { judge.ranked($1, place: $0) }
            if let best = ImportMatch.choices(ranked, for: wanted).first(where: ImportMatch.isSongItself) { return best.candidate.videoID }
        }
        return nil
    }

    private func song(_ id: String, _ title: String, _ artist: String, _ length: String, album: String? = nil) -> ImportCandidate {
        ImportCandidate(videoID: id, title: title, artist: artist, album: album, duration: length)
    }

    @Test func officialVideo() {
        #expect(found("Blue Harbour (Official Video)", by: "The Lanterns", among: [
            song("live", "Blue Harbour (Live)", "The Lanterns", "5:01"), song("it", "Blue Harbour", "The Lanterns", "3:20"),
        ]) == "it")
    }

    @Test func uploadWithBothNamesInTheTitle() {
        let readings = ImportMatch.readings(title: "The Lanterns - Blue Harbour (Official Video)", artist: "Some Channel")
        #expect(readings.first == ImportSong(title: "Blue Harbour", artist: "The Lanterns"))
        #expect(readings.count == 2)
        #expect(found("The Lanterns - Blue Harbour (Official Video) [4K]", by: "Some Channel", among: [song("it", "Blue Harbour", "The Lanterns", "3:20")]) == "it")
    }

    @Test func aLiveVideoHasNoSong() {
        #expect(ImportMatch.readings(title: "The Lanterns - Blue Harbour (Live at Home)", artist: "x").first?.title == "Blue Harbour (Live at Home)")
        #expect(found("The Lanterns - Blue Harbour (Live at Home)", by: "x", among: [song("studio", "Blue Harbour", "The Lanterns", "3:20")]) == nil)
        #expect(found("Blue Harbour", by: "The Lanterns", among: [song("live", "Blue Harbour (Live)", "The Lanterns", "3:20")]) == nil)
    }

    @Test func anotherSongIsNotIt() {
        #expect(found("Blue Harbour", by: "The Lanterns", among: [
            song("other", "Blue Harbour", "Somebody Else", "3:20"), song("next", "Green Harbour Road", "The Lanterns", "3:20"),
        ]) == nil)
        let video = ImportCandidate(videoID: "v", title: "Blue Harbour", artist: "The Lanterns", duration: "3:20", kind: .officialVideo)
        #expect(found("Blue Harbour", by: "The Lanterns", among: [video]) == nil)
    }
}
