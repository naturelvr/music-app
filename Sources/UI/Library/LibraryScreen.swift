import SwiftUI

/// The Library tab, built 1:1 from `design/Library.dc.html` (list) and
/// `design/LibraryGrid.dc.html` (grid). Real data only: today that is the pinned
/// "Liked songs" entry once a song is liked; playlists, albums and artists don't exist yet.
struct LibraryScreen: View {
    let likes: LikedSongs
    /// My playlists (0.15.0): right after Liked songs, newest first.
    let playlists: Playlists
    /// Followed artists and saved albums (0.18.0).
    let collections: SavedCollections
    /// Touch and hold menus (0.25.0).
    let services: PageServices
    let onShowDebug: () -> Void
    /// The "N": Settings (0.23.0).
    let onOpenSettings: () -> Void
    /// Tapping "Liked songs" opens its page (0.12.0).
    var onOpen: (LibraryItem) -> Void = { _ in }
    /// Bumped when the Library tab is tapped while Library shows: back to the top (0.34.1).
    var topRequest = 0
    /// "+": the Create sheet (0.15.0).
    var onCreate: () -> Void = {}

    enum Layout: String { case list, grid }
    @AppStorage(LibraryValues.layoutKey) private var layout: Layout = .list
    /// Recently added or Title (0.25.0).
    @AppStorage(PlaylistSort.libraryKey) private var sortRaw = PlaylistSort.recentlyAdded.rawValue

    @State private var scrollPosition = ScrollPosition(edge: .top)

    private typealias V = LibraryValues
    private typealias H = HomeValues

    private var sort: PlaylistSort { PlaylistSort(rawValue: sortRaw) ?? .recentlyAdded }

    /// Pinned Liked songs first, then my playlists, newest created first (Nikola, Phase 4).
    /// 0.18.0: followed artists and saved albums mixed in by date (newest first), or all by title (0.25.0).
    private var items: [LibraryItem] {
        var all: [LibraryItem] = []
        var rest: [LibraryItem] = []
        if !likes.isEmpty {
            all.append(LibraryItem(id: "liked", title: LibraryStrings.likedSongs, kind: .liked,
                                   pinned: true, covers: [], lastChange: likes.lastChange ?? .distantPast))
        }
        for playlist in playlists.all {
            rest.append(.playlist(playlist, image: playlists.coverImage(playlist.id)))
        }
        for artist in collections.artists {
            rest.append(LibraryItem(id: "artist:" + artist.id, title: artist.name, kind: .artist, pinned: false,
                                    covers: [artist.photoURL.flatMap(URL.init(string:))], lastChange: artist.savedAt,
                                    browseID: artist.id))
        }
        for album in collections.albums {
            rest.append(LibraryItem(id: "album:" + album.id, title: album.title, kind: .album, pinned: false,
                                    covers: [album.artworkURL.flatMap(URL.init(string:))], lastChange: album.savedAt,
                                    browseID: album.id, owner: album.artist, releaseKind: album.kind))
        }
        for saved in collections.playlists {
            rest.append(LibraryItem(id: "yt:" + saved.id, title: saved.title, kind: .ytPlaylist, pinned: false,
                                    covers: [saved.artworkURL.flatMap(URL.init(string:))], lastChange: saved.savedAt,
                                    browseID: saved.id, owner: saved.owner))
        }
        // Stable: playlists keep their order among themselves.
        return all + sort.apply(rest, title: \.title, artist: { $0.owner ?? "" }, album: { _ in "" }, added: { $0.lastChange })
    }

    var body: some View {
        let items = self.items
        ZStack(alignment: .topLeading) {
            HomeBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    sortRow
                    if items.isEmpty {
                        Text(LibraryStrings.empty)
                            .font(.system(size: V.Empty.fontSize))
                            .foregroundStyle(H.Colours.textSecondary)
                            .padding(.leading, V.Empty.paddingLeft)
                            .padding(.top, V.Empty.marginTop)
                    } else if layout == .list {
                        list(items)
                    } else {
                        grid(items)
                    }
                }
                .padding(.top, V.Content.paddingTop)
                .padding(.bottom, V.Content.paddingBottom)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition($scrollPosition)
            .scrollIndicators(.hidden)
            .ignoresSafeArea()

            TopFade()
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        // Mockup canvas (402 x 874 = the iPhone 17 screen), anchored top-left in a full-screen frame.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(H.Colours.textMain)
        .onChange(of: topRequest) { withAnimation { scrollPosition.scrollTo(edge: .top) } }
    }

