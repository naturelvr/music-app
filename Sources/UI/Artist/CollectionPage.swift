import SwiftUI
import UIKit

/// 0.19.0 (Phase 5 build 3, approved demo `design/phase5/SearchDemo.html`, from Nikola's videos):
/// the album / single page and the YouTube playlist page. The cover runs across the full width from
/// the top (402 x 402) and fades into the cover's colour; title, line 2 (artist or owner), meta;
/// shuffle and + glass circles, the white Play pill; the songs (albums without covers, playlists
/// with); "N songs • X min".
/// Scroll: the cover moves up at half speed and fades out by 330; the top band fills before the
/// title reaches it, then the small title appears; pulling down stretches the cover from the top.
/// Playlists: pulling down from the top reveals the find bar (as on my playlists: zone 134, bar at
/// 115).
struct CollectionPage: View {
    let title: String
    let line2: String
    /// Line 2 opens a page (album: the artist).
    var onLine2: (() -> Void)? = nil
    let meta: String
    let artworkURL: String?
    let songs: [Song]
    /// Playlists: 48 covers on the rows, the find bar.
    let isPlaylist: Bool
    let isSaved: Bool
    /// Queue context name.
    let context: String
    let services: PageServices
    let onToggleSave: () -> Void
    /// The toast's text (owned by the screen, which knows what was saved).
    let toastText: String?
    /// 0.20.0: the song card's items for this page.
    var songPlace: SongMenuPlace = .other
    /// 0.20.0: the "..." opens this popover (YouTube playlists) ...
    var popover: [MenuEntry]? = nil
    /// ... or calls this (albums: the bottom sheet).
    var onMore: (() -> Void)? = nil

    @State private var menuShown = false

    @State private var offset: CGFloat = 0
    @State private var tint: Color?
    @State private var find = FindState()
    @FocusState private var findFocused: Bool
    @State private var keyboardHeight: CGFloat = 0
    @State private var scrollPosition: ScrollPosition
    @State private var gesture = RevealGesture()

    private typealias V = CollectionValues
    private typealias A = ArtistValues
    private typealias H = HomeValues
    private typealias P = PlaylistValues

    init(title: String, line2: String, onLine2: (() -> Void)? = nil, meta: String, artworkURL: String?, songs: [Song],
         isPlaylist: Bool, isSaved: Bool, context: String, services: PageServices, onToggleSave: @escaping () -> Void,
         toastText: String?, songPlace: SongMenuPlace = .other, popover: [MenuEntry]? = nil,
         onMore: (() -> Void)? = nil) {
        self.title = title
        self.line2 = line2
        self.onLine2 = onLine2
        self.meta = meta
        self.artworkURL = artworkURL
        self.songs = songs
        self.isPlaylist = isPlaylist
        self.isSaved = isSaved
        self.context = context
        self.services = services
        self.onToggleSave = onToggleSave
        self.toastText = toastText
        self.songPlace = songPlace
        self.popover = popover
        self.onMore = onMore
        // Playlists open scrolled past the reveal zone (as my playlists, 0.16.1).
        _scrollPosition = State(initialValue: ScrollPosition(point: CGPoint(x: 0, y: isPlaylist ? V.revealZone : 0)))
    }

    private var zone: CGFloat { isPlaylist ? V.revealZone : 0 }

