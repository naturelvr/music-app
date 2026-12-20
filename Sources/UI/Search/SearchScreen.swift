import SwiftUI
import UIKit

/// The Search tab, built 1:1 from `design/Search.dc.html` (results) and `design/Search2.dc.html` /
/// `design/Search-opening.png` (recent searches). The glass field is pinned at y 70; the list
/// scrolls underneath it. Empty field: the songs played from Search (`RecentSearches`), or nothing.
/// Search itself is the phase 1 `SearchModel` (debounce, cancel, cache), unchanged.
struct SearchScreen: View {
    let player: Player
    let search: SearchModel
    let likes: LikedSongs
    let recents: RecentSearches
    /// Debug log: the field's y whenever its frame changes.
    let metrics: Metrics
    /// True while the Search tab is the one shown. Opening it does not focus the field; leaving it
    /// closes the keyboard and clears the text (Nikola, after b27).
    let isActive: Bool
    /// Changes when the Search tab is tapped again while selected: the field takes focus.
    let focusRequest: Int
    /// Song menu (0.16.0).
    let sheets: PlaylistSheets
    let onScroll: (CGFloat, CGFloat) -> Void
    /// 0.18.0: the artist row above the results opens the artist page.
    var onOpenArtist: (BrowseArtist) -> Void = { _ in }

    @FocusState private var fieldFocused: Bool
    @State private var keyboardHeight: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var fieldY: CGFloat = 0
    /// Debug line values (b30): the page's frame and bottom safe-area inset, the list geometry,
    /// and the events since the previous line, in order.
    @State private var pageFrame: CGRect = .zero
    @State private var safeBottom: CGFloat = 0
    @State private var listGeometry = ListGeometry()
    @State private var pendingEvents: [String] = []
    @State private var logScheduled = false

