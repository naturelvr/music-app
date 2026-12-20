import SwiftUI
import UIKit

/// One of my playlists (0.15.0), pushed from Library.
/// - Empty: boards PlaylistEmpty / PlaylistEmptyScrolled (title, owner, "0 min", shuffle / Play /
///   download, "+ Add to this playlist", "Recommended songs" with 6 rows and Refresh).
/// - With songs: boards PlaylistChill / PlaylistScrolled (collage header, actions, chips, rows),
///   then the same "Recommended songs" block under the rows.
/// Live: back, "..." (only Add to Queue), Play, Shuffle, song rows, recommendation rows (play),
/// their circled "+" (add, Flow 3), Refresh. Inert in 5A: download, "+ Add to this playlist" and
/// the Add chip (Add sheet comes in 5B), Video / Edit / Sort / Name & details, row dots.
/// 0.16.0 (build 5B, PlaylistScrollDemo): the chips are gone; with songs, the collage is pinned
/// behind the page and zooms/fades with the scroll, the find bar rests at 495.4 as an overlay
/// (`FindBar.swift`) and collapses at the header line; header band from offset 250 (with songs) /
/// 200 (empty) over 50 pt. All of it from `ScrollCollapse` (pure, tested).
/// 0.16.1 (Nikola, 20 Dec): with songs, the find bar is hidden at rest and revealed by pulling down
/// from the top (zone 134 above the page, bar at 115); rows from 495.4 (the bar's old top).
/// `offset` is the page offset (raw scroll offset - zone).
struct MyPlaylistScreen: View {
    let id: UUID
    let player: Player
    let playlists: Playlists
    let recommendations: PlaylistRecommendations
    let metrics: Metrics
    /// Add sheet and picker (0.16.0).
    let sheets: PlaylistSheets
    /// The bottom fade is 300 pt under the expanded dock, 90 pt under the collapsed one.
    let dockCollapsed: Bool
    let onScroll: (CGFloat, CGFloat) -> Void
    /// Back button (0.17.0: the page lives in `PageNavigation`, not a NavigationStack).
    let onBack: () -> Void

    @State private var offset: CGFloat = 0
    @State private var menuShown = false
    @State private var find = FindState()
    @FocusState private var findFocused: Bool
    @State private var keyboardHeight: CGFloat = 0
    /// Opens scrolled past the reveal zone (0.16.1); set to the zone in `init`.
    @State private var scrollPosition: ScrollPosition
    @State private var gesture = RevealGesture()
    /// Raw scroll offset (zone included), for keeping the page still when the zone changes.
    @State private var rawOffset: CGFloat = 0
    /// 0.20.0: the Sort sheet's choice, remembered per playlist (view only).
    @AppStorage private var sortRaw: String

    private typealias V = MyPlaylistValues
    private typealias H = HomeValues
    private typealias C = MyPlaylistValues.Colours

    init(id: UUID, player: Player, playlists: Playlists, recommendations: PlaylistRecommendations,
         metrics: Metrics, sheets: PlaylistSheets, dockCollapsed: Bool, onScroll: @escaping (CGFloat, CGFloat) -> Void,
         onBack: @escaping () -> Void) {
        self.id = id
        self.player = player
        self.playlists = playlists
        self.recommendations = recommendations
        self.metrics = metrics
        self.sheets = sheets
        self.dockCollapsed = dockCollapsed
        self.onScroll = onScroll
        self.onBack = onBack
        let empty = playlists.playlist(id)?.songs.isEmpty ?? true
        let zone = (empty ? ScrollCollapse.Page.emptyPlaylist : .playlistWithSongs).revealDistance ?? 0
        _scrollPosition = State(initialValue: ScrollPosition(point: CGPoint(x: 0, y: zone)))
        _sortRaw = AppStorage(wrappedValue: PlaylistSort.custom.rawValue, PlaylistSort.storageKey(id.uuidString))
    }

    private var sort: PlaylistSort { PlaylistSort(rawValue: sortRaw) ?? .custom }

