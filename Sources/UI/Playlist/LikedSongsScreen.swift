import SwiftUI
import UIKit

/// The Liked songs page (0.12.0), built 1:1 from `design/Playlist.dc.html` (top),
/// `design/LikedFind.dc.html` (Find shown) and `design/LikedScrolled.dc.html` (scrolled).
/// Pushed from Library. Rows come from the real `LikedSongs` store (newest liked first).
/// 0.16.0 (build 5B): the find bar always rests at 262 as an overlay above the list (`FindBar.swift`),
/// rides up to the header line and collapses there; the mood chips and "Add songs" are gone; rows
/// from 318; the header band fades in from offset 120 over 50 pt (`ScrollCollapse`).
/// 0.16.1 (Nikola, 20 Dec): the find bar is hidden at rest and revealed by pulling down from the
/// top (zone 56 above the page, bar at 115); rows from 262 (the bar's old top). `offset` is the
/// page offset (raw scroll offset - zone).
/// Live: back, Shuffle, Play, rows, Find, "...". Inert: download.
struct LikedSongsScreen: View {
    let player: Player
    let likes: LikedSongs
    let metrics: Metrics
    /// Song menu and playlist picker (0.16.0).
    let sheets: PlaylistSheets
    /// Scroll offset changes (old, new), for the dock's collapse rule.
    let onScroll: (CGFloat, CGFloat) -> Void
    /// Back button (0.17.0: the page lives in `PageNavigation`, not a NavigationStack).
    let onBack: () -> Void
    /// 0.18.1: the bottom fade follows the dock (short when compact), as on my playlists.
    let dockCollapsed: Bool

    @State private var find = FindState()
    @FocusState private var findFocused: Bool
    @State private var offset: CGFloat = 0
    @State private var keyboardHeight: CGFloat = 0
    @State private var menuShown = false
    /// Opens scrolled past the reveal zone (0.16.1).
    @State private var scrollPosition =
        ScrollPosition(point: CGPoint(x: 0, y: CGFloat(ScrollCollapse.Page.likedSongs.revealDistance ?? 0)))
    @State private var gesture = RevealGesture()

    private static let zone = CGFloat(ScrollCollapse.Page.likedSongs.revealDistance ?? 0)
    private typealias V = PlaylistValues
    private typealias H = HomeValues

    private var headerOpacity: Double {
        ScrollCollapse.headerOpacity(page: .likedSongs, offset: Double(offset))
    }

    private var shownSongs: [Song] {
        let all = likes.songs
        let needle = find.trimmedQuery
        guard !needle.isEmpty else { return all }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return all.filter {
            $0.title.range(of: needle, options: options) != nil || $0.artist.range(of: needle, options: options) != nil
        }
    }

