import SwiftUI

/// The song menu's rows (0.25.0), the same behind "..." and touch and hold on every page.
struct SongMenu: View {
    let song: Song
    /// The queue's name for Add to Queue.
    let context: String
    var place: SongMenuPlace = .other
    /// The playlist of mine the row is on (`place` is then `.myPlaylist`).
    var playlistID: UUID? = nil
    let services: PageServices

    var body: some View {
        let liked = services.likes.isLiked(song.videoID)
        ForEach(SongMenuLogic.groups(for: place), id: \.self) { group in
            Section {
                ForEach(group, id: \.self) { item in
                    MenuActionButton(title: title(item, liked: liked), symbol: symbol(item, liked: liked),
                                     role: item == .removeFromPlaylist ? .destructive : nil,
                                     accent: item == .like && liked) {
                        services.choose(item, song: song, context: context, playlistID: playlistID)
                    }
                }
            }
        }
    }

    private func title(_ item: SongMenuItem, liked: Bool) -> String {
        switch item {
        case .like: liked ? EditStrings.removeFromLiked : EditStrings.addToLiked
        case .addToPlaylist: MyPlaylistStrings.addSong
        case .addToQueue: QueueStrings.menuAddToQueue
        case .share: QueueStrings.menuShare
        case .goToAlbum: ArtistStrings.goToAlbum
        case .goToArtist: ArtistStrings.goToArtist
        case .removeFromPlaylist: MyPlaylistStrings.songMenuRemove
        }
    }

    private func symbol(_ item: SongMenuItem, liked: Bool) -> String {
        switch item {
        case .like: liked ? AppSymbol.starFilled : AppSymbol.star
        case .addToPlaylist: MenuSymbols.playlist
        case .addToQueue: MenuSymbols.queue
        case .share: MenuSymbols.share
        case .goToAlbum: "opticaldisc"
        case .goToArtist: MenuSymbols.artist
        case .removeFromPlaylist: "minus.circle"
        }
    }
}

/// Icons used by both menus.
enum MenuSymbols {
    static let playlist = "text.badge.plus"
    /// Songs go right after the playing one.
    static let queue = "text.line.first.and.arrowtriangle.forward"
    static let share = "square.and.arrow.up"
    static let artist = "person"
}
