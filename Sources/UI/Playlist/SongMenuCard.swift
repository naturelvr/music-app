import SwiftUI

/// The bottom card of the "..." menus (0.16.0 SongMenu board), shown in a `DragSheet` (pull down or
/// tap the black to close). 0.20.0: one card for songs, albums and artists: a header (cover or
/// round photo, title, optional subtitle), a line, then the items (icon + text).
struct MenuCard: View {
    struct Row {
        let title: String
        let glyph: MenuGlyph
    }

    let artworkURL: URL?
    var round = false
    let title: String
    let subtitle: String?
    let rows: [Row]
    let onSelect: (Int) -> Void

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

            CoverArt(url: artworkURL, size: M.coverSize)
                .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 4)))
                .offset(x: M.coverX, y: M.coverTop)
            Text(title)
                .font(.system(size: M.titleSize))
                .lineLimit(1)
                .frame(width: M.textWidth, height: M.titleLineHeight, alignment: .leading)
                // No subtitle (artist): centred on the photo.
                .offset(x: M.textX, y: subtitle == nil ? M.coverTop + (M.coverSize - M.titleLineHeight) / 2 : M.titleTop)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: M.artistSize))
                    .foregroundStyle(M.artist)
                    .lineLimit(1)
                    .frame(width: M.textWidth, height: M.artistLineHeight, alignment: .leading)
                    .offset(x: M.textX, y: M.artistTop)
            }
            M.divider
                .frame(width: M.width, height: 1)
                .offset(y: M.dividerTop)

            ForEach(rows.indices, id: \.self) { i in
                item(rows[i], index: i, iconTop: M.firstIconTop + CGFloat(i) * M.pitch)
            }
        }
        .frame(width: M.width, height: CGFloat(SongMenuLogic.height(itemCount: rows.count)), alignment: .topLeading)
        .clipShape(.rect(cornerRadius: M.radius))
        .overlay {
            RoundedRectangle(cornerRadius: M.radius)
                .strokeBorder(M.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .foregroundStyle(C.text)
    }

    /// The whole 53.7 pt band around the icon takes the tap.
    private func item(_ row: Row, index: Int, iconTop: CGFloat) -> some View {
        Button { onSelect(index) } label: {
            ZStack(alignment: .topLeading) {
                Color.clear
                MenuGlyphView(glyph: row.glyph, size: M.iconSize, stroke: M.iconStroke)
                    .offset(x: M.iconX, y: (M.pitch - M.iconSize) / 2)
                    .accessibilityHidden(true)
                Text(row.title)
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
}

/// The song row "..." card. 0.20.0: each page has its own items (`SongMenuLogic.items(for:)`).
struct SongMenuCard: View {
    let song: Song
    let items: [SongMenuItem]
    let isLiked: Bool
    let onSelect: (SongMenuItem) -> Void

    static func frame(itemCount: Int) -> CGRect { MenuCard.frame(itemCount: itemCount) }

    var body: some View {
        MenuCard(artworkURL: song.artworkURL, title: song.title, subtitle: song.artist,
                 rows: items.map { MenuCard.Row(title: Self.title($0, liked: isLiked), glyph: Self.glyph($0, liked: isLiked)) },
                 onSelect: { onSelect(items[$0]) })
    }

    static func title(_ item: SongMenuItem, liked: Bool = false) -> String {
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
        case .addToLiked: liked ? EditStrings.removeFromLiked : EditStrings.addToLiked
        case .hideInAlbum: EditStrings.hideInAlbum
        case .hideInPlaylist: EditStrings.hideInPlaylist
        }
    }

    private static func glyph(_ item: SongMenuItem, liked: Bool) -> MenuGlyph {
        switch item {
        case .share: .line(.share)
        case .addToPlaylist: .line(.addToPlaylist)
        case .exclude: .line(.exclude)
        case .removeFromPlaylist: .line(.remove)
        case .addToQueue: .line(.addToQueue)
        case .goToQueue: .line(.goToQueue)
        case .goToAlbum: .line(.album)
        case .goToArtist: .line(.artist)
        case .goToRadio: .line(.radio)
        case .addToLiked: liked ? .saved : .liked
        case .hideInAlbum, .hideInPlaylist: .line(.hide)
        }
    }
}

/// Page menus: titles and icons (popover and sheet).
enum PageMenuText {
    static func title(_ item: PageMenuItem) -> String {
        switch item {
        case .sort: MyPlaylistStrings.chipSort
        case .share: QueueStrings.menuShare
        case .addToThisPlaylist: MyPlaylistStrings.addToThisPlaylist
        case .download: PlaylistStrings.download
        case .editPlaylist: EditStrings.editPlaylist
        case .nameAndDetails: MyPlaylistStrings.chipDetails
        case .createCoverArt: MyPlaylistStrings.menuCoverArt
        case .switchToVideo: EditStrings.switchToVideo
        case .excludePlaylist: QueueStrings.menuExclude
        case .makePublic: MyPlaylistStrings.menuPublic
        case .deletePlaylist: MyPlaylistStrings.menuDelete
        case .addToQueue: QueueStrings.menuAddToQueue
        case .addToOtherPlaylist: QueueStrings.menuAddToPlaylist
        case let .saveToLibrary(saved): saved ? EditStrings.removeFromLibrary : EditStrings.addToLibrary
        case .addToPlaylist: MyPlaylistStrings.addSong
        case .goToArtist: ArtistStrings.goToArtist
        case .goToRadio: MyPlaylistStrings.songMenuGoToRadio
        case let .follow(following): following ? EditStrings.unfollow : EditStrings.follow
        }
    }

    /// nil: text only (the popover's lower items, as in Spotify's menu).
    static func glyph(_ item: PageMenuItem) -> MenuGlyph? {
        switch item {
        case .sort: .line(.sort)
        case .share: .line(.share)
        case .addToThisPlaylist, .addToPlaylist: .line(.addToPlaylist)
        case .download: .line(.download)
        case .editPlaylist: .line(.edit)
        case .nameAndDetails: .line(.pencil)
        case .createCoverArt: .line(.coverArt)
        case .switchToVideo: .line(.video)
        case .excludePlaylist: .line(.exclude)
        case let .saveToLibrary(saved): saved ? .saved : .line(.addToPlaylist)
        case .addToQueue: .line(.addToQueue)
        case .goToArtist: .line(.artist)
        case .goToRadio: .line(.radio)
        case let .follow(following): .line(following ? .following : .follow)
        case .makePublic, .deletePlaylist, .addToOtherPlaylist: nil
        }
    }

    /// The popover's entries: icons as in the demo (my playlist: none from "Exclude" on; YouTube
    /// playlist: Exclude and Add to Queue have them, "Add to other playlist" does not).
    static func popoverEntries(_ items: [PageMenuItem], myPlaylist: Bool, action: @escaping (PageMenuItem) -> Void,
                               inert: @escaping (PageMenuItem) -> Void) -> [MenuEntry] {
        var entries: [MenuEntry] = []
        var iconsEnd = false
        for item in items {
            if myPlaylist && item == .excludePlaylist { iconsEnd = true }
            let icon: MenuGlyph? = iconsEnd ? nil : Self.glyph(item)
            let run: () -> Void = item.isBuilt ? { action(item) } : { inert(item) }
            entries.append(.item(title: Self.title(item), glyph: icon, tall: item == .excludePlaylist, action: run))
            if item.dividerAfter { entries.append(.divider) }
        }
        return entries
    }
}
