import Foundation

/// Makes and imports the backup file (Settings > Storage, 0.27.0).
@MainActor
struct Backup {
    let playlists: Playlists
    let likes: LikedSongs
    let collections: SavedCollections
    let history: PlayHistory
    let imported: ImportedHistoryStore

    /// What an import added.
    struct Added: Equatable {
        var playlists = 0
        /// Into playlists that were already here.
        var playlistSongs = 0
        var liked = 0
        var saved = 0
        var played = 0
    }

    /// Seconds since 1970 of the last backup, exported or weekly; 0: never.
    static let lastExportKey = "backup.lastExport"

    func isLoaded() async -> Bool {
        guard await imported.isLoaded() else { return false }
        return playlists.isLoaded && likes.isLoaded && collections.isLoaded && history.isLoaded
    }

    func isEmpty() async -> Bool {
        guard await imported.contents() == nil else { return false }
        return playlists.all.isEmpty && likes.isEmpty && history.entries.isEmpty
            && collections.artists.isEmpty && collections.albums.isEmpty && collections.playlists.isEmpty
    }

    /// The file's contents. Read back once before it is handed out: a backup that can't be
    /// imported must fail here, not on the day it is needed.
    func make() async throws -> Data {
        let plays = await imported.contents()
        let coverURLs = playlists.coverURLs, photoURL = Profile.shared.photoURL
        var file = BackupFile(playlists: playlists.all, covers: [:], liked: likes.entries, artists: collections.artists,
                              albums: collections.albums, savedPlaylists: collections.playlists,
                              history: history.entries, playLog: "", imported: plays,
                              profile: BackupProfile(name: Profile.shared.name), settings: .current())
        file.playLog = await history.log.text()
        let contents = file
        return try await Task.detached(priority: .userInitiated) {
            var full = contents
            full.covers = coverURLs.compactMapValues { try? Data(contentsOf: $0) }
            full.profile?.photo = photoURL.flatMap { try? Data(contentsOf: $0) }
            let data = try JSONEncoder().encode(full)
            _ = try BackupFile.decode(data)
            return data
        }.value
    }

    /// Reads a picked file (iCloud Drive downloads it first if needed).
    static func read(_ url: URL) async throws -> BackupFile {
        try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            var coordinationError: NSError?
            var result: Result<Data, any Error>?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
                result = Result { try Data(contentsOf: readable) }
            }
            if let coordinationError { throw coordinationError }
            guard let result else { throw CocoaError(.fileReadUnknown) }
            return try BackupFile.decode(result.get())
        }.value
    }

    /// Adds what is missing (`BackupMerge`).
    func restore(_ file: BackupFile) async -> Added {
        var added = Added()
        let lists = playlists.addMissing(file.playlists, covers: file.covers)
        added.playlists = lists.playlists
        added.playlistSongs = lists.songs
        added.liked = likes.addMissing(file.liked)
        added.saved = collections.addMissing(artists: file.artists, albums: file.albums, playlists: file.savedPlaylists)
        added.played = history.addMissing(file.history)
        await history.log.addMissing(file.playLog)
        if let plays = file.imported { added.played += await imported.addMissing(plays) }
        if let profile = file.profile { Profile.shared.addMissing(profile) }
        file.settings.addMissing()
        return added
    }
}