    // MARK: Header

    private var header: some View {
        typealias Hd = V.Header
        return HStack(spacing: 0) {
            ProfileButton(onTap: onOpenSettings, onLongPress: onShowDebug)
            Text(LibraryStrings.title)
                .font(.system(size: Hd.titleSize, weight: Hd.titleWeight))
                .tracking(Hd.titleTracking)
                .lineLimit(1)
                .padding(.leading, Hd.titleMarginLeft)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            // Plus: the Create sheet (0.15.0). 0.22.0: the inert search icon is gone (Search is a tab).
            Button(action: onCreate) {
                headerIcon(V.Icon.plus, label: LibraryStrings.newPlaylist)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.leading, Hd.plusMarginLeft)
        }
        .frame(height: Hd.height)
        .padding(.leading, Hd.paddingLeft)
        .padding(.trailing, Hd.paddingRight)
        .padding(.top, Hd.marginTop)
    }

    private func headerIcon(_ name: String, label: String) -> some View {
        typealias Hd = V.Header
        return Image(name)
            .renderingMode(.template)
            .resizable()
            .frame(width: Hd.iconSize, height: Hd.iconSize)
            .foregroundStyle(H.Colours.textMain)
            .frame(width: Hd.buttonSize, height: Hd.buttonSize)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
    }

    // MARK: Sort row

