import SwiftUI
import UIKit

/// The Liked songs page (0.12.0), built 1:1 from `design/Playlist.dc.html` (top),
/// `design/LikedFind.dc.html` (Find shown) and `design/LikedScrolled.dc.html` (scrolled).
/// Pushed from Library. Rows come from the real `LikedSongs` store (newest liked first).
/// Live: back, Shuffle, Play, rows, Find. Inert: download, mood chips, "Add songs", row dots.
struct LikedSongsScreen: View {
    let player: Player
    let likes: LikedSongs
    let metrics: Metrics
    /// Scroll offset changes (old, new), for the dock's collapse rule.
    let onScroll: (CGFloat, CGFloat) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var findShown = false
    @State private var query = ""
    @FocusState private var findFocused: Bool
    @State private var offset: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var keyboardHeight: CGFloat = 0
    @State private var menuShown = false

    private typealias V = PlaylistValues
    private typealias H = HomeValues

    /// How far everything under the Find bar is moved down.
    private var shift: CGFloat { findShown ? V.Find.shift : 0 }
    private var headerShown: Bool { offset >= V.Header.showAfter + shift }

    private var shownSongs: [Song] {
        let all = likes.songs
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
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
                .padding(.bottom, max(V.Content.paddingBottom, keyboardHeight))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition($scrollPosition)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                offset = new
                scrolled(to: new)
                onScroll(old, new)
            }

