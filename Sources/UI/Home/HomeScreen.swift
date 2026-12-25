import SwiftUI
import UIKit

/// Home (0.34.0, mockup "A, Three calm rows", chosen by Nikola 22 Dec): Recently played, the mixes
/// (0.45.0) and On repeat; YouTube Music's New releases only until there are mixes. Tapping a song plays
/// it, then its radio; touch and hold opens the menus (no dots). A section with nothing in it is left out.
struct HomeScreen: View {
    let player: Player
    let history: PlayHistory
    let mixes: Mixes
    let feed: HomeFeedStore
    let services: PageServices
    let onOpen: (AppRoute) -> Void

    /// Bumped when the Home tab is tapped while Home shows: back to the top.
    let topRequest: Int

    /// Taken when Home comes on screen, so the covers don't move under the finger after a tap.
    @State private var recent: [HomeSong] = []
    @State private var onRepeat: [HomeSong] = []
    /// "Start with these" (0.53.0).
    @State private var start: [Song] = []
    @State private var scrollPosition = ScrollPosition(edge: .top)

    private typealias V = HomeValues
    private typealias S = HomeValues.Shelf

    private var hasFailed: Bool {
        if case .failed = feed.status { recent.isEmpty && !showsMixes } else { false }
    }

    private var showsMixes: Bool { !mixes.all.isEmpty || mixes.isMakingFirst }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if !recent.isEmpty {
                        title(HomeStrings.recentlyPlayed, top: S.firstTop, below: S.titleBelow)
                        coverRow { ForEach(recent) { recentCover($0) } }
                    }
                    if showsMixes { mixRow }
                    if !onRepeat.isEmpty {
                        title(HomeStrings.onRepeat, top: S.onRepeatTop, below: S.onRepeatBelow)
                        ForEach(onRepeat) { repeatRow($0) }
                    } else if !start.isEmpty {
                        title(HomeStrings.startWith, top: S.onRepeatTop, below: S.onRepeatBelow)
                        ForEach(start, id: \.videoID) { startRow($0) }
                    }
                    if !showsMixes { newReleases }
                    if recent.isEmpty, !showsMixes, !hasFailed { firstSteps }
                }
                .padding(.top, V.Content.paddingTop)
                .padding(.bottom, V.Content.paddingBottom)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition($scrollPosition)
            .scrollIndicators(.hidden)
            .hidesSystemTopBlur()
            .ignoresSafeArea() // positions are from the screen top (mockup), not the safe area

            if hasFailed {
                failure
            }

            TopBlur()
        }
        .frame(width: V.canvasWidth, height: V.canvasHeight, alignment: .topLeading)
        .clipped()
        // Mockup canvas (402 x 874 = the iPhone 17 screen), anchored top-left in a full-screen frame.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(V.Colours.textMain)
        .onAppear { takeSongs() }
        .onChange(of: topRequest) { withAnimation { scrollPosition.scrollTo(edge: .top) } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            takeSongs()
        }
        .onChange(of: history.entries.isEmpty) { takeSongs() } // the very first song
        .onChange(of: mixes.all.map(\.id)) { takeStart() }
    }

    private func takeSongs() {
        // One per song, newest first.
        let all = SameSong.groups(history.entries, key: { SameSong.key(title: $0.title, artist: $0.artist, album: $0.album) },
                                  isLiked: { services.likes.isLiked($0.videoID) })
            .map { HomeSong(entry: $0.shown, copies: $0.copies) }
        recent = Array(all.prefix(S.recentShown))
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let songs = all.map {
            ListeningStats.Song(id: $0.id, artist: $0.entry.artist, playCount: $0.playCount, lastPlayed: $0.lastPlayed)
        }
        onRepeat = ListeningStats.onRepeat(songs, now: Date()).compactMap { byID[$0.id] }
        takeStart()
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

    // MARK: - Sections

    private func title(_ text: String, top: CGFloat, below: CGFloat) -> some View {
        Text(text)
            .font(.system(size: S.titleSize, weight: .semibold))
            .tracking(S.titleTracking)
            .lineLimit(1)
            .frame(height: S.titleLineHeight)
            .padding(.top, top)
            .padding(.bottom, below)
            .padding(.horizontal, V.Content.sidePadding)
            .accessibilityAddTraits(.isHeader)
    }

    private func coverRow<Covers: View>(@ViewBuilder _ covers: @escaping () -> Covers) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: S.cardGap) { covers() }
                .scrollTargetLayout()
        }
        .contentMargins(.horizontal, V.Content.sidePadding, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .scrollIndicators(.hidden)
    }

    private func recentCover(_ song: HomeSong) -> some View {
        let entry = song.entry
        return Button { play(entry, from: HomeStrings.recentlyPlayed) } label: {
            HomeCover(artworkURL: entry.artworkURL, title: entry.title, subtitle: entry.artist,
                      isCurrent: isCurrent(song))
                .opacity(OfflineMode.shared.opacity(entry.videoID, isCurrent: isCurrent(song)))
        }
        .buttonStyle(PressScaleStyle())
        .holdMenu(tile: SongMenu(song: entry.song, context: HomeStrings.recentlyPlayed, services: services))
        .linkAhead(entry.videoID)
    }

    private func repeatRow(_ song: HomeSong) -> some View {
        let entry = song.entry
        return Button { play(entry, from: HomeStrings.onRepeat) } label: {
            HomeSongRow(title: entry.title, artist: entry.artist, artworkURL: entry.artworkURL, isCurrent: isCurrent(song))
                .opacity(OfflineMode.shared.opacity(entry.videoID, isCurrent: isCurrent(song)))
        }
        .buttonStyle(PressScaleStyle())
        .holdMenu(SongMenu(song: entry.song, context: HomeStrings.onRepeat, services: services), inset: 0)
        .linkAhead(entry.videoID)
        .padding(.horizontal, V.Content.sidePadding)
    }

    @ViewBuilder
    private var mixRow: some View {
        title(HomeStrings.mixes, top: recent.isEmpty ? S.firstTop : S.releasesTop, below: S.titleBelow)
        if mixes.all.isEmpty {
            GreyCovers()
        } else {
            coverRow {
                ForEach(mixes.all) { mix in
                    Button { onOpen(.mix(mix)) } label: {
                        HomeCover(artworkURL: mix.covers.first.flatMap(URL.init(string:)), grid: mix.covers, title: mix.artist,
                                  subtitle: MixStrings.line(mix), isCurrent: false)
                    }
                    .buttonStyle(PressScaleStyle())
                    .holdMenu(tile: PageMenu(subject: .mix(mix), services: services))
                }
            }
        }
    }

    @ViewBuilder
    private var newReleases: some View {
        let top = recent.isEmpty ? S.firstTop : S.releasesTop
        if !feed.releases.isEmpty {
            title(HomeStrings.newReleases, top: top, below: S.titleBelow)
            coverRow {
                ForEach(feed.releases) { card in
                    Button { onOpen(.album(AlbumRef(id: card.id, title: card.title))) } label: {
                        HomeCover(artworkURL: card.artworkURL.flatMap(URL.init(string:)), title: card.title,
                                  subtitle: HomeLayout.artist(of: card.subtitle), isCurrent: false)
                    }
                    .buttonStyle(PressScaleStyle())
                    .holdMenu(tile: PageMenu(subject: card.menuSubject, services: services))
                }
            }
        } else if feed.status == .loading {
            title(HomeStrings.newReleases, top: top, below: S.titleBelow)
            GreyCovers()
        }
    }

    private func isCurrent(_ song: HomeSong) -> Bool {
        guard let id = player.shownEntry?.videoID else { return false }
        return song.copyIDs.contains(id)
    }

    private func play(_ entry: PlayHistory.Entry, from section: String) {
        OfflineMode.shared.tap(entry.videoID) { player.playSingle(entry.song, context: section) }
    }

    // MARK: - Failure

    /// Nothing cached and the first piece failed: message and Try again, centred.
    private var failure: some View {
        EmptyBlock(title: HomeStrings.loadFailed, text: HomeStrings.loadFailedDetail, button: HomeStrings.retry) { feed.refresh() }
            .offset(y: EmptyBlock.top)
    }

    // MARK: - Nothing yet (0.53.0)

    /// Nothing was played and nobody is followed: under New releases, or alone.
    private var firstSteps: some View {
        EmptyBlock(title: HomeStrings.emptyTitle, text: HomeStrings.emptyText, button: HomeStrings.emptyButton) {
            onOpen(.pickArtists)
        }
        .padding(.top, feed.releases.isEmpty && feed.status != .loading ? EmptyBlock.top - V.Content.paddingTop - V.Header.height
            : S.emptyTop)
    }

    /// Of the picked artists' mixes, until there is an On repeat.
    private func takeStart() {
        guard onRepeat.isEmpty else {
            start = []
            return
        }
        let artistMixes = mixes.all.filter { $0.kind == .artist }
        let songs = Dictionary(artistMixes.flatMap(\.songs).map { ($0.videoID, $0) }, uniquingKeysWith: { first, _ in first })
        start = StartSongs.pick(artistMixes.map { mix in .init(artistKey: mix.artistKey, songs: mix.songs.map { MixSong($0) }) })
            .compactMap { songs[$0] }
    }

    private func startRow(_ song: Song) -> some View {
        let isCurrent = player.shownEntry?.videoID == song.videoID
        return Button {
            OfflineMode.shared.tap(song.videoID) { player.playSingle(song, context: HomeStrings.startWith) }
        } label: {
            HomeSongRow(title: song.title, artist: song.artist, artworkURL: song.artworkURL, isCurrent: isCurrent)
                .opacity(OfflineMode.shared.opacity(song.videoID, isCurrent: isCurrent))
        }
        .buttonStyle(PressScaleStyle())
        .holdMenu(SongMenu(song: song, context: HomeStrings.startWith, services: services), inset: 0)
        .linkAhead(song.videoID)
        .padding(.horizontal, V.Content.sidePadding)
    }
}

