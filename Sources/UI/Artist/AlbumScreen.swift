import SwiftUI
import UIKit

/// The album page (0.18.0, approved demo): background from the cover's main colour, cover 250,
/// title, artist (opens the artist), "Album · 2022"; Shuffle / Play / + (saves it to Library);
/// the tracks; "10 songs · 37 min". Singles and EPs use the same page.
struct AlbumScreen: View {
    let ref: AlbumRef
    let services: PageServices

    @State private var resolvedID: String?
    @State private var resolveError: String?
    @State private var offset: CGFloat = 0
    @State private var tint: Color?
    @State private var toast = ToastTimer()

    private typealias A = ArtistValues
    private typealias Al = ArtistValues.Album
    private typealias H = HomeValues
    private typealias P = PlaylistValues

    private var albumID: String? { ref.id ?? resolvedID }
    private var load: BrowseStore.Load<AlbumPage>? { albumID.flatMap { services.browse.albums[$0] } }
    private var album: AlbumPage? { load?.value }

    var body: some View {
        ZStack(alignment: .topLeading) {
            A.Colours.screen
            if let album, let albumID {
                content(album, id: albumID)
            } else {
                PageStatus(message: failure, retry: retry)
            }
            DockFade(collapsed: services.dockCollapsed)
            PageHeaderBand(title: album?.title ?? ref.title,
                           opacity: pageBandOpacity(offset: offset, start: Al.bandStart))
            PageBackButton(action: services.back)
            PageMoreButton { services.metrics.recordQueueEvent("Album menu: not built yet") }
            PageToast(text: toast.text)
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(A.Colours.text)
        .task(id: ref) { await start() }
        .task(id: album?.artworkURL) { await loadTint() }
    }

    // MARK: Loading

    private var failure: String? {
        if let resolveError { return resolveError }
        if case let .failed(message) = load { return message }
        return nil
    }

    private func start() async {
        if let id = albumID {
            services.browse.loadAlbum(id)
            return
        }
        guard let song = ref.song else {
            resolveError = ArtistStrings.noAlbum
            return
        }
        resolveError = nil
        do {
            let links = try await services.browse.links(for: song)
            if let id = links.albumID {
                resolvedID = id
                services.browse.loadAlbum(id)
            } else {
                resolveError = ArtistStrings.noAlbum
            }
        } catch {
            resolveError = BrowseFailure.message(error)
        }
    }

    private func retry() {
        if let id = albumID {
            services.browse.loadAlbum(id, retry: true)
        } else {
            Task { await start() }
        }
    }

    /// The cover's main colour (Now Playing's extractor), for the background.
    private func loadTint() async {
        guard let string = album?.artworkURL, let url = URL(string: string),
              let image = await ArtworkLoader.shared.image(for: url, pixels: 120) else { return }
        let analysis = await Task.detached(priority: .userInitiated) { CoverColourExtractor.analyse(image) }.value
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.3)) { tint = analysis.palette.c1.color }
    }

    // MARK: Page

    private func content(_ album: AlbumPage, id: String) -> some View {
        let songs = album.tracks.map { Song($0, cover: album.artworkURL) }
        let currentID = services.player.nowPlaying?.videoID
        let seconds = ArtistLogic.totalSeconds(album.tracks.map(\.duration))
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CoverArt(url: album.artworkURL.flatMap(URL.init(string:)), size: Al.coverSize)
                    .clipShape(.rect(cornerRadius: Al.coverRadius))
                    .shadow(color: .black.opacity(Al.shadowOpacity), radius: Al.shadowRadius, y: Al.shadowY)
                    .frame(width: H.canvasWidth)
                    .padding(.top, Al.top)
                Text(album.title)
                    .font(.system(size: Al.titleSize, weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 24)
                    .frame(width: H.canvasWidth)
                    .padding(.top, Al.titleTop)
                    .accessibilityAddTraits(.isHeader)
                Button {
                    services.open(.artist(ArtistRef(id: album.artistID, name: album.artist,
                                                    song: album.artistID == nil ? songs.first : nil)))
                } label: {
                    Text(album.artist)
                        .font(.system(size: Al.artistSize, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .frame(width: H.canvasWidth)
                .padding(.top, Al.artistTop)
                Text(ArtistStrings.kindYear(album.kind, album.year))
                    .font(.system(size: Al.metaSize))
                    .foregroundStyle(A.Colours.secondary)
                    .frame(width: H.canvasWidth)
                    .padding(.top, Al.metaTop)
                actions(album, id: id, songs: songs)
                    .padding(.top, A.Actions.albumGap)
                VStack(spacing: 0) {
                    ForEach(Array(songs.enumerated()), id: \.element.videoID) { index, song in
                        BrowseSongRow(song: song, subtitle: song.artist, isCurrent: song.videoID == currentID,
                                      isLiked: services.likes.isLiked(song.videoID),
                                      onPlay: { services.player.playList(songs, startAt: index, context: album.title) },
                                      onMore: { services.sheets.openSongMenu(song, playlistID: nil, context: album.title) })
                    }
                }
                .padding(.top, Al.tracksTop)
                Text(ArtistStrings.songsAndLength(songs.count, seconds: seconds))
                    .font(.system(size: Al.footerSize))
                    .foregroundStyle(A.Colours.secondary)
                    .padding(.horizontal, A.Section.sidePadding)
                    .padding(.top, Al.footerTop)
            }
            .padding(.bottom, P.Content.paddingBottom)
            .frame(width: H.canvasWidth, alignment: .leading)
            .background(alignment: .top) { background }
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
            offset = new
            services.onScroll(old, new)
        }
    }

    /// Cover colour at 60% at the top, 20% at 380, the page colour at 560 (scrolls with the page;
    /// reaches up past the top for the pull-down).
    private var background: some View {
        let colour = tint ?? A.Colours.screen
        let end = Al.tintEndY
        return LinearGradient(stops: [.init(color: colour.opacity(Al.tintTop), location: 0),
                                      .init(color: colour.opacity(Al.tintMiddle), location: Al.tintMiddleY / end),
                                      .init(color: A.Colours.screen.opacity(0), location: 1)],
                              startPoint: .top, endPoint: .bottom)
            .frame(width: H.canvasWidth, height: end)
            .modifier(TopExtension(colour: colour.opacity(Al.tintTop)))
            .allowsHitTesting(false)
    }

    private func actions(_ album: AlbumPage, id: String, songs: [Song]) -> some View {
        let saved = services.collections.hasAlbum(id)
        return PageActionsRow(onShuffle: {
            guard !songs.isEmpty else { return }
            services.player.playList(songs, startAt: Int.random(in: songs.indices), context: album.title, shuffle: true)
        }, onPlay: {
            guard !songs.isEmpty else { return }
            services.player.playList(songs, startAt: 0, context: album.title, shuffle: false)
        }) {
            Button {
                let now = services.collections.toggleAlbum(id: id, album: album)
                showToast(now ? ArtistStrings.addedToLibrary : ArtistStrings.removedFromLibrary)
            } label: {
                Group {
                    if saved {
                        AccentCheck(size: P.Actions.circleSize)
                    } else {
                        PlusCircle()
                            .stroke(A.Colours.text, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                            .frame(width: 22, height: 22)
                            .frame(width: P.Actions.circleSize, height: P.Actions.circleSize)
                            .glassEffect(.regular, in: .circle)
                    }
                }
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(saved ? ArtistStrings.removedFromLibrary : ArtistStrings.addToLibrary)
        }
    }

    private func showToast(_ text: String) {
        let id = toast.show(text)
        Task {
            try? await Task.sleep(for: A.Toast.duration)
            toast.hide(ifStill: id)
        }
    }
}

/// Fills the space above the page's top (seen while pulling down) with the top colour.
private struct TopExtension: ViewModifier {
    let colour: Color

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            colour.frame(height: 400).offset(y: -400)
        }
    }
}

/// Circle with a plus, in a 22 box.
struct PlusCircle: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 22
        var p = Path()
        p.addEllipse(in: rect.insetBy(dx: 1.1 * s, dy: 1.1 * s))
        p.move(to: CGPoint(x: rect.minX + 6.5 * s, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + 15.5 * s, y: rect.midY))
        p.move(to: CGPoint(x: rect.midX, y: rect.minY + 6.5 * s))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY + 15.5 * s))
        return p
    }
}
