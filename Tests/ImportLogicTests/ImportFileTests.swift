import Foundation
import Testing
@testable import ImportLogic

// All songs, names and dates here are made up. The layouts are the ones the services send (December 2026).

private struct NoInflate: Error {}

private func read(_ files: (name: String, text: String)...) throws -> ImportFileContents {
    var reader = ImportFileReader { _, _ in throw NoInflate() }
    for file in files { reader.add(Data(file.text.utf8), name: file.name) }
    return try reader.finish()
}

private func seconds(_ text: String) -> Int { ImportTime.seconds(text) ?? -1 }

@Suite("Import: Spotify's files")
struct SpotifyFileTests {
    private let playlists = """
    {"playlists":[{"name":"Road trip","lastModifiedDate":"2024-05-14","items":[
    {"track":{"trackName":"Long Way","artistName":"The Night Owls","albumName":"Maps","trackUri":"spotify:track:0123456789012345678901"},"episode":null,"localTrack":null,"addedDate":"2024-05-14"},
    {"track":{"trackName":1979,"artistName":"Somebody","albumName":"Years","trackUri":"spotify:track:0123456789012345678902"},"episode":null,"localTrack":null,"addedDate":"2024-05-15"},
    {"track":null,"episode":{"episodeName":"A talk"},"localTrack":null,"addedDate":"2024-05-15"},
    {"track":null,"episode":null,"localTrack":{"uri":"spotify:local:My+Band:Demos:First+Take%21:215"},"addedDate":"2024-05-16"},
    {"track":null,"episode":null,"localTrack":null,"addedDate":"2024-05-16"}]},
    {"name":"Empty","items":[]}]}
    """
    private let library = """
    {"tracks":[{"artist":"The Night Owls","album":"Maps","track":"Long Way","uri":"spotify:track:0123456789012345678901"},
    {"artist":null,"album":null,"track":null,"uri":"spotify:track:0123456789012345678909"}],"albums":[],"shows":[],"bannedTracks":[]}
    """

    @Test func playlistsAndLikedSongs() throws {
        // The names say nothing.
        let contents = try read(("a.txt", playlists), ("b.json", library))
        #expect(contents.service == .spotify)
        #expect(contents.playlists.count == 1)
        #expect(contents.playlists.first?.name == "Road trip")
        #expect(contents.playlists.first?.songs == [
            ImportSong(title: "Long Way", artist: "The Night Owls", album: "Maps", spotifyID: "0123456789012345678901"),
            ImportSong(title: "1979", artist: "Somebody", album: "Years", spotifyID: "0123456789012345678902"),
            ImportSong(title: "First Take!", artist: "My Band", album: "Demos", seconds: 215),
        ])
        #expect(contents.playlists.first?.addedAt.compactMap { $0 }.count == 3)
        #expect(contents.liked?.songs.map(\.title) == ["Long Way"])
        #expect(contents.unreadSongs == 2)
        #expect(contents.plays.isEmpty)
    }

    @Test func bothHistoriesTogetherCountOnce() throws {
        let year = """
        [{"endTime":"2024-05-14 18:22","artistName":"The Night Owls","trackName":"Long Way","msPlayed":200123},
        {"endTime":"2024-05-14 18:22","podcastName":"Talks","episodeName":"One","msPlayed":200000},
        {"endTime":"2024-05-14 19:00","artistName":"The Night Owls","trackName":"Long Way","msPlayed":5000}]
        """
        let extended = """
        [{"ts":"2024-05-14T18:22:41Z","ms_played":200123,"master_metadata_track_name":"Long Way","master_metadata_album_artist_name":"The Night Owls",
        "master_metadata_album_album_name":"Maps","spotify_track_uri":"spotify:track:0123456789012345678901","episode_name":null,"reason_end":"trackdone","skipped":false},
        {"ts":"2024-05-14T20:00:00Z","ms_played":12000,"master_metadata_track_name":"Other","master_metadata_album_artist_name":"Somebody",
        "master_metadata_album_album_name":null,"episode_name":null,"reason_end":"fwdbtn","skipped":true},
        {"ts":"2024-05-14T21:00:00Z","ms_played":60000,"master_metadata_track_name":null,"master_metadata_album_artist_name":null,"episode_name":"One","reason_end":"trackdone"},
        {"ts":"2024-05-14T22:00:00Z","ms_played":60000,"master_metadata_track_name":null,"master_metadata_album_artist_name":null,"episode_name":null},
        {"ts":"soon","ms_played":60000,"master_metadata_track_name":"Other","master_metadata_album_artist_name":"Somebody"}]
        """
        for files in [[year, extended], [extended, year]] {
            let contents = try read(("1.json", files[0]), ("2.json", files[1]), ("again.json", files[1]))
            #expect(contents.plays.count == 3)
            #expect(contents.plays.counted == 1)
            // The file that was read twice has its two bad lines twice.
            #expect(contents.unreadPlays == (files[1] == extended ? 4 : 2))
            let first = try #require(contents.plays.plays.first)
            #expect(first.start == seconds("2024-05-14T18:22:41Z") - 200)
            #expect(first.seconds == 200 && first.end == .finished)
            #expect(contents.plays.plays.last?.end == .skipped)
        }
    }
}

