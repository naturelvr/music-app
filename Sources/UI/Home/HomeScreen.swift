import SwiftUI
import UIKit

/// Home (0.21.0, direction A, `design/phase5/HomeDemo.html`, approved by Nikola 20 Dec): YouTube
/// Music's home shelves in YouTube's order. Cover shelves are sideways rows of 150 pt covers that
/// open our playlist / album / artist pages; song shelves are pages of 4 rows (tap = the song,
/// then its radio). Static background, the bottom fade; the root draws the dock over it.
struct HomeScreen: View {
    let player: Player
    let feed: HomeFeedStore
    let sheets: PlaylistSheets
    let onOpen: (AppRoute) -> Void
    /// Scroll offset changes (old, new), for the dock's collapse rules.
    let onScroll: (CGFloat, CGFloat) -> Void

    private typealias V = HomeValues
    private typealias S = HomeValues.Shelf

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header
                    switch feed.status {
                    case .loading:
                        ForEach(0 ..< S.skeletonShelves, id: \.self) { _ in SkeletonShelf() }
                    case .failed:
                        EmptyView()
                    case .ready:
                        ForEach(Array(feed.shelves.enumerated()), id: \.offset) { _, shelf in
                            shelfView(shelf)
                        }
                        if feed.hasMore {
                            SkeletonShelf()
                                .onAppear { feed.loadMore() }
                        }
                    }
                }
                .padding(.top, V.Content.paddingTop)
                .padding(.bottom, V.Content.paddingBottom)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea() // positions are from the screen top (mockup), not the safe area
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                onScroll(old, new)
            }

            if case .failed = feed.status {
                failure
            }

            HomeBottomFade()
            TopFade()
        }
        .frame(width: V.canvasWidth, height: V.canvasHeight, alignment: .topLeading)
        .clipped()
        // Mockup canvas (402 x 874 = the iPhone 17 screen), anchored top-left in a full-screen frame.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(V.Colours.textMain)
    }

    // MARK: - Header

    /// Title only; no profile button on Home (Nikola, 15 and 20 Dec).
    private var header: some View {
        HStack(spacing: 0) {
            Text(HomeStrings.homeTitle)
                .font(.system(size: V.Header.titleSize, weight: V.Header.titleWeight))
                .tracking(V.Header.titleTracking)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .frame(height: V.Header.height)
        .padding(.horizontal, V.Content.sidePadding)
    }

    // MARK: - Shelf

    private func shelfView(_ shelf: HomeShelf) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let strapline = shelf.strapline {
                Text(strapline.uppercased())
                    .font(.system(size: S.straplineSize, weight: .semibold))
                    .tracking(S.straplineTracking)
                    .foregroundStyle(V.Colours.textMain.opacity(S.straplineOpacity))
                    .lineLimit(1)
                    .frame(height: S.straplineLineHeight)
                    .padding(.top, S.titleTop)
                    .padding(.horizontal, V.Content.sidePadding)
            }
            Text(shelf.title)
                .font(.system(size: S.titleSize, weight: .semibold))
                .lineLimit(1)
                .frame(height: S.titleLineHeight)
                .padding(.top, shelf.strapline == nil ? S.titleTop : S.titleBelowStrapline)
                .padding(.bottom, S.titleBelow)
                .padding(.horizontal, V.Content.sidePadding)
                .accessibilityAddTraits(.isHeader)
            if shelf.isSongs {
                songPages(shelf)
            } else {
                cardRow(shelf)
            }
        }
    }

    private func cardRow(_ shelf: HomeShelf) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: S.cardGap) {
                ForEach(Array(shelf.cards.enumerated()), id: \.offset) { _, card in
                    Button { open(card) } label: { HomeCardView(card: card) }
                        .buttonStyle(PressScaleStyle())
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, V.Content.sidePadding, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .scrollIndicators(.hidden)
        .scrollClipDisabled() // the cover shadows reach past the row
    }

    private func songPages(_ shelf: HomeShelf) -> some View {
        let currentID = player.currentEntry?.videoID
        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: S.songPageGap) {
                ForEach(Array(HomeLayout.pages(shelf.songs).enumerated()), id: \.offset) { _, page in
                    VStack(spacing: 0) {
                        ForEach(Array(page.enumerated()), id: \.offset) { _, track in
                            let song = Song(track)
                            HomeSongRow(track: track, isCurrent: track.videoID == currentID,
                                        onPlay: { player.playSingle(song, context: shelf.title) },
                                        onMore: { sheets.openSongMenu(song, playlistID: nil, context: shelf.title) })
                        }
                    }
                    .frame(width: S.songPageWidth, alignment: .top)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, V.Content.sidePadding, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .scrollIndicators(.hidden)
    }

    private func open(_ card: HomeCard) {
        switch card.kind {
        case .playlist: onOpen(.ytPlaylist(YTPlaylistRef(id: card.id, title: card.title)))
        case .album: onOpen(.album(AlbumRef(id: card.id, title: card.title)))
        case .artist: onOpen(.artist(ArtistRef(id: card.id, name: card.title)))
        }
    }

    // MARK: - Failure

    /// Nothing cached and the first piece failed: message and Retry, centred.
    private var failure: some View {
        VStack(spacing: 0) {
            Text(HomeStrings.loadFailed)
                .font(.system(size: S.failureTitleSize, weight: .semibold))
            Text(HomeStrings.loadFailedDetail)
                .font(.system(size: S.failureDetailSize))
                .foregroundStyle(V.Colours.textSecondary)
                .padding(.top, S.failureDetailTop)
            Button { feed.refresh() } label: {
                Text(HomeStrings.retry)
                    .font(.system(size: S.retrySize, weight: .bold))
                    .foregroundStyle(S.retryText)
                    .padding(.horizontal, S.retryPadding)
                    .frame(height: S.retryHeight)
                    .background(V.Colours.textMain, in: .capsule)
            }
            .buttonStyle(PressScaleStyle())
            .padding(.top, S.retryTop)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, S.failureSidePadding)
        .frame(width: V.canvasWidth)
        .offset(y: S.failureTop)
    }
}

/// A playlist, album or artist cover with its title and two lines of subtitle.
private struct HomeCardView: View {
    let card: HomeCard
    private typealias S = HomeValues.Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CoverArt(url: card.artworkURL.flatMap(URL.init(string:)), size: S.cardSize)
                .clipShape(card.kind == .artist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: S.cardRadius)))
                .shadow(color: .black.opacity(S.shadowOpacity), radius: S.shadowRadius, x: 0, y: S.shadowY)
            Text(card.title)
                .font(.system(size: S.cardTitleSize, weight: .semibold))
                .lineLimit(1)
                .frame(height: S.cardTitleLineHeight)
                .padding(.top, S.cardTitleTop)
            Text(card.subtitle)
                .font(.system(size: S.cardSubtitleSize))
                .foregroundStyle(HomeValues.Colours.textSecondary)
                .lineLimit(2)
                .lineSpacing(S.cardSubtitleLineHeight - UIFont.systemFont(ofSize: S.cardSubtitleSize).lineHeight)
                .padding(.top, S.cardSubtitleTop)
        }
        .frame(width: S.cardSize, alignment: .leading)
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A song row of a song shelf: cover, title (accent while playing), "artist • plays", dots.
private struct HomeSongRow: View {
    let track: BrowseTrack
    let isCurrent: Bool
    let onPlay: () -> Void
    let onMore: () -> Void
    private typealias S = HomeValues.Shelf