            HomeBottomFade()
            TopFade()
            scrolledHeader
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
        .foregroundStyle(V.Colours.text)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { logState() }
        .onChange(of: findShown) { _, _ in logState() }
        .onChange(of: findFocused) { _, focused in
            if !focused && query.isEmpty { hideFind() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardHeight = max(0, H.canvasHeight - frame.minY)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
    }

    // MARK: Behaviour

    private func scrolled(to y: CGFloat) {
        if !findShown && y < -V.Find.pullToShow {
            withAnimation(.easeOut(duration: 0.25)) { findShown = true }
        } else if findShown && query.isEmpty && !findFocused && y >= V.Find.top + V.Find.height {
            // The bar has scrolled out of view: remove it and keep the rows where they are.
            findShown = false
            scrollPosition.scrollTo(y: y - V.Find.shift)
        }
    }

    private func hideFind() {
        guard findShown else { return }
        withAnimation(.easeOut(duration: 0.25)) { findShown = false }
    }

    private func logState() {
        metrics.recordQueueEvent("Liked: \(likes.entries.count) songs, find shown: \(findShown ? "yes" : "no")")
    }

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

    // MARK: Top block (title, actions, chips, Add songs)

    private var top: some View {
        let s = shift
        return ZStack(alignment: .topLeading) {
            Color.clear
            if findShown {
                findBar
                    .offset(x: V.Find.x, y: V.Find.top)
                    .transition(.opacity)
            }
            Text(PlaylistStrings.likedTitle)
                .font(.system(size: V.Title.size, weight: V.Title.weight))
                .tracking(V.Title.tracking)
                .lineLimit(1)
                .frame(width: H.canvasWidth, height: V.Title.lineHeight)
                .offset(y: V.Title.top + s)
                .accessibilityAddTraits(.isHeader)
            Text(PlaylistStrings.songCount(likes.entries.count))
                .font(.system(size: V.Title.countSize))
                .foregroundStyle(V.Colours.count)
                .frame(width: H.canvasWidth, height: V.Title.countLineHeight)
                .offset(y: V.Title.countTop + s)
            actions
                .offset(y: s)
            chips
                .offset(y: V.Chips.top + s)
            addSongs
                .offset(y: V.AddSongs.top + s)
        }
        .frame(width: H.canvasWidth, height: V.Rows.top + s, alignment: .topLeading)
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

    /// Mood chips: inert.
    private var chips: some View {
        typealias C = V.Chips
        return ScrollView(.horizontal) {
            HStack(spacing: C.gap) {
                ForEach(PlaylistStrings.moods, id: \.self) { mood in
                    Text(mood)
                        .font(.system(size: C.textSize))
                        .lineLimit(1)
                        .padding(.horizontal, C.paddingH)
                        .frame(height: C.height)
                        .glassEffect(.regular, in: .capsule)
                }
            }
            .padding(.horizontal, C.sidePadding)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .frame(width: H.canvasWidth, height: C.height)
    }

    /// "Add songs": inert.
    private var addSongs: some View {
        typealias A = V.AddSongs
        return HStack(spacing: A.textGap) {
            ZStack {
                V.Colours.addSquare
                PlusShape()
                    .stroke(V.Colours.addPlus, style: StrokeStyle(lineWidth: A.plusStroke, lineCap: .round, lineJoin: .round))
                    .frame(width: A.plusSize, height: A.plusSize)
            }
            .frame(width: A.squareSize, height: A.squareSize)
            Text(PlaylistStrings.addSongs)
                .font(.system(size: A.textSize))
        }
        .padding(.leading, A.paddingLeft)
        .frame(width: H.canvasWidth, height: A.squareSize, alignment: .leading)
    }

    // MARK: Find

    private var findBar: some View {
        typealias F = V.Find
        return HStack(spacing: F.gap) {
            Image(V.Icon.search)
                .renderingMode(.template)
                .resizable()
                .frame(width: F.iconSize, height: F.iconSize)
                .accessibilityHidden(true)
            TextField(PlaylistStrings.findLiked, text: $query,
                      prompt: Text(PlaylistStrings.findLiked).foregroundStyle(V.Colours.text))
                .font(.system(size: F.textSize, weight: F.textWeight))
                .foregroundStyle(V.Colours.text)
                .frame(maxHeight: .infinity)
                .focused($findFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .tint(V.Colours.accent)
        }
        .padding(.horizontal, F.paddingH)
        .frame(width: F.width, height: F.height)
        .glassEffect(.regular, in: .rect(cornerRadius: F.radius))
    }

    // MARK: Rows

    private func rows(_ songs: [Song]) -> some View {
        let currentID = player.nowPlaying?.videoID
        return LazyVStack(alignment: .leading, spacing: V.Rows.gap) {
            ForEach(songs) { song in
                LikedRow(song: song, isCurrent: song.videoID == currentID) { play(song) }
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

    /// Text-only items. Only Add to Queue works; the other three are visible but not built yet.
    private var menu: some View {
        typealias M = QueueValues.Menu
        let items: [(title: String, height: CGFloat, action: () -> Void)] = [
            (QueueStrings.menuShare, M.rowHeight, { notBuilt("Share") }),
            (QueueStrings.menuAddToQueue, M.rowHeight, { addAllToQueue() }),
            (QueueStrings.menuAddToPlaylist, M.rowHeight, { notBuilt("Add to other playlist") }),
            (QueueStrings.menuExclude, M.tallRowHeight, { notBuilt("Exclude playlist from your taste profile") }),
        ]
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                Button {
                    items[i].action()
                    closeMenu()
                } label: {
                    Text(items[i].title)
                        .font(.system(size: M.textSize))
                        .lineSpacing(M.lineHeight - UIFont.systemFont(ofSize: M.textSize).lineHeight)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: items[i].height, alignment: .leading)
                        .padding(.horizontal, M.rowPaddingH)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, M.padding)
        .frame(width: M.width)
        .glassEffect(.regular, in: .rect(cornerRadius: M.radius))
        .overlay {
            RoundedRectangle(cornerRadius: M.radius)
                .strokeBorder(M.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(M.shadowOpacity), radius: M.shadowRadius, y: M.shadowY)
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
        .opacity(headerShown ? 1 : 0)
        .animation(.easeInOut(duration: Hd.fadeDuration), value: headerShown)
        .allowsHitTesting(false)
        .accessibilityHidden(!headerShown)
    }

    private var backButton: some View {
        typealias B = V.Back
        return Button { dismiss() } label: {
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

/// One song row (Playlist.dc.html): cover, title, artist with the E badge, inert dots, hairline.
private struct LikedRow: View {
    let song: Song
    let isCurrent: Bool
    let onPlay: () -> Void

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
                    .foregroundStyle(isCurrent ? C.accent : C.text)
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

/// Plus in a 24 box: (12,3)-(12,21) and (3,12)-(21,12).
private struct PlusShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var p = Path()
        p.move(to: pt(12, 3)); p.addLine(to: pt(12, 21))
        p.move(to: pt(3, 12)); p.addLine(to: pt(21, 12))
        return p
    }
}
