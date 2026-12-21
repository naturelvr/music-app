import SwiftUI
import UIKit

/// The artist page (0.18.0), from the approved demo `design/phase5/ArtistDemo.html`: photo header
/// (YouTube Music's wide photo, centre-cropped by the image server), name and monthly listeners;
/// Shuffle / Play / Follow; "You liked"; Popular (5, Show more = 10); Popular releases; Featured
/// on and Playlists (shown, not opened yet); Fans also like; About.
struct ArtistScreen: View {
    let ref: ArtistRef
    let services: PageServices

    @State private var resolvedID: String?
    @State private var resolveError: String?
    @State private var offset: CGFloat = 0
    @State private var showLong = false
    @State private var toast = ToastTimer()

    private typealias A = ArtistValues
    private typealias H = HomeValues

    private var artistID: String? { ref.id ?? resolvedID }
    private var load: BrowseStore.Load<ArtistPage>? { artistID.flatMap { services.browse.artists[$0] } }
    private var page: ArtistPage? { load?.value }
    private var title: String { page?.name ?? ref.name }

    var body: some View {
        ZStack(alignment: .topLeading) {
            A.Colours.screen
            if let page, let artistID {
                heroPhoto(page)
                content(page, id: artistID)
            } else {
                PageStatus(message: failure, retry: retry)
            }
            DockFade(collapsed: services.dockCollapsed)
            PageHeaderBand(title: title, opacity: pageBandOpacity(offset: offset, start: A.Hero.bandStart))
            PageBackButton(action: services.back)
            PageMoreButton { openMenu() }
            PageToast(text: toast.text)
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(A.Colours.text)
        .task(id: ref) { await start() }
    }

    // MARK: Loading

    private var failure: String? {
        if let resolveError { return resolveError }
        if case let .failed(message) = load { return message }
        return nil
    }

    private func start() async {
        if let id = artistID {
            services.browse.loadArtist(id)
            return
        }
        guard let song = ref.song else {
            resolveError = ArtistStrings.noArtist
            return
        }
        resolveError = nil
        do {
            let links = try await services.browse.links(for: song)
            if let id = links.artistID {
                resolvedID = id
                services.browse.loadArtist(id)
            } else {
                resolveError = ArtistStrings.noArtist
            }
        } catch {
            resolveError = BrowseFailure.message(error)
        }
    }

    private func retry() {
        if let id = artistID {
            services.browse.loadArtist(id, retry: true)
        } else {
            Task { await start() }
        }
    }

    // MARK: Header

    /// Behind the list: moves at 40% of the scroll and fades out; pulling down stretches it.
    private func heroPhoto(_ page: ArtistPage) -> some View {
        WideArtwork(url: page.photoURL.flatMap(URL.init(string:)), width: H.canvasWidth, height: A.Hero.height)
            .scaleEffect(offset < 0 ? 1 - offset / A.Hero.height : 1, anchor: .top)
            .offset(y: offset > 0 ? -offset * (1 - A.Hero.parallax) : 0)
            .opacity(offset > 0 ? max(0, 1 - Double(offset / A.Hero.fadeDistance)) : 1)
            .accessibilityHidden(true)
    }

    /// Over the photo: the fade into the page, the name and the listeners.
    private func heroText(_ page: ArtistPage) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(stops: [.init(color: A.Colours.screen.opacity(0), location: A.Hero.fadeStart),
                                   .init(color: A.Colours.screen.opacity(A.Hero.fadeMiddleOpacity),
                                         location: A.Hero.fadeMiddle),
                                   .init(color: A.Colours.screen, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            Text(page.name)
                .font(.system(size: A.Hero.nameSize, weight: A.Hero.nameWeight))
                .tracking(A.Hero.nameTracking)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, A.Hero.sidePadding)
                .padding(.bottom, A.Hero.nameBottom)
                .accessibilityAddTraits(.isHeader)
            if let listeners = page.listeners {
                Text(ArtistStrings.monthlyListeners(listeners))
                    .font(.system(size: A.Hero.listenersSize))
                    .foregroundStyle(H.Colours.textSecondary)
                    .padding(.leading, A.Hero.sidePadding)
                    .padding(.bottom, A.Hero.listenersBottom)
            }
        }
        .frame(width: H.canvasWidth, height: A.Hero.height)
    }

    // MARK: Page

    private func content(_ page: ArtistPage, id: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                heroText(page)
                VStack(alignment: .leading, spacing: 0) {
                    actions(page, id: id)
                        .padding(.top, A.Actions.artistGap)
                    youLiked(page, id: id)
                    popular(page, id: id)
                    releases(page, id: id)
                    tiles(ArtistStrings.featuredOn, page.featured)
                    tiles(ArtistStrings.playlistsBy(page.name), page.playlists)
                    fans(page)
                    about(page, id: id)
                }
                .padding(.bottom, P.Content.paddingBottom)
                .background(A.Colours.screen)
            }
            .frame(width: H.canvasWidth, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
            offset = new
            services.onScroll(old, new)
        }
    }

