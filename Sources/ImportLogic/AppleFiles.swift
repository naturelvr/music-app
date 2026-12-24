import Foundation

/// Apple's "Apple Media Services information": the library, its playlists and what was played. Two tables have
/// plays; the detailed one is used when it is there. It often leaves the artist out, which the library knows.
struct AppleFiles {
    var unreadFiles: [String] = []

    private struct Row {
        var title: String
        var album: String
        var artist: String
        var start: Int
        var seconds: Int
        var end: ImportedPlays.End
        var isPaused: Bool
        /// Where in the song it began and stopped, in milliseconds.
        var from: Double?
        var to: Double?
    }

    private struct Track {
        var song: ImportSong
        var addedAt: Date?
        var isInLibrary: Bool
    }

    private var tracks: [Track] = []
    private var trackPlaces: [String: Int] = [:]
    private var playlists: [(name: String, ids: [String])] = []
    private var rows: [Row] = []
    private var days: [Row] = []
    private var unreadPlays = 0
    private var unreadDays = 0
    private var unreadSongs = 0

    // MARK: The library

    mutating func readList(_ data: Data, first: ImportJSON.Object) {
        if first["Container Type"] != nil || first["Playlist Item Identifiers"] != nil {
            ImportJSON.forEach(in: data) { element in
                guard let name = ImportJSON.text(ImportJSON.at(element, "Title")),
                      let ids = ImportJSON.at(element, "Playlist Item Identifiers") as? [Any], !ids.isEmpty else { return }
                playlists.append((name, ids.compactMap { ImportJSON.text($0) }))
            }
        } else if first["Title"] != nil, first["Artist"] != nil || first["Track Identifier"] != nil || first["Album Artist"] != nil {
            ImportJSON.forEach(in: data) { element in readTrack(element) }
        }
    }

    private mutating func readTrack(_ element: Any?) {
        func text(_ name: String) -> String? { ImportJSON.text(ImportJSON.at(element, name)) }
        if let kind = text("Content Type"), kind.caseInsensitiveCompare("song") != .orderedSame { return }
        guard let title = text("Title"), let artist = text("Artist") ?? text("Album Artist") else {
            unreadSongs += 1
            return
        }
        let song = ImportSong(title: title, artist: artist, album: text("Album"),
                              seconds: ImportJSON.number(ImportJSON.at(element, "Track Duration")).flatMap { $0 > 0 ? $0 / 1000 : nil })
        for id in [text("Track Identifier"), text("Apple Music Track Identifier")].compactMap({ $0 }) where trackPlaces[id] == nil {
            trackPlaces[id] = tracks.count
        }
        let isOnlyInPlaylist = ImportJSON.bool(ImportJSON.at(element, "Playlist Only Track")) ?? false
        tracks.append(Track(song: song, addedAt: text("Date Added To Library").flatMap(ImportTime.seconds)
            .map { Date(timeIntervalSince1970: Double($0)) }, isInLibrary: !isOnlyInPlaylist))
    }

    // MARK: What was played

    /// False: not one of Apple's tables.
    mutating func readTable(_ data: Data, header: [String]) -> Bool {
        let names = header.map { $0.lowercased() }
        func place(_ options: String...) -> Int? {
            options.lazy.compactMap { names.firstIndex(of: $0) }.first
        }
        if let title = place("song name", "content name"),
           let played = place("play duration milliseconds") ?? place("end position in milliseconds") {
            readActivity(data, title: title, played: played, place: { names.firstIndex(of: $0) })
            return true
        }
        if let description = place("track description"), let day = place("date played") {
            readDays(data, description: description, day: day, place: { names.firstIndex(of: $0) })
            return true
        }
        return false
    }

    private mutating func readActivity(_ data: Data, title: Int, played: Int, place: (String) -> Int?) {
        let album = place("album name") ?? place("container album name"), artist = place("artist name") ?? place("container artist name")
        let kind = place("event type"), length = place("media duration in milliseconds")
        let from = place("start position in milliseconds"), to = place("end position in milliseconds")
        let began = place("event start timestamp"), ended = place("event end timestamp")
        let received = place("event received timestamp") ?? place("event timestamp"), reason = place("end reason type")
        let hasLengths = place("play duration milliseconds") != nil
        var isHeader = true
        CSVRows.forEach(in: data) { row in
            defer { isHeader = false }
            // Starts and lyrics have rows of their own.
            if isHeader || !["", "PLAY_END"].contains(row[kind]) { return true }
            let start = Double(row[from]), end = Double(row[to])
            var milliseconds = hasLengths ? Double(row[played]) ?? 0 : 0
            if milliseconds <= 0, let start, let end { milliseconds = end - start }
            // Some rows are hours longer than the song.
            if let whole = Double(row[length]), whole > 0 { milliseconds = min(milliseconds, whole) }
            let seconds = Int((max(milliseconds, 0) / 1000).rounded())
            guard !row[title].isEmpty else {
                if seconds >= ImportedPlays.countsFrom { unreadPlays += 1 }
                return true
            }
            let endTime = ImportTime.seconds(row[ended]) ?? ImportTime.seconds(row[received])
            guard seconds < 86_400, let at = ImportTime.seconds(row[began]) ?? endTime.map({ $0 - seconds }) else {
                unreadPlays += 1
                return true
            }
            rows.append(Row(title: row[title], album: row[album], artist: row[artist], start: at, seconds: seconds,
                            end: Self.end(row[reason]), isPaused: row[reason] == "PLAYBACK_MANUALLY_PAUSED", from: start, to: end))
            return true
        }
    }