    /// Cover colour at 32% over the page colour (demo `mix(col, .32)`).
    private var pageColour: Color {
        guard let tint else { return A.Colours.screen }
        return Color(uiColor: UIColor(A.Colours.screen).blended(with: UIColor(tint), fraction: V.tintFraction))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            pageColour
            ScrollView {
                content
                    .padding(.top, zone)
                    .padding(.bottom, max(P.Content.paddingBottom, keyboardHeight))
                    .frame(maxWidth: .infinity,
                           minHeight: isPlaylist ? find.minimumContentHeight(reveal: zone, screenHeight: H.canvasHeight) : 0,
                           alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition($scrollPosition)
            .scrollTargetBehavior(RevealSnap(reveal: zone, gesture: gesture))
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                offset = new - zone
                services.onScroll(old - zone, new - zone)
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { gesture.start = Double(offset) }
            }

            DockFade(collapsed: services.dockCollapsed)
            band
            if isPlaylist {
                FindField(placeholder: MyPlaylistStrings.findInPlaylist, query: $find.query, focused: $findFocused,
                          onMeasure: { find.measuredY = $0 })
                    .modifier(CollapsingFindBar(reveal: zone, offset: offset, pinBlend: find.pinBlend))
            }
            PageBackButton(action: services.back)
            PageMoreButton {
                findFocused = false
                if popover != nil {
                    withAnimation(.easeOut(duration: 0.2)) { menuShown.toggle() }
                } else {
                    onMore?()
                }
            }
            if menuShown, let popover {
                Color.clear
                    .frame(width: H.canvasWidth, height: H.canvasHeight)
                    .contentShape(.rect)
                    .onTapGesture { closeMenu() }
                PopoverMenu(entries: popover,
                            onInert: { services.metrics.recordQueueEvent("Playlist menu: \($0): not built yet") },
                            onClose: { closeMenu() })
                    .offset(x: QueueValues.Menu.x, y: QueueValues.Menu.y)
                    .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
            }
            PageToast(text: toastText)
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
        .modifier(FindPinning(screen: isPlaylist ? "YouTube playlist" : "Album", focused: findFocused, offset: offset,
                              state: $find, metrics: services.metrics))
        .foregroundStyle(A.Colours.text)
        .task(id: artworkURL) { await loadTint() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard isPlaylist, let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardHeight = max(0, H.canvasHeight - frame.minY)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
    }

    private func closeMenu() {
        withAnimation(.easeOut(duration: 0.2)) { menuShown = false }
    }

    /// The cover's main colour (Now Playing's extractor).
    private func loadTint() async {
        guard let string = artworkURL, let url = URL(string: string),
              let image = await ArtworkLoader.shared.image(for: url, pixels: 120) else { return }
        let analysis = await Task.detached(priority: .userInitiated) { CoverColourExtractor.analyse(image) }.value
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.3)) { tint = analysis.palette.c1.color }
    }

    // MARK: Page

    /// Rows shown: all, or (find bar) those whose title or artist contains the query, case and
    /// accent insensitive, as on my playlists.
    private var shownSongs: [CollectionEntry] {
        let all = songs.enumerated().map { CollectionEntry(index: $0.offset, song: $0.element) }
        let needle = find.trimmedQuery
        guard isPlaylist, !needle.isEmpty else { return all }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return all.filter {
            $0.song.title.range(of: needle, options: options) != nil
                || $0.song.artist.range(of: needle, options: options) != nil
        }
    }