    /// The songs in the chosen sort (the playlist's own order is unchanged).
    private func sortedSongs(_ playlist: Playlist) -> [PlaylistSong] {
        sort.apply(playlist.songs, title: \.title, artist: \.artist, album: { $0.song.album ?? "" }, added: { $0.addedAt })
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
        let headerOpacity = ScrollCollapse.headerOpacity(page: kind, offset: Double(offset))
        let zone = CGFloat(kind.revealDistance ?? 0)
        return ZStack(alignment: .topLeading) {
            HomeBackground()
            if !empty {
                tint
                pinnedCollage(playlist)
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
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition($scrollPosition)
            .scrollTargetBehavior(RevealSnap(reveal: zone, gesture: gesture))
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                rawOffset = new
                offset = new - zone
                onScroll(old - zone, new - zone)
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { gesture.start = Double(offset) }
            }
            .onChange(of: empty) { wasEmpty, nowEmpty in
                // First song added on the empty page (or the last one removed): the zone appears or
                // goes; keep the page offset so the content doesn't jump by the zone. The raw offset
                // is unchanged by the insertion, so the old page offset is raw - old zone.
                let oldZone = CGFloat((wasEmpty ? ScrollCollapse.Page.emptyPlaylist : .playlistWithSongs).revealDistance ?? 0)
                let newZone = CGFloat((nowEmpty ? ScrollCollapse.Page.emptyPlaylist : .playlistWithSongs).revealDistance ?? 0)
                scrollPosition.scrollTo(point: CGPoint(x: 0, y: max(0, rawOffset - oldZone) + newZone))
            }

            bottomFade
            TopFade()
            headerBand(playlist, opacity: headerOpacity, empty: empty)
            if let reveal = kind.revealDistance {
                // Above the header band: it sits at 115, just under the band's line (0.16.1).
                FindField(placeholder: MyPlaylistStrings.findInPlaylist, query: $find.query, focused: $findFocused,
                          onMeasure: { find.measuredY = $0 })
                    .modifier(CollapsingFindBar(reveal: CGFloat(reveal), offset: offset, pinBlend: find.pinBlend))
            }
            backButton
            moreButton
            if menuShown {
                Color.clear
                    .frame(width: H.canvasWidth, height: H.canvasHeight)
                    .contentShape(.rect)
                    .onTapGesture { closeMenu() }
                menu(playlist)
                    .offset(x: QueueValues.Menu.x, y: QueueValues.Menu.y)
                    .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
        .modifier(FindPinning(screen: "Playlist", focused: findFocused, offset: offset, state: $find, metrics: metrics))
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

    /// Fixed tint at the page top (demo `.bgv`), not scrolling; the animated background shows
    /// through everywhere else.
    private var tint: some View {
        LinearGradient(stops: V.Filled.tintStops, startPoint: .top, endPoint: .bottom)
            .frame(width: H.canvasWidth, height: V.Filled.tintHeight)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The collage, pinned to the top (anchor top-centre), moved/zoomed/faded by the offset.
    private func pinnedCollage(_ playlist: Playlist) -> some View {
        let c = ScrollCollapse.collage(offset: Double(offset))
        return collage(playlist)
            .scaleEffect(CGFloat(c.scale), anchor: .top)
            .offset(y: CGFloat(c.translateY))
            .opacity(c.opacity)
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
                LinearGradient(stops: V.Backdrop.stops, startPoint: .top, endPoint: .bottom)
                    .frame(width: H.canvasWidth, height: V.Backdrop.height)
                    .allowsHitTesting(false)
                centred(playlist.name, size: E.titleSize, weight: .bold, lineHeight: E.titleLineHeight, top: E.titleTop)
                    .accessibilityAddTraits(.isHeader)
                centred(MyPlaylistStrings.ownerName, size: E.ownerSize, weight: .semibold,
                        lineHeight: E.ownerLineHeight, top: E.ownerTop)
                centred(duration(playlist), size: E.durationSize, weight: .regular,
                        lineHeight: E.durationLineHeight, top: E.durationTop)
                    .foregroundStyle(C.meta)
                emptyActions
                whitePill(width: E.addWidth) {
                    HStack(spacing: E.addGap) {
                        MyPlaylistShapes.SmallPlus()
                            .stroke(C.pillInk, style: StrokeStyle(lineWidth: E.addPlusStroke, lineCap: .round))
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

    private var emptyActions: some View {
        typealias E = V.Empty
        return ZStack(alignment: .topLeading) {
            Color.clear
            glassCircle {
                MyPlaylistShapes.Shuffle()
                    .stroke(C.text, style: StrokeStyle(lineWidth: E.shuffleStroke * E.shuffleIconSize / 24,
                                                      lineCap: .round, lineJoin: .round))
                    .frame(width: E.shuffleIconSize, height: E.shuffleIconSize)
            } action: { notBuilt("Shuffle (playlist is empty)") }
            .accessibilityLabel(PlaylistStrings.shuffle)
            .offset(x: E.shuffleX, y: E.circleTop)

            Button { notBuilt("Play (playlist is empty)") } label: {
                HStack(spacing: E.playGap) {
                    MyPlaylistShapes.PlayTriangle()
                        .fill(C.playTriangle)
                        .overlay {
                            MyPlaylistShapes.PlayTriangle()
                                .stroke(C.playTriangle, style: StrokeStyle(lineWidth: E.playIconStroke * E.playIconSize / 24,
                                                                          lineJoin: .round))
                        }
                        .frame(width: E.playIconSize, height: E.playIconSize)
                    Text(PlaylistStrings.play)
                        .font(.system(size: E.playTextSize, weight: .bold))
                        .foregroundStyle(C.pillInk)
                }
                .frame(width: E.playWidth, height: E.playHeight)
                .background(C.pillFill, in: .rect(cornerRadius: E.playRadius))
                .contentShape(.rect(cornerRadius: E.playRadius))
            }
            .buttonStyle(.plain)
            .offset(x: E.playX, y: E.playTop)

            glassCircle {
                MyPlaylistShapes.DownloadPlain()
                    .stroke(C.text, style: StrokeStyle(lineWidth: E.downloadStroke * E.downloadIconSize / 24,
                                                      lineCap: .round, lineJoin: .round))
                    .frame(width: E.downloadIconSize, height: E.downloadIconSize)
            } action: { notBuilt("Download") }
            .accessibilityLabel(PlaylistStrings.download)
            .offset(x: E.downloadX, y: E.circleTop)
        }
        .frame(width: H.canvasWidth, height: E.circleTop + V.Glass.size, alignment: .topLeading)
    }

    // MARK: Playlist with songs

    private func filledContent(_ playlist: Playlist) -> some View {
        typealias F = V.Filled
        let currentID = player.nowPlaying?.videoID
        return VStack(alignment: .leading, spacing: 0) {
            // The collage and tint are pinned behind the ScrollView; rows from 495.4 (0.16.1).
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
                ForEach(shownSongs(playlist)) { entry in
                    LikedRow(song: entry.song, isCurrent: entry.videoId == currentID,
                             onPlay: { play(playlist, from: entry.videoId) },
                             onMore: {
                                 findFocused = false
                                 sheets.openSongMenu(entry.song, playlistID: id, context: playlist.name, place: .myPlaylist)
                             })
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            recommendedBlock(playlist)
                .padding(.top, F.recommendedGap)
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
            .offset(x: A.shuffleX, y: F.circleTop)

            Button { playAll(playlist, shuffled: false) } label: {
                HStack(spacing: A.playGap) {
                    Image(PlaylistValues.Icon.play)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: A.playIconSize, height: A.playIconSize)
                    Text(PlaylistStrings.play)
                        .font(.system(size: A.playTextSize, weight: A.playTextWeight))
                }
                .foregroundStyle(PlaylistValues.Colours.playInk)
                .frame(width: A.playWidth, height: A.playHeight)
                .background(PlaylistValues.Colours.playFill, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .offset(x: A.playX, y: F.playTop)

            glassCircle {
                MyPlaylistShapes.DownloadArrow()
                    .stroke(C.text, style: StrokeStyle(lineWidth: F.downloadStroke * A.downloadIconSize / 24,
                                                      lineCap: .round, lineJoin: .round))
                    .frame(width: A.downloadIconSize, height: A.downloadIconSize)
            } action: { notBuilt("Download") }
            .accessibilityLabel(PlaylistStrings.download)
            .offset(x: A.downloadX, y: F.circleTop)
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

    // MARK: Header, back, menu

    private var bottomFade: some View {
        typealias F = V.BottomFade
        let height = dockCollapsed ? F.collapsed : F.expanded
        return LinearGradient(stops: [.init(color: C.fade.opacity(0), location: 0),
                                      .init(color: C.fade.opacity(F.opacity), location: F.solidFromTop),
                                      .init(color: C.fade.opacity(F.opacity), location: 1)],
                              startPoint: .top, endPoint: .bottom)
            .frame(width: H.canvasWidth, height: height)
            .offset(y: H.canvasHeight - height)
            .animation(.easeInOut(duration: 0.3), value: dockCollapsed)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The 120 pt blurred band; empty: the name in a glass pill; with songs: the small title.
    private func headerBand(_ playlist: Playlist, opacity: Double, empty: Bool) -> some View {
        typealias Hd = V.Header
        return ZStack(alignment: .topLeading) {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                C.headerTint
            }
            .frame(width: H.canvasWidth, height: Hd.height)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: Hd.maskSolidTo),
                                       .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            if empty {
                Text(playlist.name)
                    .font(.system(size: V.Empty.namePillTextSize, weight: .bold))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(width: V.Empty.namePillWidth, height: V.Empty.namePillHeight)
                    .glassEffect(.regular, in: .capsule)
                    .offset(x: V.Empty.namePillX, y: V.Glass.y)
            } else {
                Text(playlist.name)
                    .font(.system(size: V.Filled.smallTitleSize, weight: .bold))
                    .lineLimit(1)
                    .padding(.horizontal, 76)
                    .frame(width: H.canvasWidth, height: V.Filled.smallTitleLineHeight)
                    .offset(y: V.Filled.smallTitleTop)
            }
        }
        .frame(width: H.canvasWidth, height: Hd.height, alignment: .topLeading)
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(opacity < 0.5)
    }

    private var backButton: some View {
        glassCircle {
            MyPlaylistShapes.Back()
                .stroke(C.text, style: StrokeStyle(lineWidth: V.Glass.backStroke * V.Glass.backIconSize / 24,
                                                  lineCap: .round, lineJoin: .round))
                .frame(width: V.Glass.backIconSize, height: V.Glass.backIconSize)
        } action: { onBack() }
        .accessibilityLabel(PlaylistStrings.back)
        .offset(x: V.Glass.backX, y: V.Glass.y)
    }

    private var moreButton: some View {
        glassCircle {
            MyPlaylistShapes.Dots()
                .fill(C.text)
                .frame(width: V.Glass.dotsWidth, height: V.Glass.dotsHeight)
        } action: {
            withAnimation(.easeOut(duration: 0.2)) { menuShown.toggle() }
        }
        .accessibilityLabel(PlaylistStrings.more)
        .offset(x: V.Glass.moreX, y: V.Glass.y)
    }

    /// 0.20.0 (approved demo EditMenusDemo, Nikola's Spotify screenshots): Sort, a divider, then
    /// Spotify's order without its own items. Share, Download, Create cover art, Switch to video,
    /// Exclude and Make public are shown but only logged.
    private func menu(_ playlist: Playlist) -> some View {
        PopoverMenu(entries: PageMenuText.popoverEntries(PageMenuLogic.myPlaylist, myPlaylist: true,
                                                         action: { menuChose($0, playlist) },
                                                         inert: { notBuilt("Menu: \(PageMenuText.title($0))") }),
                    onInert: { notBuilt("Menu: \($0)") }, onClose: { closeMenu() })
    }

    private func menuChose(_ item: PageMenuItem, _ playlist: Playlist) {
        findFocused = false
        switch item {
        case .sort:
            sheets.openSort(key: PlaylistSort.storageKey(id.uuidString), options: PlaylistSort.options(hasAddedDates: true))
        case .addToThisPlaylist:
            openAddSheet()
        case .editPlaylist:
            guard !playlist.songs.isEmpty else { return notBuilt("Menu: Edit playlist (playlist is empty)") }
            sheets.openEdit(id)
        case .nameAndDetails:
            sheets.openDetails(id)
        case .deletePlaylist:
            sheets.requestDelete(id)
        case .addToQueue:
            addToQueue(playlist)
        case .addToOtherPlaylist:
            guard !playlist.songs.isEmpty else { return notBuilt("Menu: Add to other playlist (playlist is empty)") }
            sheets.openPicker(sortedSongs(playlist).map(\.song), source: "Playlist menu")
        default:
            // Share of my playlists: no link to share (they live on the phone only).
            notBuilt("Menu: \(PageMenuText.title(item))")
        }
    }

    /// The Add sheet (from "+ Add to this playlist" and the "..." menu's Add).
    private func openAddSheet() {
        findFocused = false
        sheets.openAdd(id)
    }

    private func closeMenu() {
        withAnimation(.easeOut(duration: 0.2)) { menuShown = false }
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
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        metrics.recordQueueEvent("Playlist: \(added ? "added" : "already had") \(song.videoID) from Recommended songs")
        withAnimation(.easeInOut(duration: 0.3)) {
            recommendations.songAdded(song.videoID, to: id)
        }
    }

    private func addToQueue(_ playlist: Playlist) {
        let songs = sortedSongs(playlist).map(\.song)
        guard !songs.isEmpty else {
            notBuilt("Menu: Add to Queue (playlist is empty)")
            return
        }
        player.addToQueue(songs, from: playlist.name)
    }

    private func notBuilt(_ item: String) {
        metrics.recordQueueEvent("Playlist page: \(item): not built yet")
    }
}

/// A "Recommended songs" row: cover, title, artist (E badge), circled "+".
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
                MyPlaylistShapes.CircledPlus()
                    .stroke(C.ring, style: StrokeStyle(lineWidth: R.plusStroke * R.plusSize / R.plusGrid, lineCap: .round))
                    .frame(width: R.plusSize, height: R.plusSize)
                    .frame(width: R.hitSize, height: R.hitSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(MyPlaylistStrings.addSong)
            .offset(x: R.plusX - (R.hitSize - R.plusSize) / 2, y: R.plusTop - (R.hitSize - R.plusSize) / 2)
        }
        .frame(width: HomeValues.canvasWidth, height: R.height, alignment: .topLeading)
    }
}

/// Artist with the E badge (14 x 14, radius 2.5, fill white 62%, "E" 10 bold #1C1C1E, 5 gap).
struct RowSubtitle: View {
    let song: Song
    private typealias R = MyPlaylistValues.Row
    private typealias C = MyPlaylistValues.Colours

    var body: some View {
        HStack(spacing: R.badgeGap) {
            if song.isExplicit {
                Text(SearchStrings.explicitLetter)
                    .font(.system(size: R.badgeLetterSize, weight: .bold))
                    .foregroundStyle(C.badgeInk)
                    .frame(width: R.badgeSize, height: R.badgeSize)
                    .background(C.badgeFill, in: .rect(cornerRadius: R.badgeRadius))
                    .accessibilityLabel(SearchStrings.explicitLabel)
            }
            Text(song.artist)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.system(size: R.subtitleSize))
        .foregroundStyle(C.subtitle)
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