    private static func end(_ reason: String) -> ImportedPlays.End {
        switch reason {
        case "": .unknown
        case "NATURAL_END_OF_TRACK": .finished
        case "TRACK_SKIPPED_FORWARDS", "TRACK_SKIPPED_BACKWARDS", "MANUALLY_SELECTED_PLAYBACK_OF_A_DIFF_ITEM": .skipped
        default: .stopped
        }
    }

    /// One row for a song and a day: "Artist - Title", how often and how long in all.
    private mutating func readDays(_ data: Data, description: Int, day: Int, place: (String) -> Int?) {
        let hours = place("hours"), played = place("play duration milliseconds"), count = place("play count")
        let skips = place("skip count")
        var isHeader = true
        CSVRows.forEach(in: data) { row in
            defer { isHeader = false }
            if isHeader { return true }
            let both = row[description]
            guard let dash = both.range(of: " - "), let midnight = ImportTime.seconds(row[day]) else {
                unreadDays += 1
                return true
            }
            let plays = max(Int(row[count]) ?? 1, 0), skipped = max(Int(row[skips]) ?? 0, 0)
            let all = min(max(plays, skipped, 1), 500)
            let seconds = Int(max(Double(row[played]) ?? 0, 0) / 1000) / all
            let hour = row[hours].split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) } ?? 12
            for number in 0..<all {
                days.append(Row(title: String(both[dash.upperBound...]), album: "", artist: String(both[..<dash.lowerBound]),
                                start: midnight + min(hour, 23) * 3600 + number * (seconds + 1), seconds: min(seconds, 86_400),
                                end: .unknown, isPaused: false))
            }
            return true
        }
    }

    // MARK: Together

    func contents() -> ImportFileContents {
        var contents = ImportFileContents(service: .apple)
        contents.unreadFiles = unreadFiles
        contents.unreadSongs = unreadSongs
        for playlist in playlists {
            let found = playlist.ids.compactMap { trackPlaces[$0] }
            contents.unreadSongs += playlist.ids.count - found.count
            if !found.isEmpty {
                contents.playlists.append(ServicePlaylist(name: playlist.name, songs: found.map { tracks[$0].song }))
            }
        }
        let library = tracks.filter(\.isInLibrary).sorted { ($0.addedAt ?? .distantPast) > ($1.addedAt ?? .distantPast) }
        if !library.isEmpty {
            contents.liked = ServicePlaylist(name: "", songs: library.map(\.song), addedAt: library.map(\.addedAt))
        }
        readPlays(into: &contents)
        return contents
    }

    private func readPlays(into contents: inout ImportFileContents) {
        let isDetailed = !rows.isEmpty
        contents.unreadPlays = isDetailed ? unreadPlays : unreadDays
        var artists = ArtistNames()
        for track in tracks { artists.add(track.song.artist, title: track.song.title, album: track.song.album ?? "") }
        for day in days { artists.add(day.artist, title: day.title, album: "") }
        let played = isDetailed ? Self.joined(rows) : days
        for row in played {
            guard let artist = row.artist.isEmpty ? artists.find(title: row.title, album: row.album) : row.artist else {
                contents.unreadPlays += 1
                continue
            }
            contents.plays.add(ImportedPlays.Song(title: row.title, artist: artist, album: row.album.isEmpty ? nil : row.album),
                               start: row.start, seconds: row.seconds, end: row.end)
        }
        contents.plays = contents.plays.withoutRepeats()
    }

    /// Apple writes a new row after every pause. Going on where it stopped is the same play.
    private static func joined(_ rows: [Row]) -> [Row] {
        var joined: [Row] = []
        for row in rows.sorted(by: { $0.start < $1.start }) {
            if let last = joined.last, last.isPaused, last.title == row.title, last.album == row.album,
               let to = last.to, let from = row.from, abs(to - from) <= 2000, row.start != last.start {
                joined[joined.count - 1].seconds += row.seconds
                joined[joined.count - 1].end = row.end
                joined[joined.count - 1].isPaused = row.isPaused
                joined[joined.count - 1].to = row.to
            } else {
                joined.append(row)
            }
        }
        return joined
    }

    /// Whose song it is, by title and album, or by the title alone when only one artist has it.
    private struct ArtistNames {
        private var byAlbum: [String: String] = [:]
        private var byTitle: [String: Set<String>] = [:]
        private var known: [String: String?] = [:]

        mutating func add(_ artist: String, title: String, album: String) {
            let name = ImportText.fold(title)
            if !album.isEmpty { byAlbum[name + "\n" + ImportText.fold(album)] = artist }
            byTitle[name, default: []].insert(artist)
        }

        mutating func find(title: String, album: String) -> String? {
            let key = title + "\n" + album
            if let answer = known[key] { return answer }
            let name = ImportText.fold(title)
            let same = byTitle[name] ?? []
            let answer = byAlbum[name + "\n" + ImportText.fold(album)]
                ?? (Set(same.map { ImportText.fold($0) }).count == 1 ? same.min() : nil)
            known[key] = answer
            return answer
        }
    }
}