    private var content: some View {
        let currentID = services.player.nowPlaying?.videoID
        let seconds = ArtistLogic.totalSeconds(songs.map(\.duration))
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.clear
                hero
                centred(Text(title).font(.system(size: V.titleSize, weight: .bold)), top: V.titleTop,
                        height: V.titleLineHeight)
                    .accessibilityAddTraits(.isHeader)
                line2View
                centred(Text(meta).font(.system(size: V.metaSize)).foregroundStyle(A.Colours.text.opacity(V.metaOpacity)),
                        top: V.metaTop, height: V.metaLineHeight)
                actions
            }
            .frame(width: H.canvasWidth, height: V.rowsTop, alignment: .topLeading)
            VStack(spacing: 0) {
                ForEach(shownSongs) { entry in
                    CollectionRow(song: entry.song, showsCover: isPlaylist, isCurrent: entry.song.videoID == currentID,
                                  isLiked: services.likes.isLiked(entry.song.videoID),
                                  onPlay: {
                                      findFocused = false
                                      services.player.playList(songs, startAt: entry.index, context: context)
                                  },
                                  onMore: {
                                      findFocused = false
                                      services.sheets.openSongMenu(entry.song, playlistID: nil, context: context,
                                                                   place: songPlace)
                                  })
                }
            }
            Text(ArtistStrings.songsAndLengthDot(songs.count, seconds: seconds))
                .font(.system(size: V.footerSize))
                .foregroundStyle(A.Colours.text.opacity(V.footerOpacity))
                .padding(.leading, V.sidePadding)
                .padding(.top, V.footerTop)
        }
        .frame(width: H.canvasWidth, alignment: .leading)
    }

    /// The cover 402 x 402 at the page's top with a shade into the page colour at its bottom.
    /// Scroll: half speed up, fading out by 330. Pull: pinned to the screen's top, stretched.
    private var hero: some View {
        let pull = offset < 0
        return ZStack(alignment: .bottom) {
            CoverArt(url: artworkURL.flatMap(URL.init(string:)), size: V.heroSize)
            LinearGradient(colors: [pageColour.opacity(0), pageColour], startPoint: .top,
                           endPoint: UnitPoint(x: 0.5, y: V.shadeSolidAt))
                .frame(width: V.heroSize, height: V.shadeHeight)
                .offset(y: 1)
        }
        .frame(width: V.heroSize, height: V.heroSize)
        .scaleEffect(pull ? 1 - offset / V.heroSize : 1, anchor: .top)
        .offset(y: pull ? offset : offset * V.heroSpeed)
        .opacity(pull ? 1 : 1 - min(max(offset / V.heroFadeEnd, 0), 1))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func centred(_ text: Text, top: CGFloat, height: CGFloat) -> some View {
        text
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, V.textInset)
            .frame(width: H.canvasWidth, height: height)
            .offset(y: top)
    }

    @ViewBuilder
    private var line2View: some View {
        let label = centred(Text(line2).font(.system(size: V.line2Size)).foregroundStyle(A.Colours.text.opacity(V.line2Opacity)),
                            top: V.line2Top, height: V.line2LineHeight)
        if let onLine2 {
            Button(action: onLine2) { label.contentShape(.rect) }
                .buttonStyle(.plain)
        } else {
            label
        }
    }

    private var actions: some View {
        typealias Ac = P.Actions
        return ZStack(alignment: .topLeading) {
            Button {
                guard !songs.isEmpty else { return }
                services.player.playList(songs, startAt: Int.random(in: songs.indices), context: context, shuffle: true)
            } label: {
                Image(P.Icon.shuffle)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: Ac.shuffleIconWidth, height: Ac.shuffleIconHeight)
                    .frame(width: V.circleSize, height: V.circleSize)
                    .glassEffect(.regular, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PlaylistStrings.shuffle)
            .offset(x: V.shuffleX, y: V.buttonsTop)

            Button(action: onToggleSave) {
                Group {
                    if isSaved {
                        AccentCheck(size: V.circleSize)
                    } else {
                        PlusCircle()
                            .stroke(A.Colours.text, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                            .frame(width: V.plusSize, height: V.plusSize)
                            .frame(width: V.circleSize, height: V.circleSize)
                            .glassEffect(.regular, in: .circle)
                    }
                }
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSaved ? ArtistStrings.removedFromLibrary : ArtistStrings.addToLibrary)
            .offset(x: V.saveX, y: V.buttonsTop)

            Button {
                guard !songs.isEmpty else { return }
                services.player.playList(songs, startAt: 0, context: context, shuffle: false)
            } label: {
                HStack(spacing: Ac.playGap) {
                    Image(P.Icon.play)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: Ac.playIconSize, height: Ac.playIconSize)
                    Text(PlaylistStrings.play)
                        .font(.system(size: Ac.playTextSize, weight: Ac.playTextWeight))
                }
                .foregroundStyle(P.Colours.playInk)
                .frame(width: Ac.playWidth, height: Ac.playHeight)
                .background(P.Colours.playFill, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .offset(x: V.playX, y: V.playTop)
        }
    }

    /// The top band: the page colour, solid to 112 and clear at 118; the small title at 73 once
    /// the big one has gone under it.
    private var band: some View {
        let fill = min(max((offset - (V.titleTop - V.bandLead)) / V.bandFade, 0), 1)
        let small = min(max((offset - (V.titleTop - V.smallTitleLead)) / V.smallTitleFade, 0), 1)
        return ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: pageColour, location: 0),
                                   .init(color: pageColour, location: V.bandSolidTo / V.bandHeight),
                                   .init(color: pageColour.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            Text(title)
                .font(.system(size: P.Header.titleSize, weight: P.Header.titleWeight))
                .lineLimit(1)
                .padding(.horizontal, V.bandTitleInset)
                .frame(width: H.canvasWidth, height: P.Header.titleLineHeight)
                .offset(y: P.Header.titleTop)
                .opacity(small)
        }
        .frame(width: H.canvasWidth, height: V.bandHeight)
        .opacity(fill)
        .allowsHitTesting(false)
        .accessibilityHidden(small < 0.5)
    }
}

