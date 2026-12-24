import Foundation

/// Spotify's "Account data" (playlists, liked songs, a year of history) and "Extended streaming history".
struct SpotifyFiles {
    var unreadFiles: [String] = []
    private var playlists: [ServicePlaylist] = []
    private var liked: [ImportSong]?
    private var plays = ImportedPlays()
    private var unreadPlays = 0
    private var unreadSongs = 0

    func contents() -> ImportFileContents {
        var contents = ImportFileContents(service: .spotify)
        contents.playlists = playlists
        contents.liked = liked.flatMap { $0.isEmpty ? nil : ServicePlaylist(name: "", songs: $0) }
        contents.plays = plays.withoutRepeats()
        contents.unreadPlays = unreadPlays
        contents.unreadSongs = unreadSongs
        contents.unreadFiles = unreadFiles
        return contents
    }

    static func looksLikePlaylists(_ data: Data) -> Bool {
        data.prefix(400).range(of: Data("\"playlists\"".utf8)) != nil
    }

    mutating func read(_ object: ImportJSON.Object) {
        if let lists = object["playlists"] as? [Any], lists.isEmpty || ImportJSON.at(lists, 0, "items") != nil {
            for list in lists { readPlaylist(list) }
        }
        // YourLibrary.json also names what else is saved; a list with only "tracks" could be anybody's.
        if let tracks = object["tracks"] as? [Any], object["albums"] != nil || object["bannedTracks"] != nil || object["shows"] != nil {
            var songs: [ImportSong] = []
            for row in tracks {
                if let title = ImportJSON.text(ImportJSON.at(row, "track")), let artist = ImportJSON.text(ImportJSON.at(row, "artist")) {
                    songs.append(ImportSong(title: title, artist: artist, album: ImportJSON.text(ImportJSON.at(row, "album")),
                                            spotifyID: ServicePages.spotifyID(ImportJSON.at(row, "uri"))))
                } else {
                    unreadSongs += 1
                }
            }
            liked = (liked ?? []) + songs
        }
    }

    private mutating func readPlaylist(_ list: Any) {
        guard let rows = ImportJSON.at(list, "items") as? [Any] else { return }
        var playlist = ServicePlaylist(name: ImportJSON.text(ImportJSON.at(list, "name")) ?? "Spotify", songs: [])
        for row in rows {
            let song: ImportSong
            if let title = ImportJSON.text(ImportJSON.at(row, "track", "trackName")),
               let artist = ImportJSON.text(ImportJSON.at(row, "track", "artistName")) {
                song = ImportSong(title: title, artist: artist, album: ImportJSON.text(ImportJSON.at(row, "track", "albumName")),
                                  spotifyID: ServicePages.spotifyID(ImportJSON.at(row, "track", "trackUri")))
            } else if let local = Self.localSong(ImportJSON.at(row, "localTrack", "uri") ?? ImportJSON.at(row, "track", "trackUri")) {
                song = local
            } else {
                // Episodes and audiobooks aren't songs.
                if ImportJSON.at(row, "episode") == nil, ImportJSON.at(row, "audiobook") == nil { unreadSongs += 1 }
                continue
            }
            playlist.songs.append(song)
            playlist.addedAt.append(ImportJSON.text(ImportJSON.at(row, "addedDate")).flatMap(ImportTime.seconds)
                .map { Date(timeIntervalSince1970: Double($0)) })
        }
        if !playlist.songs.isEmpty { playlists.append(playlist) }
    }

    /// A file from the computer: "spotify:local:Artist:Album:Title:215".
    static func localSong(_ uri: Any?) -> ImportSong? {
        guard let uri = uri as? String, uri.hasPrefix("spotify:local:") else { return nil }
        let parts = uri.dropFirst("spotify:local:".count).split(separator: ":", omittingEmptySubsequences: false)
            .map { $0.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String($0) }
        guard parts.count >= 3, !parts[2].isEmpty else { return nil }
        return ImportSong(title: parts[2], artist: parts[0], album: parts[1].isEmpty ? nil : parts[1],
                          seconds: parts.count > 3 ? Double(parts[3]) : nil)
    }

    // MARK: History

    static func isHistory(_ first: ImportJSON.Object) -> Bool {
        first["ts"] != nil && first["ms_played"] != nil || first["endTime"] != nil && first["msPlayed"] != nil
    }

    mutating func readHistory(_ data: Data, name: String) {
        let isList = ImportJSON.forEach(in: data) { element in
            guard let row = element as? ImportJSON.Object else {
                unreadPlays += 1
                return
            }
            // Podcasts, audiobooks and videos aren't songs.
            let isSpoken = ImportJSON.text(row["episode_name"]) != nil || ImportJSON.text(row["spotify_episode_uri"]) != nil
                || ImportJSON.text(row["audiobook_title"]) != nil || ImportJSON.text(row["podcastName"]) != nil
            if isSpoken { return }
            guard let title = ImportJSON.text(row["master_metadata_track_name"] ?? row["trackName"]),
                  let artist = ImportJSON.text(row["master_metadata_album_artist_name"] ?? row["artistName"]),
                  let end = ImportJSON.text(row["ts"] ?? row["endTime"]).flatMap(ImportTime.seconds),
                  let played = ImportJSON.number(row["ms_played"] ?? row["msPlayed"]), played >= 0, played < 86_400_000 else {
                unreadPlays += 1
                return
            }
            let seconds = Int((played / 1000).rounded())
            let song = ImportedPlays.Song(title: title, artist: artist, album: ImportJSON.text(row["master_metadata_album_album_name"]))
            plays.add(song, start: end - seconds, seconds: seconds,
                      end: Self.end(ImportJSON.text(row["reason_end"]), isSkipped: ImportJSON.bool(row["skipped"]) ?? false))
        }
        if !isList { unreadFiles.append(name) }
    }

    private static func end(_ reason: String?, isSkipped: Bool) -> ImportedPlays.End {
        switch reason {
        case "trackdone": .finished
        case "fwdbtn", "backbtn", "clickrow": .skipped
        case nil, "": isSkipped ? .skipped : .unknown
        default: isSkipped ? .skipped : .stopped
        }
    }
}