@Suite("Import: Apple's files")
struct AppleFileTests {
    private let tracks = """
    [{"Content Type":"Song","Track Identifier":101,"Title":"Long Way","Artist":"The Night Owls","Album":"Maps","Track Duration":200000,"Date Added To Library":"2023-01-05T10:00:00Z"},
    {"Content Type":"Song","Track Identifier":102,"Title":1979,"Artist":"Somebody","Album":"Years","Track Duration":180000,"Date Added To Library":"2024-01-05T10:00:00Z"},
    {"Content Type":"Song","Track Identifier":103,"Title":"Guest","Artist":"Third","Album":"Three","Playlist Only Track":true},
    {"Content Type":"Music Video","Track Identifier":104,"Title":"Film","Artist":"Third"},
    {"Content Type":"Song","Track Identifier":105,"Artist":"Nameless"}]
    """
    private let playlists = """
    [{"Container Type":"Playlist","Title":"Evening","Playlist Item Identifiers":[103,101,999]},{"Container Type":"Folder","Title":"Folder"}]
    """
    private let activity = """
    Artist Name,Song Name,Album Name,Event Type,Event Start Timestamp,Event End Timestamp,Event Received Timestamp,Play Duration Milliseconds,Media Duration In Milliseconds,Start Position In Milliseconds,End Position In Milliseconds,End Reason Type
    ,Long Way,Maps,PLAY_START,2024-05-14T18:00:00Z,,2024-05-14T18:00:01Z,,200000,0,,
    ,Long Way,Maps,PLAY_END,2024-05-14T18:00:00Z,2024-05-14T18:01:00Z,2024-05-14T18:01:01Z,60000,200000,0,60000,PLAYBACK_MANUALLY_PAUSED
    ,Long Way,Maps,PLAY_END,2024-05-14T18:05:00Z,2024-05-14T18:07:20Z,2024-05-14T18:07:21Z,140000,200000,60000,200000,NATURAL_END_OF_TRACK
    ,"Unknown, Song",Nowhere,PLAY_END,2024-05-14T19:00:00Z,,2024-05-14T19:03:00Z,100000,200000,0,100000,TRACK_SKIPPED_FORWARDS
    Third,Guest,,PLAY_END,,2024-05-14T20:00:30Z,2024-05-14T20:00:31Z,99999999,30000,0,30000,FAILED_TO_LOAD
    """

    @Test func theLibraryAndItsPlaylists() throws {
        let contents = try read(("x.json", playlists), ("y.json", tracks))
        #expect(contents.service == .apple)
        #expect(contents.playlists.map(\.name) == ["Evening"])
        #expect(contents.playlists.first?.songs.map(\.title) == ["Guest", "Long Way"])
        // Newest first; what is only in a playlist isn't in the library.
        #expect(contents.liked?.songs.map(\.title) == ["1979", "Long Way"])
        #expect(contents.liked?.songs.first?.seconds == 180)
        // The song without a title, and the one the library doesn't know.
        #expect(contents.unreadSongs == 2)
    }