/// A row and its place in the full list (a playlist can hold the same song twice).
private struct CollectionEntry: Identifiable {
    let index: Int
    let song: Song
    var id: Int { index }
}

/// A song row of the album / playlist page (64 pitch): playlists show the 48 cover (title at 76),
/// albums don't (title at 16); title 16, subtitle 13.5 with the E badge; the liked check at 313,
/// the dots at 348-392; a hairline inset 16.
private struct CollectionRow: View {
    let song: Song
    let showsCover: Bool
    let isCurrent: Bool
    let isLiked: Bool
    let onPlay: () -> Void
    let onMore: () -> Void

    private typealias R = CollectionValues.Row
    private typealias A = ArtistValues
    private typealias P = PlaylistValues
    private typealias H = HomeValues

    var body: some View {
        let textX = showsCover ? R.textXWithCover : R.textX
        return ZStack(alignment: .topLeading) {
            Button(action: onPlay) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    if showsCover {
                        CoverArt(url: song.artworkURL, size: R.coverSize)
                            .clipShape(.rect(cornerRadius: P.Rows.coverRadius))
                            .offset(x: R.coverX, y: R.coverTop)
                    }
                    Text(song.title)
                        .font(.system(size: R.titleSize))
                        .foregroundStyle(isCurrent ? AppAccent.color : A.Colours.text)
                        .lineLimit(1)
                        .frame(width: R.textRight - textX, height: R.titleLineHeight, alignment: .leading)
                        .offset(x: textX, y: R.titleTop)
                    HStack(spacing: R.badgeGap) {
                        if song.isExplicit { ExplicitBadge() }
                        Text(song.artist).lineLimit(1)
                    }
                    .font(.system(size: R.subtitleSize))
                    .foregroundStyle(A.Colours.text.opacity(R.subtitleOpacity))
                    .frame(width: R.textRight - textX, height: R.subtitleLineHeight, alignment: .leading)
                    .offset(x: textX, y: R.subtitleTop)
                    if isLiked {
                        AccentCheck(size: R.checkSize)
                            .offset(x: R.checkX, y: R.checkTop)
                            .accessibilityLabel(PlaylistStrings.likedTitle)
                    }
                }
                .frame(width: H.canvasWidth, height: R.pitch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button(action: onMore) {
                Image(P.Icon.more)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: P.Rows.dotsWidth, height: P.Rows.dotsHeight)
                    .foregroundStyle(P.Colours.dots)
                    .frame(width: R.dotsSize, height: R.dotsSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PlaylistStrings.more)
            .offset(x: R.dotsX, y: R.dotsTop)

            A.Colours.text.opacity(R.lineOpacity)
                .frame(width: H.canvasWidth - 2 * R.lineInset, height: R.lineHeight)
                .offset(x: R.lineInset, y: R.pitch - R.lineHeight)
        }
        .frame(width: H.canvasWidth, height: R.pitch, alignment: .topLeading)
    }
}

