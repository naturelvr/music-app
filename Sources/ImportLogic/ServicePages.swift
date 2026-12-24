import Foundation

/// The services' own public pages of a playlist, as Safari gets them. No sign-in, no key.
enum ServicePages {
    enum Problem: Error, Equatable {
        /// Private, deleted, or never there.
        case notThere
        /// The page is there but looks different than on 24 Dec 2026.
        case changed
    }

    /// Spotify's page lists 100 songs, Apple's 300. The rest is only in the file.
    static let spotifyLimit = 100
    static let appleLimit = 300

    // MARK: Spotify

    static func spotifyAddress(_ id: String) -> URL? { URL(string: "https://open.spotify.com/embed/playlist/\(id)") }
    static func spotifyFullAddress(_ id: String) -> URL? { URL(string: "https://open.spotify.com/playlist/\(id)") }
    static func spotifySongAddress(_ id: String) -> URL? { URL(string: "https://open.spotify.com/embed/track/\(id)") }

    static func spotifyPlaylist(_ page: Data) throws -> ServicePlaylist {
        let entity = try spotifyEntity(page)
        guard let name = ImportJSON.text(entity["name"]) ?? ImportJSON.text(entity["title"]),
              let rows = entity["trackList"] as? [Any] else { throw Problem.changed }
        let songs = rows.compactMap { row -> ImportSong? in
            guard (ImportJSON.at(row, "entityType") as? String ?? "track") == "track",
                  let title = ImportJSON.text(ImportJSON.at(row, "title")) else { return nil }
            return ImportSong(title: title, artist: ImportJSON.text(ImportJSON.at(row, "subtitle")) ?? "",
                              seconds: ImportJSON.number(ImportJSON.at(row, "duration")).map { $0 / 1000 },
                              isExplicit: ImportJSON.bool(ImportJSON.at(row, "isExplicit")),
                              spotifyID: spotifyID(ImportJSON.at(row, "uri")))
        }
        return ServicePlaylist(name: name, songs: songs, isCut: rows.count >= spotifyLimit)
    }

    /// How many songs the playlist really has, from its normal page.
    static func spotifyTotal(_ page: Data, id: String) -> Int? {
        guard let text = script(in: page, id: "initialState"), let data = Data(base64Encoded: text),
              let state = ImportJSON.read(data) else { return nil }
        return ImportJSON.number(ImportJSON.at(state, "entities", "items", "spotify:playlist:\(id)", "content", "totalCount"))
            .map { Int($0) }
    }

    /// What Spotify's files leave out: the length, and whether it is the explicit version.
    static func spotifySong(_ page: Data) throws -> (seconds: Double?, isExplicit: Bool?) {
        let entity = try spotifyEntity(page)
        return (ImportJSON.number(entity["duration"]).map { $0 / 1000 }, ImportJSON.bool(entity["isExplicit"]))
    }

    /// "spotify:track:<id>" -> the id.
    static func spotifyID(_ uri: Any?) -> String? {
        guard let uri = uri as? String, uri.hasPrefix("spotify:track:") else { return nil }
        let id = String(uri.dropFirst("spotify:track:".count))
        return id.count == 22 ? id : nil
    }

    /// A short link's page that names the playlist instead of leading there.
    static func spotifyLink(in page: Data) -> ImportLink? {
        let mark = Data("open.spotify.com/playlist/".utf8)
        guard let place = page.range(of: mark) else { return nil }
        let id = String(decoding: page[place.upperBound...].prefix(22), as: UTF8.self)
        return ImportLink("https://open.spotify.com/playlist/" + id)
    }

    private static func spotifyEntity(_ page: Data) throws -> ImportJSON.Object {
        guard let text = script(in: page, id: "__NEXT_DATA__"), let root = ImportJSON.read(Data(text.utf8)),
              let props = ImportJSON.at(root, "props", "pageProps") else { throw Problem.changed }
        if let entity = ImportJSON.at(props, "state", "data", "entity") as? ImportJSON.Object { return entity }
        // A private or deleted list: the page comes with its own error number.
        throw ImportJSON.number(ImportJSON.at(props, "status")) != nil ? Problem.notThere : Problem.changed
    }

    // MARK: Apple Music

    static func applePlaylist(_ page: Data) throws -> ServicePlaylist {
        guard let text = script(in: page, id: "serialized-server-data"), let root = ImportJSON.read(Data(text.utf8)),
              let content = ImportJSON.at(root, "data", 0, "data") ?? ImportJSON.at(root, 0, "data"),
              let sections = ImportJSON.at(content, "sections") as? [Any] else { throw Problem.changed }
        func items(_ kind: String) -> [Any] {
            sections.filter { ImportJSON.at($0, "itemKind") as? String == kind }
                .flatMap { ImportJSON.at($0, "items") as? [Any] ?? [] }
        }
        guard let name = ImportJSON.text(ImportJSON.at(items("containerDetailHeaderLockup").first, "title")) else { throw Problem.changed }
        let rows = items("trackLockup")
        let songs = rows.compactMap { row -> ImportSong? in
            guard let title = ImportJSON.text(ImportJSON.at(row, "title")) else { return nil }
            return ImportSong(title: title, artist: ImportJSON.text(ImportJSON.at(row, "artistName")) ?? "",
                              album: ImportJSON.text(ImportJSON.at(row, "tertiaryLinks", 0, "title")),
                              seconds: ImportJSON.number(ImportJSON.at(row, "duration")).map { $0 / 1000 },
                              isExplicit: ImportJSON.bool(ImportJSON.at(row, "showExplicitBadge")))
        }
        // The page says there is more, but not how many.
        return ServicePlaylist(name: name, songs: songs, isCut: ImportJSON.at(content, "nextIntent") != nil)
    }

    // MARK: Reading a page

    /// What stands in `<script id="...">`.
    static func script(in page: Data, id: String) -> String? {
        guard let mark = page.range(of: Data("id=\"\(id)\"".utf8)),
              let open = page.range(of: Data(">".utf8), in: mark.upperBound..<page.endIndex),
              let close = page.range(of: Data("</script>".utf8), in: open.upperBound..<page.endIndex) else { return nil }
        return String(decoding: page[open.upperBound..<close.lowerBound], as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