    @Test func whatWasPlayed() throws {
        let contents = try read(("x.csv", activity), ("y.json", tracks))
        #expect(contents.plays.count == 2)
        #expect(contents.unreadPlays == 1)
        let plays = contents.plays.plays
        // Paused and gone on: one play. The artist comes from the library.
        #expect(contents.plays.songs[plays[0].song] == ImportedPlays.Song(title: "Long Way", artist: "The Night Owls", album: "Maps"))
        #expect(plays[0] == ImportedPlays.Play(song: plays[0].song, start: seconds("2024-05-14T18:00:00Z"), seconds: 200, end: .finished))
        // A length that can't be is cut to the song's.
        #expect(plays[1].seconds == 30 && plays[1].end == .stopped)
        #expect(plays[1].start == seconds("2024-05-14T20:00:00Z"))
    }

    @Test func daysFillInForTheDetailedTable() throws {
        let days = """
        Country,Track Identifier,Media type,Date Played,Hours,Play Duration Milliseconds,End Reason Type,Source Type,Play Count,Skip Count,Ignore For Recommendations,Track Reference,Track Description
        MK,1,AUDIO,20240514,"18, 19",400000,X,Y,2,0,,1,The Night Owls - Long Way
        MK,2,AUDIO,20240515,7,20000,X,Y,1,0,,2,Nowhere Man - Unknown - Live
        MK,3,AUDIO,20240515,7,20000,X,Y,1,0,,2,No dash
        """
        let alone = try read(("days.csv", days))
        #expect(alone.plays.count == 3)
        #expect(alone.plays.counted == 2)
        #expect(alone.unreadPlays == 1)
        #expect(alone.plays.songs.last?.title == "Unknown - Live")
        #expect(alone.plays.plays.first?.start == seconds("2024-05-14T18:00:00Z"))
        // With the detailed table, the days only help to find artists.
        let artist = "\nM,4,AUDIO,20240514,19,1,X,Y,1,0,,4,\"Finder - Unknown, Song\""
        let both = try read(("days.csv", days + artist), ("x.csv", activity), ("y.json", tracks))
        #expect(both.plays.count == 3)
        #expect(both.unreadPlays == 0)
        #expect(both.plays.songs.contains(ImportedPlays.Song(title: "Unknown, Song", artist: "Finder", album: "Nowhere")))
    }

    @Test func zipsInsideAZip() throws {
        let inner = MadeUpZip.make([("Apple Music Activity/Apple Music Library Tracks.json", Data(tracks.utf8))])
        let outer = MadeUpZip.make([("__MACOSX/._a.json", Data("[{".utf8)), ("Media/Apple_Media_Services.zip", inner), ("photo.jpg", Data([1, 2]))])
        var reader = ImportFileReader { _, _ in throw NoInflate() }
        reader.add(outer, name: "renamed.zip")
        #expect(try reader.finish().liked?.songs.count == 2)
    }
}

@Suite("Import: YouTube's files")
struct YouTubeFileTests {
    private let videos = "Video ID,Playlist Video Creation Timestamp\naaaaaaaaaa1,2024-05-14T18:22:31+00:00\naaaaaaaaaa2,2024-05-15T18:22:31+00:00\n,2024-05-15T18:22:31+00:00\n"

    private func history(_ before: String, _ after: String, _ count: Int = 12) -> String {
        let entries = (0..<count).map { i in
            """
            {"header":"YouTube Music","title":"\(before)\(["Long Way", "Other", "Third"][i % 3]) \(i)\(after)","titleUrl":"https://music.youtube.com/watch?v=aaaaaaaaa\(10 + i)",
            "subtitles":[{"name":"The Night Owls - Topic","url":"x"}],"time":"2024-05-14T18:22:\(10 + i).123Z","products":["YouTube"]}
            """
        }
        return "[" + (entries + [
            #"{"header":"YouTube","title":"Watched A film","titleUrl":"https://www.youtube.com/watch?v=bbbbbbbbbbb","subtitles":[{"name":"Films"}],"time":"2024-05-14T18:22:31.123Z"}"#,
            #"{"header":"YouTube Music","title":"Watched a video that has been removed","time":"2024-05-14T18:22:31.123Z"}"#,
        ]).joined(separator: ",") + "]"
    }