    private var sortRow: some View {
        typealias S = V.SortRow
        let toggleIcon = layout == .list ? V.Icon.grid : V.Icon.list
        return HStack(spacing: 0) {
            sortMenu
            Spacer(minLength: 0)
            Button {
                layout = layout == .list ? .grid : .list
            } label: {
                Image(toggleIcon)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: S.toggleIconSize, height: S.toggleIconSize)
                    .padding(S.togglePadding)
                    // 44 pt touch target around the 20 pt box, without moving it.
                    .contentShape(Rectangle().inset(by: -(S.toggleHitSize - S.toggleIconSize - 2 * S.togglePadding) / 2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(layout == .list ? LibraryStrings.showGrid : LibraryStrings.showList)
        }
        .foregroundStyle(H.Colours.textMain)
        .frame(height: S.height)
        .padding(.leading, S.paddingLeft)
        .padding(.trailing, S.paddingRight)
        .padding(.top, S.marginTop)
    }

    /// The current order; tap for the choices (0.25.0).
    private var sortMenu: some View {
        typealias S = V.SortRow
        // 44 pt touch target around the 24 pt row, without moving it.
        let extra = (S.toggleHitSize - S.height) / 2
        return Menu {
            Picker(MyPlaylistStrings.chipSort, selection: $sortRaw) {
                SortChoices(options: PlaylistSort.libraryOptions)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: S.iconTextGap) {
                Image(V.Icon.sort)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: S.sortIconWidth, height: S.sortIconHeight)
                Text(EditStrings.sortName(sort))
                    .font(.system(size: S.textSize))
            }
            .foregroundStyle(H.Colours.textMain)
            .frame(height: S.height)
            .padding(extra)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .padding(-extra)
        .accessibilityLabel(MyPlaylistStrings.chipSort)
        .accessibilityValue(EditStrings.sortName(sort))
    }

    /// What touch and hold is about; nil if the entry has just gone.
    private func menu(_ item: LibraryItem) -> PageMenu? {
        let subject: PageMenuSubject? = switch item.kind {
        case .liked: .liked
        case .playlist: item.playlistID.map { .playlist($0) }
        case .artist:
            collections.artists.first { $0.id == item.browseID }
                .map { .artist(BrowseArtist(id: $0.id, name: $0.name, photoURL: $0.photoURL)) }
        case .album:
            collections.albums.first { $0.id == item.browseID }.map { album in
                .album(SearchAlbum(release: BrowseRelease(id: album.id, title: album.title, kind: album.kind, year: album.year,
                                                          artworkURL: album.artworkURL),
                                   artist: album.artist, artistID: album.artistID, isExplicit: false))
            }
        case .ytPlaylist:
            collections.playlists.first { $0.id == item.browseID }.map { saved in
                .ytPlaylist(SearchPlaylist(id: saved.id, title: saved.title, owner: saved.owner, artworkURL: saved.artworkURL))
            }
        }
        return subject.map { PageMenu(subject: $0, services: services) }
    }

    // MARK: List

    private func list(_ items: [LibraryItem]) -> some View {
        typealias L = V.List
        return LazyVStack(alignment: .leading, spacing: L.rowGap) {
            ForEach(items) { item in
                // Tapping opens the item's page.
                Button { onOpen(item) } label: {
                    HStack(spacing: L.coverGap) {
                        LibraryCover(item: item, size: L.coverSize, radius: L.coverRadius)
                        ZStack(alignment: .topLeading) {
                            Color.clear
                            Text(item.title)
                                .font(.system(size: L.titleSize))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: L.titleLineHeight)
                                .offset(y: L.titleTop)
                            LibrarySubtitle(item: item)
                                .frame(height: L.subtitleLineHeight)
                                .offset(y: L.subtitleTop)
                        }
                        .frame(height: L.rowHeight)
                    }
                    .padding(.leading, L.paddingLeft)
                    .frame(height: L.rowHeight)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityElement(children: .combine)
                .contextMenu { menu(item) } preview: {
                    HeldRowPreview(title: item.title, subtitle: item.heldSubtitle) {
                        LibraryCover(item: item, size: 48, radius: 4)
                    }
                }
            }
        }
        .padding(.top, L.marginTop)
    }

    // MARK: Grid

    private func grid(_ items: [LibraryItem]) -> some View {
        typealias G = V.Grid
        let columns = Array(repeating: GridItem(.fixed(G.cellWidth), spacing: G.gap, alignment: .topLeading),
                            count: G.columns)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: G.gap) {
            ForEach(items) { item in
                Button { onOpen(item) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        LibraryCover(item: item, size: G.cellWidth, radius: G.coverRadius)
                        Text(item.title)
                            .font(.system(size: G.titleSize))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(height: G.titleLineHeight)
                            .padding(.top, G.titleTop)
                        LibrarySubtitle(item: item)
                            .frame(height: G.subtitleLineHeight)
                            .padding(.top, G.subtitleTop)
                    }
                    .frame(width: G.cellWidth, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityElement(children: .combine)
                .contentShape(.contextMenuPreview, .rect(cornerRadius: 12))
                .contextMenu { menu(item) }
            }
        }
        .padding(.horizontal, G.sidePadding)
        .padding(.top, G.marginTop)
    }
}

/// One Library entry: the pinned "Liked songs" or one of my playlists.
struct LibraryItem: Identifiable {
    enum Kind { case liked, playlist, artist, album, ytPlaylist }
    let id: String
    let title: String
    let kind: Kind
    let pinned: Bool
    /// Playlists: 4 covers = 2 x 2 collage, 1 = that cover alone, none = placeholder.
    let covers: [URL?]
    let lastChange: Date
    var playlistID: UUID? = nil
    /// 0.18.0: artist or album page id.
    var browseID: String? = nil
    /// Albums: the artist; YouTube playlists: the owner. Shown after the kind.
    var owner: String? = nil
    var releaseKind: ReleaseKind? = nil
    /// 0.20.0: my playlist's picked photo (Name & details), shown instead of the collage.
    var customImage: UIImage? = nil

    /// The subtitle as one text, for the lifted row.
    var heldSubtitle: String {
        switch kind {
        case .liked: LibraryStrings.typePlaylist
        case .artist: ArtistStrings.artist
        case .playlist: LibraryStrings.typePlaylist + " • " + MyPlaylistStrings.ownerName
        case .ytPlaylist: LibraryStrings.typePlaylist + " • " + (owner ?? "")
        case .album: ArtistStrings.kind(releaseKind ?? .album) + " • " + (owner ?? "")
        }
    }

    /// One of my playlists (Library, picker, Name & details).
    static func playlist(_ playlist: Playlist, image: UIImage? = nil) -> LibraryItem {
        let covers: [URL?]
        switch playlist.collage {
        case .placeholder: covers = []
        case let .single(url): covers = [URL(string: url)]
        case let .grid(urls): covers = urls.map { URL(string: $0) }
        }
        return LibraryItem(id: playlist.id.uuidString, title: playlist.name, kind: .playlist, pinned: false,
                           covers: covers, lastChange: playlist.createdAt, playlistID: playlist.id, customImage: image)
    }
}

/// Pin (if pinned) + "Playlist"; my playlists add " • nikola" (Library board).
private struct LibrarySubtitle: View {
    let item: LibraryItem
    private typealias P = LibraryValues.Pin

    var body: some View {
        HStack(spacing: P.gap) {
            if item.pinned {
                Image(LibraryValues.Icon.pin)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: P.size, height: P.size)
                    .rotationEffect(.degrees(P.rotation))
                    .foregroundStyle(AppAccent.color)
                    .accessibilityLabel(LibraryStrings.pinned)
            }
            Group {
                if item.kind == .playlist || item.kind == .album || item.kind == .ytPlaylist {
                    // Library board: "Playlist", the dot (11 pt, 5 pt each side), the owner.
                    HStack(spacing: 0) {
                        Text(item.kind == .album ? ArtistStrings.kind(item.releaseKind ?? .album) : LibraryStrings.typePlaylist)
                        Text(verbatim: "•")
                            .font(.system(size: 11))
                            .baselineOffset(1)
                            .padding(.horizontal, 5)
                        Text(verbatim: item.kind == .playlist ? MyPlaylistStrings.ownerName : (item.owner ?? ""))
                    }
                } else if item.kind == .artist {
                    Text(ArtistStrings.artist)
                } else {
                    Text(LibraryStrings.typePlaylist)
                }
            }
                .font(.system(size: LibraryValues.List.subtitleSize))
                .foregroundStyle(HomeValues.Colours.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

/// Liked songs: gradient + white heart. Playlists: 2 x 2 collage of the first four song covers
/// (fewer songs: what exists; none: a plain dark glass square).
struct LibraryCover: View {
    let item: LibraryItem
    let size: CGFloat
    let radius: CGFloat
    private typealias C = LibraryValues.Cover

    var body: some View {
        Group {
            switch item.kind {
            case .liked:
                ZStack {
                    LinearGradient(stops: C.likedStops, startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(LibraryValues.Icon.heart)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: size * C.heartFraction, height: size * C.heartFraction)
                        .foregroundStyle(.white)
                }
            case .playlist:
                if let image = item.customImage {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    collage
                }
            case .album, .artist, .ytPlaylist:
                CoverArt(url: item.covers.first ?? nil, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: item.kind == .artist ? size / 2 : radius))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var collage: some View {
        let covers = Array(item.covers.prefix(C.collageCount))
        if covers.isEmpty {
            Color.clear.glassEffect(.regular, in: .rect(cornerRadius: radius))
        } else if covers.count == 1 {
            // Fewer than four distinct covers: the first song's cover alone.
            CoverArt(url: covers[0], size: size)
        } else {
            let half = size / 2
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    cell(covers, 0, half)
                    cell(covers, 1, half)
                }
                GridRow {
                    cell(covers, 2, half)
                    cell(covers, 3, half)
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ covers: [URL?], _ index: Int, _ side: CGFloat) -> some View {
        if covers.indices.contains(index) {
            CoverArt(url: covers[index], size: side)
        } else {
            HomeValues.Colours.coverPlaceholder.frame(width: side, height: side)
        }
    }
}
