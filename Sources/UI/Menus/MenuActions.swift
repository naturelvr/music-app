import UIKit

/// What the menu rows do, the same from every page. Results show in the app's toast.
@MainActor
extension PageServices {
    // MARK: Song

    func choose(_ item: SongMenuItem, song: Song, context: String, playlistID: UUID?) {
        closeKeyboard()
        switch item {
        case .like:
            like(song)
            toaster.show(likes.isLiked(song.videoID) ? EditStrings.addedToLiked : EditStrings.removedFromLiked)
        case .addToPlaylist:
            sheets.openPicker([song], source: "Song menu")
        case .addToQueue:
            addToQueue([song], from: context)
        case .share:
            SharePresenter.share(ShareLinks.song(song.videoID))
        case .goToAlbum:
            open(.album(AlbumRef(id: song.albumID, title: song.album ?? "", song: song)))
        case .goToArtist:
            open(.artist(ArtistRef(id: song.artistID, name: song.artist, song: song)))
        case .removeFromPlaylist:
            guard let playlistID else { return }
            let removed = playlists.remove(song.videoID, from: playlistID)
            Haptics.light()
            metrics.recordQueueEvent("Playlist: \(removed ? "removed" : "did not have") \(song.videoID) (song menu)")
        }
    }

    /// Every like button: the change and the light tap.
    func like(_ song: Song) {
        likes.toggle(song)
        Haptics.light()
        metrics.recordQueueEvent("\(likes.isLiked(song.videoID) ? "Liked" : "Unliked") \(song.videoID)")
    }

    // MARK: Album, playlist, artist

    func choose(_ item: PageMenuItem, on subject: PageMenuSubject) {
        closeKeyboard()
        switch (item, subject) {
        case (.addToQueue, _):
            withSongs(of: subject) { addToQueue($0, from: $1) }
        case (.addToPlaylist, _), (.addToOtherPlaylist, _):
            withSongs(of: subject) { songs, _ in sheets.openPicker(songs, source: "Page menu") }
        case let (.addToThisPlaylist, .playlist(id)):
            sheets.openAdd(id)
        case let (.editPlaylist, .playlist(id)):
            sheets.openEdit(id)
        case let (.nameAndDetails, .playlist(id)):
            sheets.openDetails(id)
        case let (.deletePlaylist, .playlist(id)):
            sheets.requestDelete(id)
        case let (.saveToLibrary, .album(album)):
            toggleSaved(album)
        case let (.saveToLibrary, .ytPlaylist(playlist)):
            toggleSaved(playlist)
        case let (.follow, .artist(artist)):
            toggleFollow(artist)
        case let (.share, .album(album)):
            SharePresenter.share(ShareLinks.album(album.release.id))
        case let (.share, .ytPlaylist(playlist)):
            SharePresenter.share(ShareLinks.playlist(playlist.id))
        case let (.share, .artist(artist)):
            SharePresenter.share(ShareLinks.artist(artist.id))
        case let (.goToArtist, .album(album)):
            goToArtist(of: album)
        case let (.goToArtist, .mix(mix)):
            open(.artist(ArtistRef(id: mix.artistID, name: mix.artist)))
        default:
            break // Not in that subject's menu (`PageMenuLogic`).
        }
    }

    func toggleFollow(_ artist: BrowseArtist) {
        let now = collections.toggleFollow(id: artist.id, name: artist.name, photoURL: artist.photoURL)
        saved(now ? ArtistStrings.followed(artist.name) : ArtistStrings.removedFromLibrary)
    }

    func toggleSaved(_ album: SearchAlbum) {
        let id = album.release.id
        guard album.artist.isEmpty, !collections.hasAlbum(id) else {
            saved(collections.toggleAlbum(album) ? ArtistStrings.addedToLibrary : ArtistStrings.removedFromLibrary)
            return
        }
        // Library shows the artist and the kind: ask for them first.
        Task {
            guard let page = await loaded(browse.album(id)), !collections.hasAlbum(id) else { return }
            collections.toggleAlbum(id: id, album: page)
            saved(ArtistStrings.addedToLibrary)
        }
    }

    func toggleSaved(_ playlist: SearchPlaylist) {
        guard playlist.owner.isEmpty, !collections.hasPlaylist(playlist.id) else {
            saved(collections.togglePlaylist(playlist) ? ArtistStrings.addedToLibrary : ArtistStrings.removedFromLibrary)
            return
        }
        Task {
            guard let page = await loaded(browse.playlist(playlist.id)), !collections.hasPlaylist(playlist.id) else { return }
            var known = playlist
            known.owner = page.owner
            collections.togglePlaylist(known)
            saved(ArtistStrings.addedToLibrary)
        }
    }

