import SwiftUI
import UIKit

private typealias A = ArtistValues
private typealias H = HomeValues
private typealias P = PlaylistValues

/// Releases (0.18.0, "See discography" / "Show all"): chips Albums / Singles and EPs (tap to
/// filter, tap again to clear); without a filter: Latest release, Albums, Singles and EPs.
/// The lists are YouTube Music's full discography grids where the artist page links one.
struct ReleasesScreen: View {
    let artistID: String
    let services: PageServices

    @State private var filter: ArtistLogic.ReleaseFilter?

    private var page: ArtistPage? { services.browse.artists[artistID]?.value }

    var body: some View {
        ZStack(alignment: .topLeading) {
            A.Colours.screen
            if let page {
                list(page)
            } else {
                PageStatus(message: nil, retry: {})
            }
            DockFade(collapsed: services.dockCollapsed)
            PageHeaderBand(title: ArtistStrings.releases, opacity: 1)
            PageBackButton(action: services.back)
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(A.Colours.text)
        // Again once the artist page has arrived (it may still be loading when this opens).
        .task(id: page == nil) {
            services.browse.loadArtist(artistID)
            guard let page else { return }
            if let link = page.albumsLink { services.browse.loadReleases(link, defaultKind: .album) }
            if let link = page.singlesLink { services.browse.loadReleases(link, defaultKind: .single) }
        }
    }

    private func allAlbums(_ page: ArtistPage) -> [BrowseRelease] {
        let full = page.albumsLink.flatMap { services.browse.releaseLists[BrowseStore.key($0)] }
        return ArtistLogic.sortedNewestFirst(full ?? page.albums)
    }

    private func allSingles(_ page: ArtistPage) -> [BrowseRelease] {
        let full = page.singlesLink.flatMap { services.browse.releaseLists[BrowseStore.key($0)] }
        return ArtistLogic.sortedNewestFirst(full ?? page.singles)
    }

    private func list(_ page: ArtistPage) -> some View {
        let albums = allAlbums(page)
        let singles = allSingles(page)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: A.Chips.top)
                chips
                if filter == nil, let latest = ArtistLogic.latest(albums: albums, singles: singles) {
                    heading(ArtistStrings.latestRelease)
                    row(latest)
                }
                if filter != .singles, !albums.isEmpty {
                    heading(ArtistStrings.albums)
                    ForEach(albums) { row($0) }
                }
                if filter != .albums, !singles.isEmpty {
                    heading(ArtistStrings.singlesAndEPs)
                    ForEach(singles) { row($0) }
                }
            }
            .padding(.bottom, P.Content.paddingBottom)
            .frame(width: H.canvasWidth, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
            services.onScroll(old, new)
        }
    }

    private var chips: some View {
        HStack(spacing: A.Chips.gap) {
            chip(.albums, ArtistStrings.albums)
            chip(.singles, ArtistStrings.singlesAndEPs)
        }
        .padding(.horizontal, A.Section.sidePadding)
    }

    private func chip(_ value: ArtistLogic.ReleaseFilter, _ title: String) -> some View {
        let on = filter == value
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { filter = ArtistLogic.toggled(filter, tapped: value) }
        } label: {
            HStack(spacing: 6) {
                if on { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)) }
                Text(title).font(.system(size: A.Chips.textSize, weight: on ? .semibold : .regular))
            }
            .foregroundStyle(on ? A.Colours.chipInk : A.Colours.text)
            .padding(.horizontal, A.Chips.sidePadding)
            .frame(height: A.Chips.height)
            .background {
                if on {
                    Capsule().fill(AppAccent.color)
                } else {
                    Capsule().strokeBorder(A.Colours.chipBorder, lineWidth: 1)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: A.Releases.headingSize, weight: .bold))
            .padding(.horizontal, A.Section.sidePadding)
            .padding(.top, A.Releases.headingTop)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ release: BrowseRelease) -> some View {
        ReleaseRow(release: release) { services.open(.album(AlbumRef(id: release.id, title: release.title))) }
    }
}