    private var subtitle: String {
        [track.artist, track.plays ?? ""].filter { !$0.isEmpty }.joined(separator: " • ")
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onPlay) {
                HStack(spacing: S.songCoverGap) {
                    CoverArt(url: track.artworkURL.flatMap(URL.init(string:)), size: S.songCoverSize)
                        .clipShape(.rect(cornerRadius: S.songCoverRadius))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title)
                            .font(.system(size: S.songTitleSize))
                            .foregroundStyle(isCurrent ? AppAccent.color : HomeValues.Colours.textMain)
                            .lineLimit(1)
                            .frame(height: S.songTitleLineHeight)
                        Text(subtitle)
                            .font(.system(size: S.songSubtitleSize))
                            .foregroundStyle(HomeValues.Colours.textMain.opacity(S.songSubtitleOpacity))
                            .lineLimit(1)
                            .frame(height: S.songSubtitleLineHeight)
                            .padding(.top, S.songSubtitleTop)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: S.songRowHeight)
                .contentShape(.rect)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityElement(children: .combine)

            Button(action: onMore) {
                Image(SearchValues.Icon.more)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: SearchValues.Dots.width, height: SearchValues.Dots.height)
                    .foregroundStyle(HomeValues.Colours.textMain.opacity(S.dotsOpacity))
                    .frame(width: S.dotsWidth, height: S.dotsHeight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PlaylistStrings.more)
        }
        .frame(height: S.songRowHeight)
    }
}

