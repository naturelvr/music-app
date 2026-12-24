import Foundation

/// YouTube Music's part of Google Takeout: a table of videos for each playlist, the library's songs, and the
/// history as JSON. Google translates file names and headings, so the shape decides.
struct YouTubeFiles {
    var unreadFiles: [String] = []

    private struct Row {
        let title: String
        let artist: String
        let videoID: String
        let at: Int
    }

    private var playlists: [ServicePlaylist] = []
    private var names: [String] = []
    private var library: [ImportSong] = []
    private var rows: [Row] = []
    private var unreadPlays = 0
    private var unreadSongs = 0
    private var hasPageHistory = false

    // MARK: Tables

    mutating func readTable(_ data: Data, header: [String], name: String) {
        var table: [[String]] = []
        var videos: [(id: String, at: Date?)] = []
        var lines = 0
        CSVRows.forEach(in: data) { row in
            lines += 1
            if Self.isVideoID(row[0]) {
                if row.count >= 3, ImportTime.seconds(row[1]) == nil {
                    // Video, title, album, artists: a song in the library.
                    let artists = (3..<max(row.count, 3)).map { row[$0] }.filter { !$0.isEmpty }
                    library.append(ImportSong(title: row[1], artist: artists.joined(separator: ", "),
                                              album: row[2].isEmpty ? nil : row[2], videoID: row[0]))
                } else {
                    videos.append((row[0], ImportTime.seconds(row[1]).map { Date(timeIntervalSince1970: Double($0)) }))
                }
            } else if table.count < 5000 {
                table.append(row.texts)
            }
            return true
        }
        if !videos.isEmpty {
            playlists.append(ServicePlaylist(name: Self.playlistName(name), songs: videos.map {
                ImportSong(title: "", artist: "", videoID: $0.id)
            }, addedAt: videos.map(\.at)))
            // Below the heading every line should be a video.
            unreadSongs += table.dropFirst().filter { $0.count == 2 && ImportTime.seconds($0[1]) != nil }.count
        } else if table.count > 1, table.dropFirst().contains(where: { Self.isPlaylistID($0[0]) }) {
            names += table.dropFirst().flatMap { $0.dropFirst() }.filter { !$0.isEmpty }
        }
    }

    static func isVideoID(_ text: String) -> Bool {
        text.utf8.count == 11 && text.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) || byte == 45 || byte == 95
        }
    }

    private static func isPlaylistID(_ text: String) -> Bool {
        text.count > 12 && ["PL", "LL", "FL", "RD", "OL"].contains(String(text.prefix(2))) && !text.contains(" ")
    }

    /// "Road trip-videos.csv", "Road trip-videos(1).csv" -> "Road trip".
    static func playlistName(_ file: String) -> String {
        let name = (file as NSString).deletingPathExtension
        guard let dash = name.lastIndex(of: "-"), dash > name.startIndex else { return name }
        return String(name[..<dash]).trimmingCharacters(in: .whitespaces)
    }

    // MARK: History

    static func isHistory(_ first: ImportJSON.Object) -> Bool {
        first["title"] != nil && first["time"] != nil && (first["header"] != nil || first["products"] != nil)
    }

    mutating func readHistory(_ data: Data, name: String) {
        let isList = ImportJSON.forEach(in: data) { element in
            guard let entry = element as? ImportJSON.Object else {
                unreadPlays += 1
                return
            }
            let address = entry["titleUrl"] as? String ?? ""
            // The same file has everything watched on YouTube.
            guard entry["header"] as? String == "YouTube Music" || address.contains("music.youtube.com"),
                  ImportJSON.at(entry, "details") == nil else { return }
            guard let title = ImportJSON.text(entry["title"]), let artist = ImportJSON.text(ImportJSON.at(entry, "subtitles", 0, "name")),
                  let id = Self.videoID(in: address), let at = ImportJSON.text(entry["time"]).flatMap(ImportTime.seconds) else {
                unreadPlays += 1
                return
            }
            rows.append(Row(title: title, artist: Self.artist(artist), videoID: id, at: at))
        }
        if !isList { unreadFiles.append(name) }
    }

    mutating func readPage(_ data: Data) {
        let start = data.prefix(300_000)
        if start.range(of: Data("music.youtube.com".utf8)) != nil || start.range(of: Data("youtube.com/watch".utf8)) != nil {
            hasPageHistory = true
        }
    }

    private static func videoID(in address: String) -> String? {
        URLComponents(string: address)?.queryItems?.first { $0.name == "v" }?.value.flatMap { isVideoID($0) ? $0 : nil }
    }

    /// The channels YouTube makes for artists: "The Cranberries - Topic".
    static func artist(_ channel: String) -> String {
        channel.hasSuffix(" - Topic") ? String(channel.dropLast(8)) : channel
    }

    // MARK: Together

    func contents() -> ImportFileContents {
        var contents = ImportFileContents(service: .youtube)
        contents.unreadFiles = unreadFiles
        contents.unreadSongs = unreadSongs
        contents.unreadPlays = unreadPlays
        contents.playlists = playlists.map { playlist in
            var playlist = playlist
            playlist.name = fullName(playlist.name)
            return playlist
        }
        if !library.isEmpty { contents.liked = ServicePlaylist(name: "", songs: library) }
        let words = Self.wordsAround(Set(rows.map(\.title)))
        for row in rows {
            var title = Substring(row.title)
            if title.hasPrefix(words.before) { title = title.dropFirst(words.before.count) }
            if title.hasSuffix(words.after) { title = title.dropLast(words.after.count) }
            contents.plays.add(ImportedPlays.Song(title: String(title), artist: row.artist, album: nil, videoID: row.videoID),
                               start: row.at, seconds: nil, end: .unknown)
        }
        contents.plays = contents.plays.withoutRepeats()
        contents.hasUnreadableHistory = hasPageHistory && rows.isEmpty
        return contents
    }

    /// File names are cut and lose some signs; Google's list of playlists has the names as they are.
    private func fullName(_ file: String) -> String {
        if names.contains(file) { return file }
        let short = ImportText.fold(file)
        guard !short.isEmpty else { return file }
        let same = Set(names.filter { ImportText.fold($0) == short || (file.count > 20 && ImportText.fold($0).hasPrefix(short)) })
        return same.count == 1 ? same.first ?? file : file
    }

    /// Google writes "Watched <title>" in the person's language, before or after it. What all titles share is that.
    static func wordsAround(_ titles: Set<String>) -> (before: String, after: String) {
        let english = (before: "Watched ", after: "")
        guard titles.count >= 10, var before = titles.first, var after = titles.first else { return english }
        for title in titles {
            before = before.commonPrefix(with: title)
            after = String(String(after.reversed()).commonPrefix(with: String(title.reversed())).reversed())
        }
        // Whole words only: ten titles can all begin with the same letter.
        before = before.lastIndex(of: " ").map { String(before[...$0]) } ?? ""
        after = after.firstIndex(of: " ").map { String(after[$0...]) } ?? ""
        if before.isEmpty, after.isEmpty { return english }
        return (before: before, after: after)
    }
}