/// The page's numbers (demo `collectionPage`, 402 x 874).
enum CollectionValues {
    static let heroSize: CGFloat = 402
    static let shadeHeight: CGFloat = 260
    /// The shade is the page colour from 78% of its height.
    static let shadeSolidAt: CGFloat = 0.78
    /// Scrolling: the cover moves up at half the page's speed, fading out by 330.
    static let heroSpeed: CGFloat = 0.5
    static let heroFadeEnd: CGFloat = 330
    /// Page colour = the cover colour at 32% over the page's dark colour.
    static let tintFraction: CGFloat = 0.32

    static let textInset: CGFloat = 24
    static let titleTop: CGFloat = 343
    static let titleSize: CGFloat = 22
    static let titleLineHeight: CGFloat = 27
    static let line2Top: CGFloat = 343 + 29
    static let line2Size: CGFloat = 15
    static let line2LineHeight: CGFloat = 19
    static let line2Opacity: Double = 0.72
    static let metaTop: CGFloat = 343 + 51
    static let metaSize: CGFloat = 12
    static let metaLineHeight: CGFloat = 15
    static let metaOpacity: Double = 0.48

    static let buttonsTop: CGFloat = 432
    static let circleSize: CGFloat = 42
    static let plusSize: CGFloat = 22
    static let shuffleX: CGFloat = 24
    static let saveX: CGFloat = 82
    static let playX: CGFloat = 234
    static let playTop: CGFloat = 429

    static let rowsTop: CGFloat = 497
    static let sidePadding: CGFloat = 16
    static let footerTop: CGFloat = 18
    static let footerSize: CGFloat = 13
    static let footerOpacity: Double = 0.55

    /// Band: fills over 40 pt from 150 above the title; the small title over 30 pt from 60 above.
    static let bandHeight: CGFloat = 118
    static let bandSolidTo: CGFloat = 112
    static let bandLead: CGFloat = 150
    static let bandFade: CGFloat = 40
    static let smallTitleLead: CGFloat = 60
    static let smallTitleFade: CGFloat = 30
    static let bandTitleInset: CGFloat = 70

    /// Playlists: the find bar's reveal zone (my playlists' `playlistWithSongs`).
    static let revealZone: CGFloat = CGFloat(ScrollCollapse.Page.playlistWithSongs.revealDistance ?? 134)

    enum Row {
        static let pitch: CGFloat = 64
        static let coverX: CGFloat = 16
        static let coverTop: CGFloat = 8
        static let coverSize: CGFloat = 48
        static let textX: CGFloat = 16
        static let textXWithCover: CGFloat = 76
        /// Text ends 100 from the right edge.
        static let textRight: CGFloat = 302
        static let titleTop: CGFloat = 13
        static let titleSize: CGFloat = 16
        static let titleLineHeight: CGFloat = 19
        static let subtitleTop: CGFloat = 35
        static let subtitleSize: CGFloat = 13.5
        static let subtitleLineHeight: CGFloat = 16
        static let subtitleOpacity: Double = 0.62
        static let badgeGap: CGFloat = 6
        static let checkX: CGFloat = 313
        static let checkTop: CGFloat = 23
        static let checkSize: CGFloat = 18
        static let dotsX: CGFloat = 348
        static let dotsTop: CGFloat = 10
        static let dotsSize: CGFloat = 44
        static let lineInset: CGFloat = 16
        static let lineHeight: CGFloat = 0.5
        static let lineOpacity: Double = 0.10
    }
}

private extension UIColor {
    /// This colour with `other` laid over it at `fraction` (sRGB).
    func blended(with other: UIColor, fraction: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let f = fraction
        return UIColor(red: r1 + (r2 - r1) * f, green: g1 + (g2 - g1) * f, blue: b1 + (b2 - b1) * f, alpha: 1)
    }
}
