import SwiftUI
import UIKit

/// One of my playlists (0.15.0), pushed from Library.
/// - Empty: boards PlaylistEmpty / PlaylistEmptyScrolled (title, owner, "0 min",
///   "+ Add to this playlist", "Recommended songs" with 6 rows and Refresh). 0.24.0: no Shuffle or
///   Play until there is a song.
/// - With songs: boards PlaylistChill / PlaylistScrolled (collage header, actions, chips, rows),
///   then the same "Recommended songs" block under the rows.
/// 0.16.0 (build 5B, PlaylistScrollDemo): the chips are gone; with songs, the collage is pinned
/// behind the page and zooms/fades with the scroll, the find bar rests at 495.4 as an overlay
/// (`FindBar.swift`) and collapses at the header line; header band from offset 250 (with songs) /
/// 200 (empty) over 50 pt. All of it from `ScrollCollapse` (pure, tested).
/// 0.16.1 (Nikola, 20 Dec): with songs, the find bar is hidden at rest and revealed by pulling down
/// from the top (zone 134 above the page, bar at 115); rows from 495.4 (the bar's old top).
/// `scroll.offset` is the page offset (raw scroll offset - zone).
struct MyPlaylistScreen: View {
    let id: UUID
    let player: Player
    let playlists: Playlists
    let recommendations: PlaylistRecommendations
    let metrics: Metrics
    /// The menus (0.25.0) and the Add sheet.
    let services: PageServices
    /// Back button (0.17.0: the page lives in `PageNavigation`, not a NavigationStack).
    let onBack: () -> Void

    /// Its raw offset keeps the page still when the zone changes.
    @State private var scroll = PageScroll()
    @State private var find = FindState()
    @FocusState private var findFocused: Bool
    @State private var keyboardHeight: CGFloat = 0
    /// Opens scrolled past the reveal zone (0.16.1); set to the zone in `init`.
    @State private var scrollPosition: ScrollPosition
    @State private var gesture = RevealGesture()
    /// 0.20.0: the Sort choice, remembered per playlist (view only).
    @AppStorage private var sortRaw: String

    private typealias V = MyPlaylistValues
    private typealias H = HomeValues
    private typealias C = MyPlaylistValues.Colours

    init(id: UUID, player: Player, playlists: Playlists, recommendations: PlaylistRecommendations,
         metrics: Metrics, services: PageServices, onBack: @escaping () -> Void) {
        self.id = id
        self.player = player
        self.playlists = playlists
        self.recommendations = recommendations
        self.metrics = metrics
        self.services = services
        self.onBack = onBack
        let empty = playlists.playlist(id)?.songs.isEmpty ?? true
        let zone = (empty ? ScrollCollapse.Page.emptyPlaylist : .playlistWithSongs).revealDistance ?? 0
        _scrollPosition = State(initialValue: ScrollPosition(point: CGPoint(x: 0, y: zone)))
        _sortRaw = AppStorage(wrappedValue: PlaylistSort.custom.rawValue, PlaylistSort.storageKey(id.uuidString))
    }

    private var sort: PlaylistSort { PlaylistSort(rawValue: sortRaw) ?? .custom }

    /// The songs in the chosen sort (the playlist's own order is unchanged).
    private func sortedSongs(_ playlist: Playlist) -> [PlaylistSong] {
        playlist.sortedSongs(sort)
    }

    /// Room for the description under the title (0.20.0): everything below moves down by this.
    private func descriptionShift(_ playlist: Playlist) -> CGFloat {
        playlist.description == nil ? 0 : V.Filled.descriptionShift
    }

    var body: some View {
        Group {
            if let playlist = playlists.playlist(id) {
                page(playlist)
            } else {
                // Gone (debug "Clear all playlists"): back to Library.
                HomeBackground().onAppear { onBack() }
            }
        }
    }