    var body: some View {
        let songs = shownSongs
        ZStack(alignment: .topLeading) {
            HomeBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    top
                    rows(songs)
                }
                .padding(.top, Self.zone)
                .padding(.bottom, max(V.Content.paddingBottom, keyboardHeight))
                .frame(maxWidth: .infinity, minHeight: find.minimumContentHeight(reveal: Self.zone, screenHeight: H.canvasHeight),
                       alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition($scrollPosition)
            .scrollTargetBehavior(RevealSnap(reveal: Self.zone, gesture: gesture))
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                offset = new - Self.zone
                onScroll(old - Self.zone, new - Self.zone)
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { gesture.start = Double(offset) }
            }

            DockFade(collapsed: dockCollapsed)
            TopFade()
            scrolledHeader
            // Above the header band: it sits at 115, just under the band's line (0.16.1).
            FindField(placeholder: PlaylistStrings.findLiked, query: $find.query, focused: $findFocused,
                      onMeasure: { find.measuredY = $0 })
                .modifier(CollapsingFindBar(reveal: Self.zone, offset: offset, pinBlend: find.pinBlend))
            backButton
            moreButton
            if menuShown {
                // Any tap outside the popover closes it.
                Color.clear
                    .frame(width: H.canvasWidth, height: H.canvasHeight)
                    .contentShape(.rect)
                    .onTapGesture { closeMenu() }
                menu
                    .offset(x: QueueValues.Menu.x, y: QueueValues.Menu.y)
                    .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
        .modifier(FindPinning(screen: "Liked", focused: findFocused, offset: offset, state: $find, metrics: metrics))
        .foregroundStyle(V.Colours.text)
        .onAppear { metrics.recordQueueEvent("Liked: \(likes.entries.count) songs") }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardHeight = max(0, H.canvasHeight - frame.minY)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
    }

    // MARK: Behaviour

    /// Row tap (0.13.0): the queue is the whole Liked songs list in its order (also while Find
    /// filters the rows), starting at the tapped song; no autoplay. Shuffle keeps its setting.
    private func play(_ song: Song) {
        findFocused = false
        let songs = likes.songs
        guard let index = songs.firstIndex(where: { $0.videoID == song.videoID }) else { return }
        player.playList(songs, startAt: index, context: QueueContext.likedSongs)
    }

    /// Play: the whole list in order from the first song, shuffle off.
    /// Shuffle: shuffle on, starting at a random song of the whole list.
    private func playAll(shuffled: Bool) {
        let songs = likes.songs
        guard !songs.isEmpty else { return }
        findFocused = false
        let start = shuffled ? Int.random(in: songs.indices) : 0
        player.playList(songs, startAt: start, context: QueueContext.likedSongs, shuffle: shuffled)
    }

    // MARK: Top block (title, count, actions; rows from 262)

    private var top: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            Text(PlaylistStrings.likedTitle)
                .font(.system(size: V.Title.size, weight: V.Title.weight))
                .tracking(V.Title.tracking)
                .lineLimit(1)
                .frame(width: H.canvasWidth, height: V.Title.lineHeight)
                .offset(y: V.Title.top)
                .accessibilityAddTraits(.isHeader)
            Text(PlaylistStrings.songCount(likes.entries.count))
                .font(.system(size: V.Title.countSize))
                .foregroundStyle(V.Colours.count)
                .frame(width: H.canvasWidth, height: V.Title.countLineHeight)
                .offset(y: V.Title.countTop)
            actions
        }
        .frame(width: H.canvasWidth, height: V.Rows.top, alignment: .topLeading)
    }

    private var actions: some View {
        typealias A = V.Actions
        return ZStack(alignment: .topLeading) {
            Color.clear
            Button { playAll(shuffled: true) } label: {
                Image(V.Icon.shuffle)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: A.shuffleIconWidth, height: A.shuffleIconHeight)
                    .frame(width: A.circleSize, height: A.circleSize)
                    .glassEffect(.regular, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PlaylistStrings.shuffle)
            .offset(x: A.shuffleX, y: A.circleTop)

            Button { playAll(shuffled: false) } label: {
                HStack(spacing: A.playGap) {
                    Image(V.Icon.play)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: A.playIconSize, height: A.playIconSize)
                    Text(PlaylistStrings.play)
                        .font(.system(size: A.playTextSize, weight: A.playTextWeight))
                }
                .foregroundStyle(V.Colours.playInk)
                .frame(width: A.playWidth, height: A.playHeight)
                .background(V.Colours.playFill, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .offset(x: A.playX, y: A.top)

            // Download: drawn only; tapping does nothing yet (Nikola).
            DownloadArrow()
                .stroke(V.Colours.text, style: StrokeStyle(lineWidth: A.downloadStroke, lineCap: .round, lineJoin: .round))
                .frame(width: A.downloadIconSize, height: A.downloadIconSize)
                .frame(width: A.circleSize, height: A.circleSize)
                .glassEffect(.regular, in: .circle)
                .accessibilityElement()
                .accessibilityLabel(PlaylistStrings.download)
                .offset(x: A.downloadX, y: A.circleTop)
        }
        .frame(width: H.canvasWidth, height: A.circleTop + A.circleSize, alignment: .topLeading)
    }

    // MARK: Rows

    private func rows(_ songs: [Song]) -> some View {
        let currentID = player.nowPlaying?.videoID
        return LazyVStack(alignment: .leading, spacing: V.Rows.gap) {
            ForEach(songs) { song in
                LikedRow(song: song, isCurrent: song.videoID == currentID, onPlay: { play(song) },
                         onMore: {
                             findFocused = false
                             sheets.openSongMenu(song, playlistID: nil, context: QueueContext.likedSongs)
                         })
            }
        }
    }

    // MARK: "..." menu (0.14.0, PlaylistMenu board)

    /// Glass circle 44 at (342, 62), pinned like the back button (stays put when scrolled).
    private var moreButton: some View {
        typealias M = QueueValues.Menu
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { menuShown.toggle() }
        } label: {
            Image(NowPlayingValues.Icon.more)
                .renderingMode(.template)
                .resizable()
                .frame(width: M.iconSize, height: M.iconSize)
                .foregroundStyle(V.Colours.text)
                .frame(width: M.buttonSize, height: M.buttonSize)
                .glassEffect(.regular, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PlaylistStrings.more)
        .offset(x: M.buttonX, y: M.buttonY)
    }

    /// Text-only items (unchanged list). Add to Queue works; "Add to other playlist" opens the
    /// playlist picker for the whole liked list (0.16.0); the others are visible but inert.
    private var menu: some View {
        PopoverMenu(entries: [
            .item(title: QueueStrings.menuShare, action: nil),
            .item(title: QueueStrings.menuAddToQueue, action: { addAllToQueue() }),
            .item(title: QueueStrings.menuAddToPlaylist, action: {
                findFocused = false
                sheets.openPicker(likes.songs, source: "Liked songs menu")
            }),
            .item(title: QueueStrings.menuExclude, tall: true, action: nil),
        ], onInert: { notBuilt($0) }, onClose: { closeMenu() })
    }

    private func closeMenu() {
        withAnimation(.easeOut(duration: 0.2)) { menuShown = false }
    }

    /// All liked songs, in the list's order, play right after the current song (userAdded).
    private func addAllToQueue() {
        player.addToQueue(likes.songs, from: QueueContext.likedSongs)
    }

    private func notBuilt(_ item: String) {
        metrics.recordQueueEvent("Liked songs menu: \(item): not built yet")
    }

    // MARK: Pinned header and back button

    /// LikedScrolled: blurred band (120, fading out from 72%) with the small title.
    private var scrolledHeader: some View {
        typealias Hd = V.Header
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThinMaterial)
            V.Colours.headerTint
            Text(PlaylistStrings.likedTitle)
                .font(.system(size: Hd.titleSize, weight: Hd.titleWeight))
                .lineLimit(1)
                .frame(width: H.canvasWidth, height: Hd.titleLineHeight)
                .offset(y: Hd.titleTop)
        }
        .frame(width: H.canvasWidth, height: Hd.height)
        .mask {
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: Hd.maskSolidTo),
                                   .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .opacity(headerOpacity)
        .allowsHitTesting(false)
        .accessibilityHidden(headerOpacity < 0.5)
    }

    private var backButton: some View {
        typealias B = V.Back
        return Button { onBack() } label: {
            BackChevron()
                .stroke(V.Colours.text, style: StrokeStyle(lineWidth: B.chevronStroke, lineCap: .round, lineJoin: .round))
                .frame(width: B.chevronWidth, height: B.chevronHeight)
                .frame(width: B.size, height: B.size)
                .glassEffect(.regular, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PlaylistStrings.back)
        .offset(x: B.x, y: B.y)
    }
}