/// The About card's page: photo, monthly listeners, the whole bio.
struct ArtistAboutScreen: View {
    let artistID: String
    let services: PageServices

    @State private var offset: CGFloat = 0
    private typealias Ab = ArtistValues.About

    private var page: ArtistPage? { services.browse.artists[artistID]?.value }

    var body: some View {
        ZStack(alignment: .topLeading) {
            A.Colours.screen
            if let page {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        WideArtwork(url: page.photoURL.flatMap(URL.init(string:)), width: H.canvasWidth,
                                    height: Ab.pagePhotoHeight)
                        VStack(alignment: .leading, spacing: 0) {
                            if let listeners = page.listeners {
                                Text(listeners)
                                    .font(.system(size: Ab.pageListenersSize, weight: .heavy))
                                Text(ArtistStrings.monthlyListenersLabel)
                                    .font(.system(size: Ab.listenersSize))
                                    .foregroundStyle(A.Colours.secondary)
                            }
                            if let bio = page.about {
                                Text(bio)
                                    .font(.system(size: Ab.pageBioSize))
                                    .lineSpacing(Ab.pageBioLineHeight - UIFont.systemFont(ofSize: Ab.pageBioSize).lineHeight)
                                    .padding(.top, 18)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(.horizontal, A.Section.sidePadding)
                        .padding(.top, 20)
                    }
                    .padding(.bottom, P.Content.paddingBottom)
                    .frame(width: H.canvasWidth, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .ignoresSafeArea()
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                    offset = new
                    services.onScroll(old, new)
                }
            } else {
                PageStatus(message: nil, retry: {})
            }
            DockFade(collapsed: services.dockCollapsed)
            PageHeaderBand(title: page?.name ?? "", opacity: pageBandOpacity(offset: offset, start: Ab.pageBandStart))
            PageBackButton(action: services.back)
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(A.Colours.text)
        .task(id: artistID) { services.browse.loadArtist(artistID) }
    }
}

/// "You liked": my liked songs by this artist (newest liked first). Tapping plays them as a list.
struct ArtistLikedScreen: View {
    let artistID: String
    let name: String
    let services: PageServices

    @State private var offset: CGFloat = 0

    private var songs: [Song] {
        services.likes.songs.filter { ArtistLogic.credits($0.artist, artist: name) }
    }

    var body: some View {
        let songs = self.songs
        let currentID = services.player.nowPlaying?.videoID
        ZStack(alignment: .topLeading) {
            A.Colours.screen
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(ArtistStrings.likedSongs)
                        .font(.system(size: P.Title.size, weight: P.Title.weight))
                        .frame(width: H.canvasWidth)
                        .padding(.top, A.barHeight)
                        .accessibilityAddTraits(.isHeader)
                    Text(name)
                        .font(.system(size: 14))
                        .foregroundStyle(A.Colours.secondary)
                        .frame(width: H.canvasWidth)
                        .padding(.top, 4)
                        .padding(.bottom, 16)
                    ForEach(Array(songs.enumerated()), id: \.element.videoID) { index, song in
                        BrowseSongRow(song: song, subtitle: song.artist, isCurrent: song.videoID == currentID,
                                      isLiked: true,
                                      onPlay: { services.player.playList(songs, startAt: index, context: QueueContext.likedSongs) },
                                      onMore: { services.sheets.openSongMenu(song, playlistID: nil, context: QueueContext.likedSongs) })
                    }
                }
                .padding(.bottom, P.Content.paddingBottom)
                .frame(width: H.canvasWidth, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                offset = new
                services.onScroll(old, new)
            }
            DockFade(collapsed: services.dockCollapsed)
            PageHeaderBand(title: ArtistStrings.likedSongs, opacity: pageBandOpacity(offset: offset, start: 60))
            PageBackButton(action: services.back)
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(A.Colours.text)
    }
}