    private typealias V = SearchValues
    private typealias H = HomeValues

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content
                }
                .padding(.top, V.Content.paddingTop)
                // With the keyboard up the last rows must still scroll clear of it.
                .padding(.bottom, max(V.Content.paddingBottom, keyboardHeight))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition($scrollPosition)
            // Content that fits on screen does not scroll or bounce (empty list: nothing moves).
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                onScroll(old, new)
            }
            .onScrollGeometryChange(for: ListGeometry.self) {
                ListGeometry(offset: $0.contentOffset.y + $0.contentInsets.top, height: $0.containerSize.height)
            } action: { old, new in
                listGeometry = new
                if old.offset != new.offset { note("scroll offset change") }
            }

            field
                // Measured inside the offset, so the y is the field's real top on screen.
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { y in
                    fieldY = y
                    logFieldY()
                }
                .offset(y: V.Field.y)
                .ignoresSafeArea(.keyboard)

            HomeBottomFade()
            TopFade()
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .onGeometryChange(for: PageGeometry.self) {
            PageGeometry(frame: $0.frame(in: .global), safeBottom: $0.safeAreaInsets.bottom)
        } action: { page in
            pageFrame = page.frame
            safeBottom = page.safeBottom
        }
        // Anchored top-left in a full-screen frame, never centred; keyboard ignored at this level too.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
        .foregroundStyle(H.Colours.textMain)
        .onChange(of: fieldFocused) { _, focused in note(focused ? "focus on" : "focus off") }
        .onChange(of: isActive) { _, active in
            guard !active else { return }
            fieldFocused = false
            search.query = ""
            scrollPosition.scrollTo(edge: .top)
        }
        // Debug: one line per keyboard open/close too, so both states are logged even when the
        // field does not move.
        .onChange(of: keyboardHeight > 0) { _, _ in logFieldY() }
        .onChange(of: focusRequest) { _, _ in
            if isActive { fieldFocused = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardHeight = max(0, H.canvasHeight - frame.minY)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            note("keyboard will-show")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            note("keyboard will-hide")
            keyboardHeight = 0
        }
    }

    // MARK: Debug line

    private func note(_ event: String) {
        // A scroll fires many times in a row; one entry per run is enough.
        if event == pendingEvents.last { return }
        pendingEvents.append(event)
    }

    /// Written one main-loop turn later, so every geometry callback of the same layout pass has
    /// already updated the values on the line.
    private func logFieldY() {
        guard !logScheduled else { return }
        logScheduled = true
        Task { @MainActor in
            await Task.yield()
            logScheduled = false
            let keyboard = keyboardHeight > 0 ? "open" : "closed"
            let host = LayoutProbe.hostFrame
            let events = pendingEvents.isEmpty ? "none" : pendingEvents.joined(separator: ", ")
            pendingEvents = []
            metrics.recordQueueEvent(String(
                format: "Search field y = %.1f, keyboard = %@ | page y %.1f h %.1f | list offset %.1f h %.1f | safe bottom %.1f | keyboard h %.1f | host y %.1f h %.1f | window h %.1f | events: %@",
                fieldY, keyboard, pageFrame.minY, pageFrame.height, listGeometry.offset, listGeometry.height,
                safeBottom, keyboardHeight, host.minY, host.height, LayoutProbe.windowHeight, events
            ))
        }
    }

    // MARK: Field

    private var field: some View {
        @Bindable var search = search
        typealias F = V.Field
        return HStack(spacing: F.gap) {
            TextField(SearchStrings.placeholder, text: $search.query,
                      prompt: Text(SearchStrings.placeholder)
                          .foregroundStyle(H.Colours.textMain.opacity(F.placeholderOpacity)))
            .font(.system(size: F.textSize))
            .foregroundStyle(H.Colours.textMain)
            // The text field fills the capsule's height, so a tap anywhere on it focuses.
            .frame(maxHeight: .infinity)
            .focused($fieldFocused)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            .tint(AppAccent.color)

            if !search.query.isEmpty {
                clearButton
            }
        }
        .padding(.horizontal, F.innerPadding)
        .frame(height: F.height)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, F.sideMargin)
        .frame(width: H.canvasWidth, height: F.height)
    }

    /// Clears the text and takes focus away, so the keyboard closes and the recent searches come
    /// back (Nikola, 0.12.0; replaces "X keeps the keyboard open").
    private var clearButton: some View {
        typealias C = V.ClearButton
        return Button {
            search.query = ""
            fieldFocused = false
        } label: {
            ZStack {
                Circle().fill(H.Colours.textMain.opacity(C.fillOpacity))
                Image(V.Icon.clear)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: C.crossSize, height: C.crossSize)
                    .foregroundStyle(H.Colours.screenBase)
            }
            .frame(width: C.size, height: C.size)
            // Bigger touch area without moving the drawn circle.
            .frame(width: C.size, height: V.Field.height)
            .contentShape(Rectangle().inset(by: -(C.hitSize - C.size) / 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SearchStrings.clear)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if search.query.isEmpty {
            if !recents.entries.isEmpty { recentSection }
        } else if case let .failed(message) = search.status {
            messageLine(message, retry: true)
            results
        } else if search.results.isEmpty && search.status == .loaded {
            messageLine(SearchStrings.noResults, retry: false)
        } else {
            results
        }
    }

    private var results: some View {
        LazyVStack(alignment: .leading, spacing: V.Results.gap) {
            if let artist = search.topArtist {
                artistRow(artist)
            }
            ForEach(search.results) { song in
                SearchRow(song: song, liked: likes.isLiked(song.videoID), style: .result,
                          onPlay: { play(song) }, onLike: { likes.toggle(song) },
                          onMore: {
                              fieldFocused = false
                              sheets.openSongMenu(song, playlistID: nil, context: QueueContext.recentSearches)
                          })
            }
        }
        .padding(.top, V.Results.marginTop)
    }

    /// 0.18.0: the artist the query names: round photo 48, name, "Artist"; opens the artist page.
    private func artistRow(_ artist: BrowseArtist) -> some View {
        Button {
            fieldFocused = false
            onOpenArtist(artist)
        } label: {
            HStack(spacing: 12) {
                ArtistPhoto(url: artist.photoURL, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(artist.name)
                        .font(.system(size: 16))
                        .foregroundStyle(H.Colours.textMain)
                        .lineLimit(1)
                    Text(ArtistStrings.artist)
                        .font(.system(size: 14))
                        .foregroundStyle(H.Colours.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 16)
            .frame(width: H.canvasWidth, height: 48, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var recentSection: some View {
        typealias R = V.Recent
        let currentID = player.nowPlaying?.videoID
        return VStack(alignment: .leading, spacing: 0) {
            Text(SearchStrings.recentTitle)
                .font(.system(size: R.titleSize, weight: R.titleWeight))
                .lineLimit(1)
                .padding(.leading, R.titlePaddingLeft)
                .padding(.top, R.titleMarginTop)
                .accessibilityAddTraits(.isHeader)
            LazyVStack(alignment: .leading, spacing: V.Results.gap) {
                ForEach(recents.songs) { song in
                    SearchRow(song: song, liked: likes.isLiked(song.videoID),
                              style: .recent(isCurrent: song.videoID == currentID),
                              onPlay: { play(song) }, onLike: { likes.toggle(song) },
                              onRemove: { recents.remove(song.videoID) })
                }
            }
            .padding(.top, R.listMarginTop)
        }
    }

    private func messageLine(_ text: String, retry: Bool) -> some View {
        typealias M = V.Message
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text)
                .foregroundStyle(H.Colours.textSecondary)
            if retry {
                Button(SearchStrings.retry) { search.retry() }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppAccent.color)
            }
        }
        .font(.system(size: M.fontSize))
        .padding(.horizontal, M.sidePadding)
        .padding(.top, M.marginTop)
    }

    /// Single song with autoplay (0.13.0). The keyboard closes. The song goes to the top of the
    /// recent searches and into the play history at the tap (Nikola, after b27).
    private func play(_ song: Song) {
        fieldFocused = false
        recents.add(song)
        player.playSingle(song, context: QueueContext.recentSearches, recordAtTap: true)
    }
}

/// Debug: the list's scroll offset and visible height.
private struct ListGeometry: Equatable {
    var offset: CGFloat = 0
    var height: CGFloat = 0
}

/// Debug: the page's frame on screen and the bottom safe-area inset it sees.
private struct PageGeometry: Equatable {
    var frame: CGRect
    var safeBottom: CGFloat
}

/// One song row: 48 pt, whole row plays; the like circle toggles Liked songs.
/// `.result`: dots (inert) and the like circle at x 377 (Search.dc.html).
/// `.recent`: no dots, like circle at x 329.7, an X that removes the song from the recent
/// searches, narrower text, and the current song's title in blue (Search2.dc.html).
private struct SearchRow: View {
    enum Style: Equatable {
        case result
        case recent(isCurrent: Bool)
    }

    let song: Song
    let liked: Bool
    let style: Style
    let onPlay: () -> Void
    let onLike: () -> Void
    var onRemove: () -> Void = {}
    /// 0.16.0: result rows' dots open the song menu (40 x 44 touch area, clear of the like circle's).
    var onMore: (() -> Void)? = nil

    private typealias V = SearchValues
    private typealias R = SearchValues.Row
    private typealias H = HomeValues

    private var isRecent: Bool { style != .result }
    private var textWidth: CGFloat { isRecent ? V.Recent.textWidth : R.textWidth }
    private var titleColour: Color {
        style == .recent(isCurrent: true) ? AppAccent.color : H.Colours.textMain
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onPlay) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    CoverArt(url: song.artworkURL, size: R.coverSize)
                        .clipShape(.rect(cornerRadius: R.coverRadius))
                        .offset(x: R.paddingLeft)
                    Text(song.title)
                        .font(.system(size: R.titleSize))
                        .foregroundStyle(titleColour)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: textWidth, height: R.titleLineHeight, alignment: .leading)
                        .offset(x: R.textX, y: R.titleTop)
                    subtitle
                        .frame(width: textWidth, height: R.subtitleLineHeight, alignment: .leading)
                        .clipped()
                        .offset(x: R.textX, y: R.subtitleTop)
                    if !isRecent {
                        Image(V.Icon.more)
                            .renderingMode(.template)
                            .resizable()
                            .frame(width: V.Dots.width, height: V.Dots.height)
                            .foregroundStyle(H.Colours.textMain.opacity(V.Dots.opacity))
                            .offset(x: V.Dots.x, y: V.Dots.y)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: H.canvasWidth, height: R.height)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)

            if let onMore, !isRecent {
                Button(action: onMore) {
                    Color.clear
                        .frame(width: 40, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PlaylistStrings.more)
                .offset(x: V.Dots.x + V.Dots.width / 2 - 20, y: R.height / 2 - 22)
            }
            likeButton
            if isRecent { removeButton }
        }
        .frame(width: H.canvasWidth, height: R.height, alignment: .topLeading)
    }

    private var subtitle: some View {
        typealias B = V.ExplicitBadge
        return HStack(spacing: 0) {
            if song.isExplicit {
                Text(SearchStrings.explicitLetter)
                    .font(.system(size: B.letterSize, weight: B.letterWeight))
                    .foregroundStyle(H.Colours.screenBase)
                    .frame(width: B.size, height: B.size)
                    .background(H.Colours.textMain.opacity(B.fillOpacity), in: .rect(cornerRadius: B.radius))
                    .offset(y: -B.raise)
                    .padding(.trailing, B.marginRight)
                    .accessibilityLabel(SearchStrings.explicitLabel)
            }
            Text(SearchStrings.typeSong)
            if !song.artist.isEmpty {
                Text(SearchStrings.separator)
                    .font(.system(size: R.separatorSize))
                    .offset(y: -R.separatorRaise)
                    .padding(.horizontal, R.separatorMargin)
                Text(song.artist)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(.system(size: R.subtitleSize))
        .foregroundStyle(H.Colours.textSecondary)
        .lineLimit(1)
    }

    private var likeButton: some View {
        typealias L = V.LikeCircle
        let centreX = isRecent ? V.Recent.likeCentreX : L.centreX
        return Button(action: onLike) {
            Group {
                if liked {
                    AccentCheckCircle(size: L.size)
                } else {
                    Image(V.Icon.add)
                        .renderingMode(.template)
                        .resizable()
                        .foregroundStyle(H.Colours.textMain.opacity(L.plusOpacity))
                }
            }
            .frame(width: L.size, height: L.size)
            .frame(width: L.hitSize, height: L.hitSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(liked ? SearchStrings.unlike : SearchStrings.like)
        // Centre the 44 pt area on the circle's centre (y 15.7 + 16.5 / 2).
        .offset(x: centreX - L.hitSize / 2, y: L.y + L.size / 2 - L.hitSize / 2)
    }

    /// The X (recent searches only): removes the song from that list, nothing else.
    private var removeButton: some View {
        typealias X = V.Recent
        return Button(action: onRemove) {
            RecentClearCross()
                .stroke(H.Colours.textMain.opacity(X.clearOpacity),
                        style: StrokeStyle(lineWidth: X.clearStroke, lineCap: .round))
                .frame(width: X.clearSize, height: X.clearSize)
                .frame(width: X.hitSize, height: X.hitSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SearchStrings.removeRecent)
        .offset(x: X.clearCentreX - X.hitSize / 2, y: X.clearTop + X.clearSize / 2 - X.hitSize / 2)
    }
}

/// The 12 x 12 X of a recent-search row: (1,1)-(11,11) and (11,1)-(1,11).
private struct RecentClearCross: Shape {
    func path(in rect: CGRect) -> Path {
        let i = SearchValues.Recent.clearInset * rect.width / SearchValues.Recent.clearSize
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + i, y: rect.minY + i))
        path.addLine(to: CGPoint(x: rect.maxX - i, y: rect.maxY - i))
        path.move(to: CGPoint(x: rect.maxX - i, y: rect.minY + i))
        path.addLine(to: CGPoint(x: rect.minX + i, y: rect.maxY - i))
        return path
    }
}