    @Test func playlistsGetTheirRealNames() throws {
        let list = "Playlist ID,Add new videos to top,Playlist Title (Original),Playlist Visibility\nPLabcdefghijklmnop,False,Road trip / 2024?,Private\n"
        let contents = try read(("Road trip _ 2024_-videos.csv", videos), ("Listen-Videos.csv", videos), ("lists.csv", list))
        #expect(contents.service == .youtube)
        #expect(contents.playlists.map(\.name) == ["Road trip / 2024?", "Listen"])
        #expect(contents.playlists.first?.songs.map(\.videoID) == ["aaaaaaaaaa1", "aaaaaaaaaa2"])
        #expect(contents.playlists.first?.addedAt.first == Date(timeIntervalSince1970: Double(seconds("2024-05-14T18:22:31Z"))))
        #expect(YouTubeFiles.playlistName("Rock-Pop-videos(1).csv") == "Rock-Pop")
    }

    @Test func theLibrary() throws {
        let contents = try read(("Bibliothek.csv", "Video-ID,Titel,Album,Name 1,Name 2\naaaaaaaaaa1,Long Way,Maps,The Night Owls,Guest\naaaaaaaaaa2,Alone,,Somebody,\n"))
        #expect(contents.liked?.songs == [
            ImportSong(title: "Long Way", artist: "The Night Owls, Guest", album: "Maps", videoID: "aaaaaaaaaa1"),
            ImportSong(title: "Alone", artist: "Somebody", videoID: "aaaaaaaaaa2"),
        ])
    }

    @Test(arguments: [("Watched ", ""), ("Гледавте ", ""), ("", " angesehen"), ("Hai guardato ", "")])
    func historyInAnyLanguage(before: String, after: String) throws {
        let contents = try read(("watch-history.json", history(before, after)))
        #expect(contents.plays.count == 12)
        #expect(contents.plays.counted == 12)
        #expect(contents.unreadPlays == 1)
        #expect(contents.plays.songs.first == ImportedPlays.Song(title: "Long Way 0", artist: "The Night Owls", videoID: "aaaaaaaaa10"))
        #expect(contents.plays.plays.first?.seconds == nil)
    }

    @Test func historyAsAPageIsSaid() throws {
        let page = "<html><body><a href=\"https://music.youtube.com/watch?v=aaaaaaaaaa1\">Long Way</a></body></html>"
        let contents = try read(("watch-history.html", page))
        #expect(contents.hasUnreadableHistory && contents.plays.isEmpty)
        #expect(throws: ImportFileProblem.unknown) { try read(("index.html", "<html>hello</html>")) }
    }
}

@Suite("Import: wrong files")
struct WrongFileTests {
    @Test func sayWhatIsWrong() throws {
        #expect(throws: ImportFileProblem.unknown) { try read(("a.json", #"{"hello":1}"#)) }
        #expect(throws: ImportFileProblem.unknown) { try read(("a.csv", "Name,Age\nAna,5\n")) }
        #expect(throws: ImportFileProblem.unknown) { try read(("a.json", "[1,2,3]")) }
        #expect(throws: ImportFileProblem.unknown) { try read(("a.txt", "")) }
        #expect(throws: ImportFileProblem.unknown) { try read() }
        func reading(_ data: Data) throws -> ImportFileContents {
            var reader = ImportFileReader { _, _ in throw NoInflate() }
            reader.add(data, name: "a.zip")
            return try reader.finish()
        }
        let zip = MadeUpZip.make([("a.csv", Data("hello".utf8))])
        #expect(throws: ImportFileProblem.damaged) { try reading(zip.prefix(50)) }
        #expect(throws: ImportFileProblem.needsPassword) { try reading(MadeUpZip.make([("a.csv", Data("hello".utf8))], flags: 1)) }
        #expect(throws: ImportFileProblem.unknown) { try reading(zip) }
    }

    @Test func twoServicesAtOnce() {
        let spotify = #"[{"endTime":"2024-05-14 18:22","artistName":"A","trackName":"B","msPlayed":200123}]"#
        let youtube = "Video ID,Time\naaaaaaaaaa1,2024-05-14T18:22:31+00:00\n"
        #expect(throws: ImportFileProblem.severalServices) { try read(("a.json", spotify), ("b.csv", youtube)) }
    }

    @Test func aFileThatWasCutOffKeepsWhatIsThere() throws {
        let cut = #"[{"endTime":"2024-05-14 18:22","artistName":"A","trackName":"B","msPlayed":200123},{"endTime":"2024-05-1"#
        let contents = try read(("a.json", cut))
        #expect(contents.plays.count == 1 && contents.unreadPlays == 1)
    }
}