    private func page(_ playlist: Playlist) -> some View {
        let empty = playlist.songs.isEmpty
        let kind: ScrollCollapse.Page = empty ? .emptyPlaylist : .playlistWithSongs
        let zone = CGFloat(kind.revealDistance ?? 0)
        return ZStack(alignment: .topLeading) {
            HomeBackground()
            if !empty {
                collage(playlist)
                    .modifier(CollageMotion(scroll: scroll))
            }

            ScrollView {
                Group {
                    if empty { emptyContent(playlist) } else { filledContent(playlist) }
                }
                .padding(.top, zone)
                .padding(.bottom, max(PlaylistValues.Content.paddingBottom, keyboardHeight))
                .frame(maxWidth: .infinity, minHeight: find.minimumContentHeight(reveal: zone, screenHeight: H.canvasHeight),
                       alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
            .hidesSystemTopBlur()
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition($scrollPosition)
            .scrollTargetBehavior(RevealSnap(reveal: zone, gesture: gesture))
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, new in
                scroll.raw = new
                scroll.offset = new - zone
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { gesture.start = Double(scroll.offset) }
            }
            .onChange(of: empty) { wasEmpty, nowEmpty in
                // First song added on the empty page (or the last one removed): the zone appears or
                // goes; keep the page offset so the content doesn't jump by the zone. The raw offset
                // is unchanged by the insertion, so the old page offset is raw - old zone.
                let oldZone = CGFloat((wasEmpty ? ScrollCollapse.Page.emptyPlaylist : .playlistWithSongs).revealDistance ?? 0)
                let newZone = CGFloat((nowEmpty ? ScrollCollapse.Page.emptyPlaylist : .playlistWithSongs).revealDistance ?? 0)
                scrollPosition.scrollTo(point: CGPoint(x: 0, y: max(0, scroll.raw - oldZone) + newZone))
            }

            PlaylistBand(name: playlist.name, kind: kind, scroll: scroll)
            if let reveal = kind.revealDistance {
                // Above the header band: it sits at 115, just under the band's line (0.16.1).
                FindField(placeholder: MyPlaylistStrings.findInPlaylist, query: $find.query, focused: $findFocused,
                          onMeasure: { find.measuredY = $0 })
                    .modifier(CollapsingFindBar(reveal: CGFloat(reveal), scroll: scroll, pinBlend: find.pinBlend))
            }
            backButton
            moreButton
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
        .modifier(FindPinning(screen: "Playlist", focused: findFocused, scroll: scroll, state: $find, metrics: metrics))
        .foregroundStyle(C.text)
        .onAppear {
            recommendations.ensureLoaded(id)
            metrics.recordQueueEvent("Playlist page: \(playlist.name), \(playlist.songs.count) songs")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardHeight = max(0, H.canvasHeight - frame.minY)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
    }

    /// Rows shown: all songs, or those whose title or artist contains the query (case and accent
    /// insensitive), as on Liked songs.
    private func shownSongs(_ playlist: Playlist) -> [PlaylistSong] {
        let songs = sortedSongs(playlist)
        let needle = find.trimmedQuery
        guard !needle.isEmpty else { return songs }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return songs.filter {
            $0.title.range(of: needle, options: options) != nil || $0.artist.range(of: needle, options: options) != nil
        }
    }

    // MARK: Empty playlist

    private func emptyContent(_ playlist: Playlist) -> some View {
        typealias E = V.Empty
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.clear
                centred(playlist.name, size: E.titleSize, weight: .bold, lineHeight: E.titleLineHeight, top: E.titleTop)
                    .accessibilityAddTraits(.isHeader)
                centred(MyPlaylistStrings.ownerName, size: E.ownerSize, weight: .semibold,
                        lineHeight: E.ownerLineHeight, top: E.ownerTop)
                centred(duration(playlist), size: E.durationSize, weight: .regular,
                        lineHeight: E.durationLineHeight, top: E.durationTop)
                    .foregroundStyle(C.meta)
                whitePill(width: E.addWidth) {
                    HStack(spacing: E.addGap) {
                        SymbolIcon(name: AppSymbol.plus, width: E.addPlusWidth)
                            .frame(width: E.addPlusSize, height: E.addPlusSize)
                        Text(MyPlaylistStrings.addToThisPlaylist)
                    }
                } action: {
                    openAddSheet()
                }
                .offset(x: E.addX, y: E.addTop)
            }
            .frame(width: H.canvasWidth, height: E.headingTop, alignment: .topLeading)

            recommendedBlock(playlist)
        }
    }

    // MARK: Playlist with songs

    private func filledContent(_ playlist: Playlist) -> some View {
        typealias F = V.Filled
        let currentID = player.nowPlaying?.videoID
        let shown = shownSongs(playlist)
        return VStack(alignment: .leading, spacing: 0) {
            // The collage is pinned behind the ScrollView; rows from 495.4 (0.16.1).
            ZStack(alignment: .topLeading) {
                Color.clear
                Text(playlist.name)
                    .font(.system(size: F.titleSize, weight: .bold))
                    .tracking(F.titleTracking)
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .frame(width: H.canvasWidth, height: F.titleLineHeight)
                    .offset(y: F.titleTop)
                    .accessibilityAddTraits(.isHeader)
                if let text = playlist.description {
                    centred(text, size: F.descriptionSize, weight: .regular, lineHeight: F.descriptionLineHeight,
                            top: F.descriptionTop)
                        .foregroundStyle(C.metaChill)
                }
                let shift = descriptionShift(playlist)
                centred(MyPlaylistStrings.ownerName, size: F.ownerSize, weight: .regular,
                        lineHeight: F.ownerLineHeight, top: F.ownerTop + shift)
                    .foregroundStyle(C.metaChill)
                centred(duration(playlist), size: F.durationSize, weight: .regular,
                        lineHeight: F.durationLineHeight, top: F.durationTop + shift)
                    .foregroundStyle(C.metaChill)
                filledActions(playlist)
                    .offset(y: shift)
            }
            .frame(width: H.canvasWidth, height: F.rowsTop + descriptionShift(playlist), alignment: .topLeading)

            LazyVStack(alignment: .leading, spacing: PlaylistValues.Rows.gap) {
                ForEach(shown) { entry in
                    LikedRow(song: entry.song, isCurrent: entry.videoId == currentID,
                             onPlay: { play(playlist, from: entry.videoId) },
                             menu: SongMenu(song: entry.song, context: playlist.name, place: .myPlaylist,
                                            playlistID: id, services: services))
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            if find.trimmedQuery.isEmpty {
                recommendedBlock(playlist)
                    .padding(.top, F.recommendedGap)
            } else if shown.isEmpty {
                FindNoResults()
            }
        }
    }

    private func collage(_ playlist: Playlist) -> some View {
        typealias F = V.Filled
        let w = H.canvasWidth
        let h = F.collageHeight
        return Group {
            if let image = playlists.coverImage(playlist.id) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: w, height: h)
                    .clipped()
            } else {
                switch playlist.collage {
                case .placeholder:
                    H.Colours.coverPlaceholder
                case let .single(url):
                    CoverArt(url: URL(string: url), size: w)
                        .frame(width: w, height: h)
                        .clipped()
                case let .grid(urls):
                    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                        GridRow {
                            collageCell(urls[0], w / 2, h / 2)
                            collageCell(urls[1], w / 2, h / 2)
                        }
                        GridRow {
                            collageCell(urls[2], w / 2, h / 2)
                            collageCell(urls[3], w / 2, h / 2)
                        }
                    }
                }
            }
        }
        .frame(width: w, height: h)
        .overlay {
            // Shade inside the mask: its bottom fades out with the collage (no edge at any offset).
            LinearGradient(stops: [.init(color: .black.opacity(0), location: F.shadeFrom),
                                   .init(color: .black.opacity(F.shadeOpacity), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .mask {
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: F.collageMaskSolidTo),
                                   .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func collageCell(_ url: String, _ width: CGFloat, _ height: CGFloat) -> some View {
        CoverArt(url: URL(string: url), size: max(width, height))
            .frame(width: width, height: height)
            .clipped()
    }

    private func filledActions(_ playlist: Playlist) -> some View {
        typealias A = PlaylistValues.Actions
        typealias F = V.Filled
        return ZStack(alignment: .topLeading) {
            Color.clear
            glassCircle {
                Image(PlaylistValues.Icon.shuffle)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: A.shuffleIconWidth, height: A.shuffleIconHeight)
            } action: { playAll(playlist, shuffled: true) }
            .accessibilityLabel(PlaylistStrings.shuffle)
            .offset(x: A.pairShuffleX, y: F.circleTop)

            Button { playAll(playlist, shuffled: false) } label: {
                HStack(spacing: A.playGap) {
                    PlayGlyph(box: A.playIconSize)
                    Text(PlaylistStrings.play)
                        .font(.system(size: A.playTextSize, weight: A.playTextWeight))
                }
                .foregroundStyle(PlaylistValues.Colours.playInk)
                .frame(width: A.playWidth, height: A.playHeight)
                .background(PlaylistValues.Colours.playFill, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .offset(x: A.pairPlayX, y: F.playTop)
        }
        .frame(width: H.canvasWidth, height: F.circleTop + V.Glass.size, alignment: .topLeading)
    }

    // MARK: Recommended songs

    /// Heading, 6 rows (shimmer while loading, nothing after a failure), Refresh.
    private func recommendedBlock(_ playlist: Playlist) -> some View {
        typealias E = V.Empty
        typealias R = V.Row
        let state = recommendations.state(id)
        let songs = state.list?.shown ?? []
        return VStack(alignment: .leading, spacing: 0) {
            Text(MyPlaylistStrings.recommended)
                .font(.system(size: E.headingSize, weight: .bold))
                .lineLimit(1)
                .frame(height: E.headingLineHeight)
                .padding(.leading, E.headingX)
                .accessibilityAddTraits(.isHeader)

            Group {
                if state.loading {
                    VStack(alignment: .leading, spacing: R.pitch - R.height) {
                        ForEach(0..<RecommendationMerge.pageSize, id: \.self) { _ in ShimmerRow() }
                    }
                    .transition(.opacity)
                } else if !songs.isEmpty {
                    VStack(alignment: .leading, spacing: R.pitch - R.height) {
                        ForEach(songs) { song in
                            RecommendationRow(song: song, isCurrent: song.videoID == player.nowPlaying?.videoID,
                                              onPlay: { playRecommendation(song, in: songs) },
                                              onAdd: { add(song) })
                                .transition(.asymmetric(insertion: .opacity,
                                                        removal: .move(edge: .trailing).combined(with: .opacity)))
                        }
                    }
                    .id(state.generation)
                    .transition(.opacity)
                }
            }
            .padding(.top, E.headingToRows - E.headingLineHeight)
            .animation(.easeInOut(duration: 0.3), value: state.generation)
            .animation(.easeInOut(duration: 0.3), value: state.loading)

            whitePill(width: E.refreshWidth) {
                Text(MyPlaylistStrings.refresh)
            } action: {
                withAnimation(.easeInOut(duration: 0.3)) { recommendations.refresh(id) }
            }
            .padding(.leading, E.refreshX)
            // 64.1 below the last row's top = 16.1 below its bottom; no rows: where they would start.
            .padding(.top, state.loading || !songs.isEmpty ? E.refreshBelowLastRow - R.height : 0)
        }
    }

    // MARK: Back, menu

    private var backButton: some View {
        PageBackButton(action: onBack)
    }

    private var moreButton: some View {
        GlassMenuButton {
            PageMenu(subject: .playlist(id), services: services, sort: $sortRaw)
        } icon: {
            PageDotsIcon()
        }
        .offset(x: V.Glass.moreX, y: V.Glass.y)
    }

    /// The Add sheet ("+ Add to this playlist" on the empty page).
    private func openAddSheet() {
        findFocused = false
        services.sheets.openAdd(id)
    }

    // MARK: Pieces

    private func centred(_ text: String, size: CGFloat, weight: Font.Weight, lineHeight: CGFloat,
                         top: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size, weight: weight))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(width: H.canvasWidth, height: lineHeight)
            .offset(y: top)
    }

    private func glassCircle<Icon: View>(@ViewBuilder icon: () -> Icon, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon()
                .frame(width: V.Glass.size, height: V.Glass.size)
                .glassEffect(.regular, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
    }

    private func whitePill<Label: View>(width: CGFloat, @ViewBuilder label: () -> Label,
                                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .font(.system(size: V.Pill.textSize, weight: .bold))
                .foregroundStyle(C.pillInk)
                .lineLimit(1)
                .frame(width: width, height: V.Pill.height)
                .background(C.pillFill, in: .rect(cornerRadius: V.Pill.radius))
                .contentShape(.rect(cornerRadius: V.Pill.radius))
        }
        .buttonStyle(.plain)
    }

    private func duration(_ playlist: Playlist) -> String {
        MyPlaylistStrings.duration(seconds: DurationText.totalSeconds(playlist.songs.map(\.durationText)))
    }

    // MARK: Behaviour

    /// Row tap: the whole playlist is the queue, from the tapped song (list rule).
    private func play(_ playlist: Playlist, from videoID: String) {
        let songs = sortedSongs(playlist).map(\.song)
        guard let index = songs.firstIndex(where: { $0.videoID == videoID }) else { return }
        player.playList(songs, startAt: index, context: playlist.name)
    }

    private func playAll(_ playlist: Playlist, shuffled: Bool) {
        let songs = sortedSongs(playlist).map(\.song)
        guard !songs.isEmpty else { return }
        let start = shuffled ? Int.random(in: songs.indices) : 0
        player.playList(songs, startAt: start, context: playlist.name, shuffle: shuffled)
    }

    /// Recommendation tap: the queue is the shown recommendations, from the tapped one.
    private func playRecommendation(_ song: Song, in songs: [Song]) {
        guard let index = songs.firstIndex(where: { $0.videoID == song.videoID }) else { return }
        player.playList(songs, startAt: index, context: QueueContext.recommended)
    }

    /// Flow 3: into the playlist (top), the row slides out, the next one fills in; light haptic.
    private func add(_ song: Song) {
        let added = playlists.add(song, to: id)
        Haptics.light()
        metrics.recordQueueEvent("Playlist: \(added ? "added" : "already had") \(song.videoID) from Recommended songs")
        withAnimation(.easeInOut(duration: 0.3)) {
            recommendations.songAdded(song.videoID, to: id)
        }
    }
}

/// The collage with the scroll: up at 35% speed, zooming to 1.2, gone by 330 (`ScrollCollapse.collage`).
private struct CollageMotion: ViewModifier {
    let scroll: PageScroll

    func body(content: Content) -> some View {
        let c = ScrollCollapse.collage(offset: Double(scroll.offset))
        return content
            .scaleEffect(CGFloat(c.scale), anchor: .top)
            .offset(y: CGFloat(c.translateY))
            .opacity(c.opacity)
    }
}

/// The blur at the top; empty: the name in a glass pill; with songs: the small title.
private struct PlaylistBand: View {
    let name: String
    let kind: ScrollCollapse.Page
    let scroll: PageScroll

    private typealias V = MyPlaylistValues

    var body: some View {
        let opacity = ScrollCollapse.headerOpacity(page: kind, offset: Double(scroll.offset))
        let empty = kind == .emptyPlaylist
        ZStack(alignment: .topLeading) {
            ScrolledHeader(title: name, reach: opacity, titleOpacity: empty ? 0 : opacity, inset: 76)
            if empty {
                Text(name)
                    .font(.system(size: V.Empty.namePillTextSize, weight: .bold))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(width: V.Empty.namePillWidth, height: V.Empty.namePillHeight)
                    .glassEffect(.regular, in: .capsule)
                    .offset(x: V.Empty.namePillX, y: V.Glass.y)
                    .opacity(opacity)
                    .accessibilityHidden(opacity < 0.5)
            }
        }
        .frame(width: HomeValues.canvasWidth, height: V.Header.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// A "Recommended songs" row: cover, title, artist, circled "+".
private struct RecommendationRow: View {
    let song: Song
    let isCurrent: Bool
    let onPlay: () -> Void
    let onAdd: () -> Void

    private typealias R = MyPlaylistValues.Row
    private typealias C = MyPlaylistValues.Colours

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onPlay) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    CoverArt(url: song.artworkURL, size: R.coverSize)
                        .clipShape(.rect(cornerRadius: R.coverRadius))
                        .offset(x: R.coverX)
                    Text(song.title)
                        .font(.system(size: R.titleSize))
                        .foregroundStyle(isCurrent ? AppAccent.color : C.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: R.textWidth, height: R.titleLineHeight, alignment: .leading)
                        .offset(x: R.textX, y: R.titleTop)
                    RowSubtitle(song: song)
                        .frame(width: R.textWidth, height: R.subtitleLineHeight, alignment: .leading)
                        .clipped()
                        .offset(x: R.textX, y: R.subtitleTop)
                }
                .frame(width: HomeValues.canvasWidth, height: R.height, alignment: .topLeading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)

            Button(action: onAdd) {
                AddSongIcon()
                    .frame(width: R.hitSize, height: R.hitSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(MyPlaylistStrings.addSong)
            .offset(x: R.plusX - (R.hitSize - R.plusSize) / 2, y: R.plusTop - (R.hitSize - R.plusSize) / 2)
        }
        .frame(width: HomeValues.canvasWidth, height: R.height, alignment: .topLeading)
        .linkAhead(song.videoID)
    }
}

/// The artist under a song's title.
struct RowSubtitle: View {
    let song: Song
    private typealias R = MyPlaylistValues.Row
    private typealias C = MyPlaylistValues.Colours

    var body: some View {
        Text(song.artist)
            .font(.system(size: R.subtitleSize))
            .foregroundStyle(C.subtitle)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// Placeholder row while recommendations load (Claude's design: cover square and two bars that
/// pulse; no board).
private struct ShimmerRow: View {
    @State private var bright = false
    private typealias R = MyPlaylistValues.Row
    private typealias C = MyPlaylistValues.Colours

    var body: some View {
        let fill = bright ? C.shimmerHighlight : C.shimmer
        ZStack(alignment: .topLeading) {
            Color.clear
            RoundedRectangle(cornerRadius: R.coverRadius).fill(fill)
                .frame(width: R.coverSize, height: R.coverSize)
                .offset(x: R.coverX)
            Capsule().fill(fill)
                .frame(width: 160, height: 12)
                .offset(x: R.textX, y: R.titleTop + 2)
            Capsule().fill(fill)
                .frame(width: 100, height: 10)
                .offset(x: R.textX, y: R.subtitleTop + 3)
        }
        .frame(width: HomeValues.canvasWidth, height: R.height, alignment: .topLeading)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { bright = true }
        }
        .accessibilityHidden(true)
    }
}
