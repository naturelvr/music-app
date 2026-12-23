import SwiftUI

/// What a page menu is about. The ids are YouTube Music's browse ids.
enum PageMenuSubject {
    case liked
    /// One of my playlists.
    case playlist(UUID)
    /// `artist` empty: not known where it was held (Home); the menu then loads the album first.
    case album(SearchAlbum)
    /// `owner` empty: not known where it was held.
    case ytPlaylist(SearchPlaylist)
    case artist(BrowseArtist)
    case mix(Mix)
}

/// The menu's rows for an album, playlist, artist or Liked songs (0.25.0): behind the page's "..."
/// (`sort` given, except albums) and on touch and hold.
struct PageMenu: View {
    let subject: PageMenuSubject
    let services: PageServices
    /// The page's sort (`PlaylistSort.rawValue`).
    var sort: Binding<String>? = nil
    var onArtistPage = false

    var body: some View {
        ForEach(groups, id: \.self) { group in
            Section {
                ForEach(group, id: \.self) { item in
                    if item == .sort {
                        if let sort { sortMenu(sort) }
                    } else {
                        MenuActionButton(title: title(item), symbol: symbol(item),
                                         role: item == .deletePlaylist ? .destructive : nil) {
                            services.choose(item, on: subject)
                        }
                    }
                }
            }
        }
    }

    private var groups: [[PageMenuItem]] {
        let onPage = sort != nil
        switch subject {
        case .liked:
            return PageMenuLogic.liked(onPage: onPage)
        case let .playlist(id):
            return PageMenuLogic.myPlaylist(isEmpty: services.playlists.playlist(id)?.songs.isEmpty ?? true, onPage: onPage)
        case let .album(album):
            return PageMenuLogic.album(saved: services.collections.hasAlbum(album.release.id), onArtistPage: onArtistPage)
        case let .ytPlaylist(playlist):
            return PageMenuLogic.ytPlaylist(saved: services.collections.hasPlaylist(playlist.id), onPage: onPage)
        case let .artist(artist):
            return PageMenuLogic.artist(following: services.collections.follows(artist.id))
        case let .mix(mix):
            return PageMenuLogic.mix(isArtistMix: mix.kind == .artist)
        }
    }

    /// iOS's submenu with a tick on the current order.
    private func sortMenu(_ sort: Binding<String>) -> some View {
        Picker(selection: sort) {
            SortChoices(options: sortOptions)
        } label: {
            Label(MyPlaylistStrings.chipSort, systemImage: "arrow.up.arrow.down")
        }
        .pickerStyle(.menu)
        .tint(.white)
    }

    private var sortOptions: [PlaylistSort] {
        switch subject {
        case .liked: PlaylistSort.likedOptions
        case .playlist: PlaylistSort.options(hasAddedDates: true)
        case .album, .ytPlaylist, .artist, .mix: PlaylistSort.options(hasAddedDates: false)
        }
    }

    private func title(_ item: PageMenuItem) -> String {
        switch item {
        case .sort: MyPlaylistStrings.chipSort
        case .share: QueueStrings.menuShare
        case .addToThisPlaylist: MyPlaylistStrings.addToThisPlaylist
        case .editPlaylist: EditStrings.editPlaylist
        case .nameAndDetails: MyPlaylistStrings.chipDetails
        case .deletePlaylist: MyPlaylistStrings.menuDelete
        case .addToQueue: QueueStrings.menuAddToQueue
        case .addToOtherPlaylist: QueueStrings.menuAddToPlaylist
        case let .saveToLibrary(saved): saved ? EditStrings.removeFromLibrary : EditStrings.addToLibrary
        case .addToPlaylist: MyPlaylistStrings.addSong
        case .goToArtist: ArtistStrings.goToArtist
        case let .follow(following): following ? EditStrings.unfollow : EditStrings.follow
        }
    }

    private func symbol(_ item: PageMenuItem) -> String {
        switch item {
        case .sort: "arrow.up.arrow.down"
        case .share: MenuSymbols.share
        case .addToThisPlaylist: "plus.circle"
        case .editPlaylist: AppSymbol.edit
        case .nameAndDetails: AppSymbol.details
        case .deletePlaylist: "trash"
        case .addToQueue: MenuSymbols.queue
        case .addToOtherPlaylist, .addToPlaylist: MenuSymbols.playlist
        case let .saveToLibrary(saved): saved ? AppSymbol.removeSaved : AppSymbol.addSong
        case .goToArtist: MenuSymbols.artist
        case let .follow(following): following ? AppSymbol.minus : AppSymbol.plus
        }
    }
}

/// The orders of a Sort menu (tags: `PlaylistSort.rawValue`); iOS ticks the current one.
struct SortChoices: View {
    let options: [PlaylistSort]

    var body: some View {
        ForEach(options, id: \.self) { option in
            Text(EditStrings.sortName(option)).tag(option.rawValue)
        }
    }
}

extension HomeCard {
    /// Home gives neither the album's artist nor its kind, nor a playlist's owner.
    var menuSubject: PageMenuSubject {
        switch kind {
        case .playlist:
            .ytPlaylist(SearchPlaylist(id: id, title: title, owner: "", artworkURL: artworkURL))
        case .album:
            .album(SearchAlbum(release: BrowseRelease(id: id, title: title, kind: .album, year: nil, artworkURL: artworkURL),
                               artist: "", artistID: nil, isExplicit: false))
        case .artist:
            .artist(BrowseArtist(id: id, name: title, photoURL: artworkURL))
        }
    }
}