/// One song row (Playlist.dc.html): cover, title, artist with the E badge, dots, hairline.
/// 0.16.0: the dots open the song menu (`onMore`; 44 pt touch area centred on them).
struct LikedRow: View {
    let song: Song
    let isCurrent: Bool
    let onPlay: () -> Void
    var onMore: (() -> Void)? = nil

    private typealias R = PlaylistValues.Rows
    private typealias C = PlaylistValues.Colours

    var body: some View {
        Button(action: onPlay) {
            ZStack(alignment: .topLeading) {
                Color.clear
                CoverArt(url: song.artworkURL, size: R.coverSize)
                    .clipShape(.rect(cornerRadius: R.coverRadius))
                    .offset(x: R.paddingLeft)
                Text(song.title)
                    .font(.system(size: R.titleSize))
                    .foregroundStyle(isCurrent ? AppAccent.color : C.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: R.textWidth, height: R.titleLineHeight, alignment: .leading)
                    .offset(x: R.textX, y: R.titleTop)
                subtitle
                    .frame(width: R.textWidth, height: R.subtitleLineHeight, alignment: .leading)
                    .clipped()
                    .offset(x: R.textX, y: R.subtitleTop)
                Image(PlaylistValues.Icon.more)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: R.dotsWidth, height: R.dotsHeight)
                    .foregroundStyle(C.dots)
                    .offset(x: R.dotsX, y: R.dotsY)
                    .accessibilityHidden(true)
                C.separator
                    .frame(width: R.separatorWidth, height: R.separatorHeight)
                    .offset(x: R.separatorX, y: R.separatorY)
                    .accessibilityHidden(true)
            }
            .frame(width: HomeValues.canvasWidth, height: R.height, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .overlay(alignment: .topLeading) {
            if let onMore {
                Button(action: onMore) {
                    Color.clear
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PlaylistStrings.more)
                .offset(x: R.dotsX + R.dotsWidth / 2 - 22, y: R.height / 2 - 22)
            }
        }
    }

    private var subtitle: some View {
        typealias B = SearchValues.ExplicitBadge
        return HStack(spacing: 0) {
            if song.isExplicit {
                Text(SearchStrings.explicitLetter)
                    .font(.system(size: B.letterSize, weight: B.letterWeight))
                    .foregroundStyle(HomeValues.Colours.screenBase)
                    .frame(width: B.size, height: B.size)
                    .background(HomeValues.Colours.textMain.opacity(B.fillOpacity), in: .rect(cornerRadius: B.radius))
                    .offset(y: -B.raise)
                    .padding(.trailing, B.marginRight)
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

/// Back chevron, drawn inside its 12 x 20 box (stroke kept inside the box).
private struct BackChevron: Shape {
    func path(in rect: CGRect) -> Path {
        let i = PlaylistValues.Back.chevronStroke / 2
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX - i, y: rect.minY + i))
        p.addLine(to: CGPoint(x: rect.minX + i, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX - i, y: rect.maxY - i))
        return p
    }
}

/// Download arrow in a 24 box: line (12,4)-(12,19), head 6,13 -> 12,19 -> 18,13.
private struct DownloadArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var p = Path()
        p.move(to: pt(12, 4)); p.addLine(to: pt(12, 19))
        p.move(to: pt(6, 13)); p.addLine(to: pt(12, 19)); p.addLine(to: pt(18, 13))
        return p
    }
}
