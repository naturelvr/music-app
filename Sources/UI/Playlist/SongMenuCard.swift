import SwiftUI

/// The song row "..." card (0.16.0, SongMenu board), shown in a `DragSheet` (pull down or tap the
/// black to close). Rows of Liked songs, Search results and my playlists (not the queue).
/// Works: Add to playlist (opens the picker), Remove from this playlist (only on my playlists;
/// saved at once), Add to Queue, Go to Queue. Inert (logged): Share, Exclude, Go to radio.
struct SongMenuCard: View {
    let song: Song
    let items: [SongMenuItem]
    let onSelect: (SongMenuItem) -> Void

    private typealias M = MyPlaylistValues.SongMenu
    private typealias C = MyPlaylistValues.Colours

    /// Card frame on the screen for `itemCount` items (`SongMenuLogic`: bottom fixed).
    static func frame(itemCount: Int) -> CGRect {
        CGRect(x: M.x, y: CGFloat(SongMenuLogic.top(itemCount: itemCount)),
               width: M.width, height: CGFloat(SongMenuLogic.height(itemCount: itemCount)))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThinMaterial)
            M.fill

            Color.white.opacity(0.35)
                .frame(width: M.grabberWidth, height: M.grabberHeight)
                .clipShape(.rect(cornerRadius: 2))
                .offset(x: M.grabberX, y: M.grabberTop)
                .accessibilityHidden(true)

            CoverArt(url: song.artworkURL, size: M.coverSize)
                .clipShape(.rect(cornerRadius: 4))
                .offset(x: M.coverX, y: M.coverTop)
            Text(song.title)
                .font(.system(size: M.titleSize))
                .lineLimit(1)
                .frame(width: M.textWidth, height: M.titleLineHeight, alignment: .leading)
                .offset(x: M.textX, y: M.titleTop)
            Text(song.artist)
                .font(.system(size: M.artistSize))
                .foregroundStyle(M.artist)
                .lineLimit(1)
                .frame(width: M.textWidth, height: M.artistLineHeight, alignment: .leading)
                .offset(x: M.textX, y: M.artistTop)
            M.divider
                .frame(width: M.width, height: 1)
                .offset(y: M.dividerTop)

            ForEach(items.indices, id: \.self) { i in
                item(items[i], iconTop: M.firstIconTop + CGFloat(i) * M.pitch)
            }
        }
        .frame(width: M.width, height: CGFloat(SongMenuLogic.height(itemCount: items.count)), alignment: .topLeading)
        .clipShape(.rect(cornerRadius: M.radius))
        .overlay {
            RoundedRectangle(cornerRadius: M.radius)
                .strokeBorder(M.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .foregroundStyle(C.text)
    }

    /// The whole 53.7 pt band around the icon takes the tap.
    private func item(_ item: SongMenuItem, iconTop: CGFloat) -> some View {
        Button { onSelect(item) } label: {
            ZStack(alignment: .topLeading) {
                Color.clear
                Self.icon(item).shape
                    .stroke(C.text, style: StrokeStyle(lineWidth: M.iconStroke, lineCap: .round, lineJoin: .round))
                    .frame(width: M.iconSize, height: M.iconSize)
                    .offset(x: M.iconX, y: (M.pitch - M.iconSize) / 2)
                Text(Self.title(item))
                    .font(.system(size: M.itemTextSize))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: M.width - M.itemTextX - M.itemTextRight, height: M.itemLineHeight, alignment: .leading)
                    .offset(x: M.itemTextX, y: (M.pitch - M.iconSize) / 2 + M.itemTextBelowIcon)
            }
            .frame(width: M.width, height: M.pitch, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .offset(y: iconTop - (M.pitch - M.iconSize) / 2)
    }

    static func title(_ item: SongMenuItem) -> String {
        switch item {
        case .share: QueueStrings.menuShare
        case .addToPlaylist: MyPlaylistStrings.addSong
        case .exclude: MyPlaylistStrings.songMenuExclude
        case .removeFromPlaylist: MyPlaylistStrings.songMenuRemove
        case .addToQueue: QueueStrings.menuAddToQueue
        case .goToQueue: MyPlaylistStrings.songMenuGoToQueue
        case .goToAlbum: ArtistStrings.goToAlbum
        case .goToArtist: ArtistStrings.goToArtist
        case .goToRadio: MyPlaylistStrings.songMenuGoToRadio
        }
    }

    private static func icon(_ item: SongMenuItem) -> MenuIcon {
        switch item {
        case .share: .share
        case .addToPlaylist: .addToPlaylist
        case .exclude: .exclude
        case .removeFromPlaylist: .remove
        case .addToQueue: .addToQueue
        case .goToQueue: .goToQueue
        case .goToAlbum: .album
        case .goToArtist: .artist
        case .goToRadio: .radio
        }
    }
}