/// Grey shelf while a piece of Home loads: title bar and three covers, pulsing.
private struct SkeletonShelf: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit = false
    private typealias S = HomeValues.Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            bar(width: S.cardSize, height: S.skeletonTitleHeight, radius: 6)
                .padding(.top, S.titleTop)
                .padding(.bottom, S.titleBelow)
            HStack(alignment: .top, spacing: S.cardGap) {
                ForEach(0 ..< 3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 0) {
                        bar(width: S.cardSize, height: S.cardSize, radius: S.cardRadius)
                        bar(width: 110, height: 12, radius: 4).padding(.top, 10)
                        bar(width: 80, height: 10, radius: 4).padding(.top, 7)
                    }
                }
            }
            .frame(width: HomeValues.canvasWidth - HomeValues.Content.sidePadding, alignment: .leading)
            .clipped()
        }
        .padding(.leading, HomeValues.Content.sidePadding)
        .opacity(reduceMotion ? 0.8 : (lit ? 1 : S.skeletonDimOpacity))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: S.skeletonPulse / 2).repeatForever(autoreverses: true)) { lit = true }
        }
        .accessibilityHidden(true)
    }

    private func bar(width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius).fill(Color.white.opacity(S.skeletonFill)).frame(width: width, height: height)
    }
}

/// Cards and rows shrink a little while pressed (demo: scale .96).
private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 62 pt fade under the status bar, over the scrolling content of Home, Search and Library.
struct TopFade: View {
    private typealias F = HomeValues.TopFade

    var body: some View {
        LinearGradient(
            colors: [F.colour.opacity(F.topOpacity), F.colour.opacity(F.bottomOpacity)],
            startPoint: .top, endPoint: .bottom)
            .frame(width: HomeValues.canvasWidth, height: F.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The one "N" profile button (glass circle). Tap does nothing yet (reserved for Settings);
/// long press opens the debug screen.
struct ProfileButton: View {
    let onLongPress: () -> Void
    private typealias P = LibraryValues.Profile

    var body: some View {
        Text(LibraryStrings.profileInitial)
            .font(.system(size: P.letterSize, weight: P.letterWeight))
            .foregroundStyle(HomeValues.Colours.textMain)
            .frame(width: P.size, height: P.size)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
            .onLongPressGesture(perform: onLongPress)
            .accessibilityLabel(LibraryStrings.profileLabel)
            .accessibilityAddTraits(.isButton)
    }
}

/// Static background: base, two blurred blobs (CSS blur 80 profile, drawn once), scrim.
struct HomeBackground: View {
    private typealias B = HomeValues.Background

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeValues.Colours.screenBase
            ForEach(Array(B.blobs.enumerated()), id: \.offset) { _, blob in
                let mask = BlurredDisc.mask(diameter: blob.size, sigma: blob.blur)
                Image(decorative: mask.image, scale: BlurredDisc.pixelsPerPoint)
                    .renderingMode(.template)
                    .resizable()
                    .foregroundStyle(blob.colour)
                    .frame(width: mask.side, height: mask.side)
                    .opacity(blob.opacity)
                    .position(x: blob.x + blob.size / 2, y: blob.y + blob.size / 2)
            }
            B.scrim
        }
        .frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 300 pt fade at the bottom: over the list, behind the dock, no touches.
struct HomeBottomFade: View {
    private typealias F = HomeValues.BottomFade

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: F.colour.opacity(F.topOpacity), location: 0),
                .init(color: F.colour.opacity(F.bottomOpacity), location: F.solidFromTop),
                .init(color: F.colour.opacity(F.bottomOpacity), location: 1),
            ],
            startPoint: .top, endPoint: .bottom)
            .frame(width: HomeValues.canvasWidth, height: F.height)
            .offset(y: F.y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Cover art without its own shape: the caller clips it. Plain #121416 until it loads.
struct CoverArt: View {
    let url: URL?
    let size: CGFloat

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            HomeValues.Colours.coverPlaceholder
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .task(id: url) {
            image = nil
            guard let url else { return }
            image = await ArtworkLoader.shared.image(for: url, pixels: Int((size * displayScale).rounded()))
        }
    }
}