/// A song on Home: the copy that is shown and played, with the plays of all its copies (`SameSong`).
private struct HomeSong: Identifiable {
    let entry: PlayHistory.Entry
    let copyIDs: Set<String>
    let playCount: Int
    let lastPlayed: Date

    var id: String { entry.videoID }

    init(entry: PlayHistory.Entry, copies: [PlayHistory.Entry]) {
        self.entry = entry
        copyIDs = Set(copies.map(\.videoID))
        playCount = copies.reduce(0) { $0 + $1.playCount }
        lastPlayed = copies.map(\.lastPlayed).max() ?? entry.lastPlayed
    }
}

/// A cover with its title and artist, one line each.
private struct HomeCover: View {
    let artworkURL: URL?
    /// A mix: four covers in its place.
    var grid: [String] = []
    let title: String
    let subtitle: String
    /// The song in the player: its title is in the accent colour.
    let isCurrent: Bool
    private typealias S = HomeValues.Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CoverOrGrid(url: artworkURL, grid: grid, size: S.cardSize)
                .clipShape(.rect(cornerRadius: S.cardRadius))
            Text(HomeLayout.shortTitle(title))
                .font(.system(size: S.cardTitleSize, weight: .medium))
                .foregroundStyle(isCurrent ? AppAccent.color : HomeValues.Colours.textMain)
                .lineLimit(1)
                .frame(height: S.cardTitleLineHeight)
                .padding(.top, S.cardTitleTop)
            HomeSubtitle(text: subtitle)
        }
        .frame(width: S.cardSize, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A row of On repeat or "Start with these": cover, title, artist.
private struct HomeSongRow: View {
    let title: String
    let artist: String
    let artworkURL: URL?
    let isCurrent: Bool
    private typealias S = HomeValues.Shelf

    var body: some View {
        HStack(spacing: S.songCoverGap) {
            CoverArt(url: artworkURL, size: S.songCoverSize)
                .clipShape(.rect(cornerRadius: S.songCoverRadius))
            VStack(alignment: .leading, spacing: 0) {
                Text(HomeLayout.shortTitle(title))
                    .font(.system(size: S.songTitleSize))
                    .foregroundStyle(isCurrent ? AppAccent.color : HomeValues.Colours.textMain)
                    .lineLimit(1)
                    .frame(height: S.songTitleLineHeight)
                HomeSubtitle(text: artist)
            }
            Spacer(minLength: 0)
        }
        .frame(height: S.songRowHeight)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct HomeSubtitle: View {
    let text: String
    private typealias S = HomeValues.Shelf

    var body: some View {
        Text(text)
            .font(.system(size: S.cardSubtitleSize))
            .foregroundStyle(HomeValues.Colours.textMain.opacity(S.subtitleOpacity))
            .lineLimit(1)
            .frame(height: S.cardSubtitleLineHeight)
            .padding(.top, S.cardSubtitleTop)
    }
}

/// Grey covers while New releases or the first mixes load, pulsing.
private struct GreyCovers: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit = false
    private typealias S = HomeValues.Shelf

    var body: some View {
        HStack(alignment: .top, spacing: S.cardGap) {
            ForEach(0 ..< 3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 0) {
                    bar(width: S.cardSize, height: S.cardSize, radius: S.cardRadius)
                    bar(width: 110, height: 12, radius: 4).padding(.top, 14)
                    bar(width: 80, height: 10, radius: 4).padding(.top, 8)
                }
            }
        }
        .frame(width: HomeValues.canvasWidth - HomeValues.Content.sidePadding, alignment: .leading)
        .clipped()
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
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The profile button: the own photo or the name's first letter (0.53.0). Tap opens Settings (0.23.0);
/// long press opens the debug screen.
struct ProfileButton: View {
    let onTap: () -> Void
    let onLongPress: () -> Void
    private typealias P = LibraryValues.Profile

    var body: some View {
        ProfilePicture(size: P.size, letterSize: P.letterSize, letterWeight: P.letterWeight, isInteractive: true)
            .contentShape(.circle)
            .onTapGesture(perform: onTap)
            .onLongPressGesture(perform: onLongPress)
            // Its own element: a photo and the person icon have none.
            .accessibilityElement(children: .ignore)
            .accessibilityAction(.default, onTap)
            .accessibilityLabel(LibraryStrings.profileLabel)
            .accessibilityAddTraits(.isButton)
    }
}

/// The app's plain black background (0.22.0, 2d: replaces the teal / violet blobs on Home,
/// Search, Library, Liked songs and My playlist).
struct HomeBackground: View {
    var body: some View {
        HomeValues.Colours.appBackground
            .frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Cover art without its own shape: the caller clips it. Plain #121416 until it loads.
struct CoverArt: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        WideArtwork(url: url, width: size, height: size)
    }
}

/// A cover, or four as 2 x 2 without gaps (a mix, 0.45.0). The caller clips it.
struct CoverOrGrid: View {
    let url: URL?
    let grid: [String]
    let size: CGFloat

    var body: some View {
        if grid.count == 4 {
            VStack(spacing: 0) {
                HStack(spacing: 0) { quarter(grid[0]); quarter(grid[1]) }
                HStack(spacing: 0) { quarter(grid[2]); quarter(grid[3]) }
            }
        } else {
            CoverArt(url: url, size: size)
        }
    }

    private func quarter(_ address: String) -> some View {
        CoverArt(url: URL(string: address), size: size / 2)
    }
}