    /// "+" on a mix: today's songs as one of my playlists.
    func keep(_ mix: Mix) {
        guard !mixes.isKept(mix) else { return }
        mixes.keep(mix)
        saved(ArtistStrings.addedToLibrary)
    }

    private func goToArtist(of album: SearchAlbum) {
        if let id = album.artistID, !album.artist.isEmpty {
            open(.artist(ArtistRef(id: id, name: album.artist)))
            return
        }
        Task {
            guard let page = await loaded(browse.album(album.release.id)) else { return }
            open(.artist(page.artistRef(albumID: album.release.id)))
        }
    }

    // MARK: Pieces

    /// "Added to Queue" and the tap, however many songs.
    private func addToQueue(_ songs: [Song], from context: String) {
        player.addToQueue(songs, from: context)
        Haptics.light()
        toaster.show(EditStrings.addedToQueue)
    }

    private func saved(_ message: String) {
        Haptics.light()
        toaster.show(message)
    }

    /// The subject's songs in the order its page shows them, and the queue's name. Albums and
    /// YouTube playlists that aren't open yet are loaded first; a failure shows in the toast.
    private func withSongs(of subject: PageMenuSubject, _ use: @escaping @MainActor ([Song], String) -> Void) {
        switch subject {
        case .liked:
            let songs = likes.sorted(by: storedSort(PlaylistSort.likedKey, else: .recentlyAdded))
            if !songs.isEmpty { use(songs, QueueContext.likedSongs) }
        case let .playlist(id):
            guard let playlist = playlists.playlist(id), !playlist.songs.isEmpty else { return }
            let sort = storedSort(PlaylistSort.storageKey(id.uuidString), else: .custom)
            use(playlist.sortedSongs(sort).map(\.song), playlist.name)
        case let .album(album):
            Task {
                guard let page = await loaded(browse.album(album.release.id)), !page.tracks.isEmpty else { return }
                use(page.songs(albumID: album.release.id), page.title)
            }
        case let .ytPlaylist(playlist):
            Task {
                guard let page = await loaded(browse.playlist(playlist.id)), !page.tracks.isEmpty else { return }
                use(page.songs(storedSort(PlaylistSort.storageKey(playlist.id), else: .custom)), page.title)
            }
        case let .mix(mix):
            use(mix.songs, MixStrings.name(mix))
        case .artist:
            break // An artist's menu has nothing with songs.
        }
    }

    private func storedSort(_ key: String, else standard: PlaylistSort) -> PlaylistSort {
        PlaylistSort(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? standard
    }

    private func loaded<Value>(_ result: BrowseStore.Load<Value>) -> Value? {
        if case let .failed(message) = result {
            toaster.show(message == ArtistStrings.offline ? message : EditStrings.songsFailed)
        }
        return result.value
    }

    /// Find and Search keep the keyboard up while a menu is open.
    private func closeKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

// MARK: - Songs in the order shown

extension LikedSongs {
    /// Recently added is the store's own order (newest liked first).
    func sorted(by sort: PlaylistSort) -> [Song] {
        sort.apply(songs, title: \.title, artist: \.artist, album: { $0.album ?? "" }, added: { _ in nil })
    }
}

extension Playlist {
    /// The playlist's own order is unchanged.
    func sortedSongs(_ sort: PlaylistSort) -> [PlaylistSong] {
        sort.apply(songs, title: \.title, artist: \.artist, album: { $0.song.album ?? "" }, added: { $0.addedAt })
    }
}

extension PlaylistPage {
    func songs(_ sort: PlaylistSort) -> [Song] {
        sort.apply(tracks.map { Song($0) }, title: \.title, artist: \.artist, album: { $0.album ?? "" }, added: { _ in nil })
    }
}

extension AlbumPage {
    /// Album rows carry no artist, album or cover of their own: the album's.
    func songs(albumID: String) -> [Song] {
        tracks.map { track in
            var track = track
            if track.artist.isEmpty { track.artist = artist }
            if track.artistID == nil { track.artistID = artistID }
            if track.album == nil { track.album = title }
            if track.albumID == nil { track.albumID = albumID }
            return Song(track, cover: artworkURL)
        }
    }

    /// Without its artist's id, the page is found from the first song.
    func artistRef(albumID: String) -> ArtistRef {
        ArtistRef(id: artistID, name: artist, song: artistID == nil ? songs(albumID: albumID).first : nil)
    }
}