    private typealias P = PlaylistValues
    private typealias C = ArtistValues.Carousel
    private typealias Ab = ArtistValues.About

    /// The full top songs list when it has arrived, else the page's 5.
    private func allTop(_ page: ArtistPage, id: String) -> [BrowseTrack] {
        let full = services.browse.topSongs[id] ?? []
        return full.count > page.topSongs.count ? full : page.topSongs
    }

    private func actions(_ page: ArtistPage, id: String) -> some View {
        let followed = services.collections.follows(id)
        return PageActionsRow(onShuffle: { play(page, id: id, shuffled: true) },
                              onPlay: { play(page, id: id, shuffled: false) }) {
            Button {
                let now = services.collections.toggleFollow(id: id, name: page.name, photoURL: page.photoURL)
                showToast(now ? ArtistStrings.followed(page.name) : ArtistStrings.removedFromLibrary)
            } label: {
                Group {
                    if followed {
                        AccentCheck(size: P.Actions.circleSize)
                    } else {
                        PersonPlus()
                            .stroke(A.Colours.text, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                            .frame(width: A.Actions.followIconSize, height: A.Actions.followIconSize)
                            .frame(width: P.Actions.circleSize, height: P.Actions.circleSize)
                            .glassEffect(.regular, in: .circle)
                    }
                }
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(followed ? ArtistStrings.following : ArtistStrings.follow)
        }
    }

    @ViewBuilder
    private func youLiked(_ page: ArtistPage, id: String) -> some View {
        let count = services.likes.songs.filter { ArtistLogic.credits($0.artist, artist: page.name) }.count
        if count > 0 {
            Button {
                services.open(.artistLiked(artistID: id, name: page.name))
            } label: {
                HStack(spacing: 0) {
                    ArtistPhoto(url: page.photoURL, size: A.Rows.coverSize)
                        .overlay(alignment: .bottomTrailing) {
                            ZStack {
                                Circle().fill(AppAccent.color)
                                Image(LibraryValues.Icon.heart)
                                    .renderingMode(.template)
                                    .resizable()
                                    .frame(width: 10, height: 10)
                                    .foregroundStyle(A.Colours.chipInk)
                            }
                            .frame(width: A.YouLiked.badgeSize, height: A.YouLiked.badgeSize)
                            .overlay(Circle().stroke(A.Colours.screen, lineWidth: 2))
                            .offset(x: A.YouLiked.badgeOffset, y: A.YouLiked.badgeOffset)
                        }
                        .padding(.leading, A.Rows.coverX)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ArtistStrings.youLiked)
                            .font(.system(size: A.Rows.titleSize, weight: .semibold))
                        Text(ArtistStrings.likedCount(count, page.name))
                            .font(.system(size: A.Rows.subtitleSize))
                            .foregroundStyle(P.Colours.subtitle)
                            .lineLimit(1)
                    }
                    .padding(.leading, A.Rows.textGap)
                    Spacer(minLength: 16)
                }
                .frame(width: H.canvasWidth, height: A.Rows.pitch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.top, A.YouLiked.marginTop)
        }
    }

    @ViewBuilder
    private func popular(_ page: ArtistPage, id: String) -> some View {
        let all = allTop(page, id: id)
        if !all.isEmpty {
            let shown = Array(all.prefix(showLong ? ArtistLogic.popularLong : ArtistLogic.popularShort))
            let currentID = services.player.nowPlaying?.videoID
            VStack(alignment: .leading, spacing: 0) {
                PageSectionTitle(title: ArtistStrings.popular)
                ForEach(Array(shown.enumerated()), id: \.element.videoID) { index, track in
                    let song = Song(track)
                    BrowseSongRow(song: song, number: index + 1, subtitle: track.plays ?? track.artist,
                                  isCurrent: song.videoID == currentID, isLiked: services.likes.isLiked(song.videoID),
                                  onPlay: { playTop(all, at: index, name: page.name) },
                                  onMore: { services.sheets.openSongMenu(song, playlistID: nil, context: page.name,
                                                                         place: .artistPopular) })
                }
                if all.count > ArtistLogic.popularShort {
                    GlassPill(title: showLong ? ArtistStrings.showLess : ArtistStrings.showMore) {
                        withAnimation(.easeOut(duration: 0.25)) { showLong.toggle() }
                    }
                    .frame(width: H.canvasWidth)
                    .padding(.top, A.Pill.showMoreTop)
                }
            }
            .padding(.top, A.Section.gap)
        }
    }

    @ViewBuilder
    private func releases(_ page: ArtistPage, id: String) -> some View {
        let shown = ArtistLogic.popularReleases(albums: page.albums, singles: page.singles)
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PageSectionTitle(title: ArtistStrings.popularReleases, link: ArtistStrings.showAll) {
                    services.open(.releases(artistID: id))
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, release in
                    ReleaseRow(release: release, label: index == 0 ? ArtistStrings.latestRelease : nil) {
                        services.open(.album(AlbumRef(id: release.id, title: release.title)))
                    }
                }
                GlassPill(title: ArtistStrings.seeDiscography) { services.open(.releases(artistID: id)) }
                    .frame(width: H.canvasWidth)
                    .padding(.top, A.Pill.discographyTop)
            }
            .padding(.top, A.Section.gap)
        }
    }

    /// Featured on / Playlists: YouTube Music playlists; no page for them yet (logged).
    @ViewBuilder
    private func tiles(_ title: String, _ items: [BrowseTile]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PageSectionTitle(title: title)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: C.gap) {
                        ForEach(items) { item in
                            Button {
                                // 0.19.0: playlist tiles (VL...) open the YouTube playlist page.
                                if item.id.hasPrefix("VL") {
                                    services.open(.ytPlaylist(YTPlaylistRef(id: item.id, title: item.title)))
                                } else {
                                    services.metrics.recordQueueEvent("Artist: tile \(item.id) tapped: not a playlist")
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    CoverArt(url: item.artworkURL.flatMap(URL.init(string:)), size: C.cardWidth)
                                        .clipShape(.rect(cornerRadius: C.coverRadius))
                                    Text(item.title)
                                        .font(.system(size: C.titleSize))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .padding(.top, C.titleTop)
                                    Text(item.subtitle)
                                        .font(.system(size: C.subtitleSize))
                                        .foregroundStyle(A.Colours.secondary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(width: C.cardWidth, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, C.sidePadding)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.top, A.Section.gap)
        }
    }

    @ViewBuilder
    private func fans(_ page: ArtistPage) -> some View {
        if !page.related.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PageSectionTitle(title: ArtistStrings.fansAlsoLike)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: C.gap) {
                        ForEach(page.related) { artist in
                            Button {
                                services.open(.artist(ArtistRef(id: artist.id, name: artist.name)))
                            } label: {
                                VStack(spacing: 0) {
                                    ArtistPhoto(url: artist.photoURL, size: C.artistWidth)
                                    Text(artist.name)
                                        .font(.system(size: C.titleSize, weight: .semibold))
                                        .lineLimit(1)
                                        .padding(.top, C.titleTop)
                                    Text(ArtistStrings.artist)
                                        .font(.system(size: C.subtitleSize))
                                        .foregroundStyle(A.Colours.secondary)
                                }
                                .frame(width: C.artistWidth)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, C.sidePadding)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.top, A.Section.gap)
        }
    }

    @ViewBuilder
    private func about(_ page: ArtistPage, id: String) -> some View {
        if page.about != nil || page.listeners != nil {
            VStack(alignment: .leading, spacing: 0) {
                PageSectionTitle(title: ArtistStrings.about)
                Button {
                    services.open(.artistAbout(artistID: id))
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        WideArtwork(url: page.photoURL.flatMap(URL.init(string:)),
                                    width: H.canvasWidth - 2 * A.Section.sidePadding, height: Ab.photoHeight)
                        VStack(alignment: .leading, spacing: 0) {
                            if let listeners = page.listeners {
                                Text(ArtistStrings.monthlyListeners(listeners))
                                    .font(.system(size: Ab.listenersSize))
                                    .foregroundStyle(H.Colours.textSecondary)
                            }
                            if let bio = page.about {
                                Text(bio)
                                    .font(.system(size: Ab.bioSize))
                                    .lineSpacing(Ab.bioLineHeight - UIFont.systemFont(ofSize: Ab.bioSize).lineHeight)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                    .padding(.top, Ab.bioTop)
                            }
                        }
                        .padding(.horizontal, Ab.padding)
                        .padding(.top, Ab.paddingTop)
                        .padding(.bottom, Ab.padding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(A.Colours.card)
                    .clipShape(.rect(cornerRadius: Ab.radius))
                    .padding(.horizontal, A.Section.sidePadding)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, A.Section.gap)
        }
    }

    // MARK: Behaviour

    /// Play: the top songs in order. Shuffle: shuffle on, from a random one. The queue is named
    /// after the artist; no autoplay (a list).
    private func play(_ page: ArtistPage, id: String, shuffled: Bool) {
        let songs = allTop(page, id: id).map { Song($0) }
        guard !songs.isEmpty else { return }
        let start = shuffled ? Int.random(in: songs.indices) : 0
        services.player.playList(songs, startAt: start, context: page.name, shuffle: shuffled)
        if shuffled { showToast(ArtistStrings.shuffling(page.name)) }
    }

    private func playTop(_ tracks: [BrowseTrack], at index: Int, name: String) {
        services.player.playList(tracks.map { Song($0) }, startAt: index, context: name)
    }

    /// 0.20.0: the artist sheet (round photo, name): Share, Follow / Unfollow (Go to radio removed in 0.21.1).
    private func openMenu() {
        guard let page, let id = artistID else {
            services.metrics.recordQueueEvent("Artist menu: page not loaded yet")
            return
        }
        let following = services.collections.follows(id)
        services.sheets.openPageMenu(
            .init(artworkURL: page.photoURL, round: true, title: page.name, subtitle: nil),
            items: PageMenuLogic.artist(following: following)) { item in
                switch item {
                case .share:
                    SharePresenter.share(PageMenuLogic.shareURL(artistChannelID: id))
                case .follow:
                    let now = services.collections.toggleFollow(id: id, name: page.name, photoURL: page.photoURL)
                    showToast(now ? ArtistStrings.followed(page.name) : ArtistStrings.removedFromLibrary)
                default:
                    services.metrics.recordQueueEvent("Artist menu: \(PageMenuText.title(item)): not built yet")
                }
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

/// Person with a plus (Follow), in a 24 grid.
struct PersonPlus: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var p = Path()
        p.addEllipse(in: CGRect(x: rect.minX + 6 * s, y: rect.minY + 4 * s, width: 8 * s, height: 8 * s))
        p.move(to: pt(3, 20))
        p.addCurve(to: pt(14.2, 15.6), control1: pt(3.8, 16.4), control2: pt(8.5, 14))
        p.move(to: pt(18.5, 13)); p.addLine(to: pt(18.5, 21))
        p.move(to: pt(14.5, 17)); p.addLine(to: pt(22.5, 17))
        return p
    }
}
