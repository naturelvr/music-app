import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = StatsValues

/// One song's, artist's or album's statistics, over all time (0.51.0).
struct StatsItemScreen: View {
    let kind: PlayBook.Kind
    /// The book's key: it stays the same when the book is made again.
    let key: String
    let services: PageServices

    @State private var page: StatsPage?
    /// Play on an album whose songs couldn't be found.
    @State private var isOff = false

    var body: some View {
        SettingsPage(title: title, onBack: services.back) {
            if let edition = services.stats.edition, let item = place(in: edition.book) {
                header(edition, item)
                if let page {
                    content(edition, item, page)
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: page == nil)
        .task(id: services.stats.edition?.number) {
            guard let edition = services.stats.edition, let item = place(in: edition.book) else { return }
            let kind = kind
            page = await Task.detached(priority: .userInitiated) { edition.book.page(kind, item, today: edition.today) }.value
        }
    }

    private var title: String {
        switch kind {
        case .song: StatsStrings.song
        case .artist: StatsStrings.artist
        case .album: StatsStrings.album
        }
    }

    private func place(in book: PlayBook) -> Int? {
        switch kind {
        case .song: book.song(key)
        case .artist: book.artist(key)
        case .album: book.album(key)
        }
    }

    /// The song itself, or the most played one of the artist or album.
    private func face(_ edition: Stats.Edition, _ item: Int) -> PlayBook.Copy? {
        if kind == .song { return edition.book.songs[item].shown }
        return edition.reports[.allTime].flatMap { edition.book.face(kind, item, in: $0) }
    }

    // MARK: Header

    private func header(_ edition: Stats.Edition, _ item: Int) -> some View {
        let book = edition.book
        let name: String, artist: String?
        switch kind {
        case .song: (name, artist) = (book.songs[item].shown.title, book.songs[item].shown.artist)
        case .artist: (name, artist) = (book.artists[item].name, nil)
        case .album: (name, artist) = (book.albums[item].title, book.albums[item].artist.map { book.artists[$0].name })
        }
        let line = [artist, page?.rank.map { StatsStrings.thisYear($0) }].compactMap { $0 }.joined(separator: " • ")
        return HStack(spacing: V.Header.gap) {
            StatsCover(copy: face(edition, item), size: V.Header.cover, radius: kind == .artist ? V.Header.cover / 2 : V.Header.radius)
            VStack(alignment: .leading, spacing: V.Header.lineGap) {
                Text(name)
                    .font(.system(size: V.Header.nameSize, weight: .bold))
                    .tracking(-0.2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if !line.isEmpty {
                    Text(line)
                        .font(.system(size: V.Header.lineSize))
                        .foregroundStyle(C.rowSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, V.Header.side)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, V.Header.gapBelow)
        .accessibilityElement(children: .combine)
    }

    // MARK: Numbers

    @ViewBuilder
    private func content(_ edition: Stats.Edition, _ item: Int, _ page: StatsPage) -> some View {
        HStack(spacing: S.Stats.gap) {
            SettingsStatTile(value: SettingsStrings.number(page.plays), label: SettingsStrings.playsLabel)
            SettingsStatTile(value: SettingsStrings.number(page.minutes), label: SettingsStrings.minutesLabel)
            if kind == .song {
                SettingsStatTile(value: StatsStrings.percent(page.leftEarly ?? 0), label: StatsStrings.leftEarly)
            } else {
                SettingsStatTile(value: SettingsStrings.number(page.songs.count), label: SettingsStrings.songsLabel)
            }
        }
        .padding(.horizontal, S.Stats.side)
        if kind != .artist {
            StatsPlayPill(isOff: isOff || isMissing(edition, item)) { play(edition, item) }
                .padding(.top, V.gap)
        }
        if let bars = page.bars, bars.top != nil {
            StatsChart(bars, height: kind == .artist ? V.Chart.artist : V.Chart.song)
                .padding(.horizontal, S.Group.side)
                .padding(.top, V.gap)
        }
        if !page.songs.isEmpty { songs(edition.book, page) }
        SettingsGroup {
            if let first = page.first {
                let day = StatsDates.day(Date(timeIntervalSince1970: Double(first)))
                StatsFact(title: StatsStrings.firstHeard, value: page.isFirstOlder ? StatsStrings.before(day) : StatsStrings.date(day))
                SettingsDivider()
            }
            if let last = page.last {
                StatsFact(title: StatsStrings.lastHeard, value: StatsStrings.moment(last))
            }
            if kind != .song {
                SettingsDivider()
                ImportLinkRow(title: kind == .artist ? StatsStrings.openArtist : StatsStrings.openAlbum) { openPage(edition, item) }
            }
        }
        .padding(.top, V.gap)
    }

    @ViewBuilder
    private func songs(_ book: PlayBook, _ page: StatsPage) -> some View {
        let shown = kind == .artist ? 3 : 5
        SettingsSectionTitle(title: StatsStrings.topSongs, more: page.songs.count > shown && kind == .artist ? SettingsStrings.showAll : nil) {
            services.open(.statsList(.songsOf(artist: key), .allTime))
        }
        // An album shows all its songs.
        ForEach(Array(page.songs.prefix(kind == .artist ? shown : 100).enumerated()), id: \.element.item) { index, row in
            let song = book.songs[row.item]
            StatsSongRow(song: song, number: index + 1, value: StatsMeasure.plays.text(row),
                         line: kind == .artist ? song.shown.album ?? song.shown.artist : song.shown.artist, services: services) {
                services.open(.statsSong(song.key))
            }
        }
    }

    // MARK: Playing and opening

    /// It isn't on YouTube Music.
    private func isMissing(_ edition: Stats.Edition, _ item: Int) -> Bool {
        guard kind == .song else { return false }
        let copy = edition.book.songs[item].shown
        guard let song = FoundSongs.shared.song(for: copy) else { return FoundSongs.shared.missing.contains(copy.key) }
        return !OfflineMode.shared.canPlay(song.videoID)
    }

    private func play(_ edition: Stats.Edition, _ item: Int) {
        guard let face = face(edition, item) else { return }
        if kind == .song { return services.playFromStats(face) }
        let album = edition.book.albums[item]
        Task {
            var id = album.id
            if id == nil, let song = await FoundSongs.shared.find(face) {
                id = song.albumID
                if id == nil { id = try? await services.browse.links(for: song).albumID }
            }
            guard let id, let page = await services.browse.album(id).value, !page.tracks.isEmpty else {
                isOff = true
                return
            }
            services.player.playAll(page.songs(albumID: id), shuffled: false, context: page.title)
        }
    }

    private func openPage(_ edition: Stats.Edition, _ item: Int) {
        let song = face(edition, item).flatMap { FoundSongs.shared.song(for: $0) }
        if kind == .artist {
            let artist = edition.book.artists[item]
            services.open(.artist(ArtistRef(id: artist.id, name: artist.name, song: song)))
        } else {
            let album = edition.book.albums[item]
            services.open(.album(AlbumRef(id: album.id ?? song?.albumID, title: album.title, song: song)))
        }
    }
}
