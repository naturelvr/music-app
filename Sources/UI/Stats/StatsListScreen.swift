import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = StatsValues

/// What a "Show all" shows.
enum StatsList: Hashable {
    case songs, artists, albums, recent, newArtists, skipped
    /// One artist's songs, by the book's key.
    case songsOf(artist: String)
}

/// "Show all" (0.51.0): up to 500 rows, by plays or by minutes.
struct StatsListScreen: View {
    let list: StatsList
    let period: StatsPeriod
    let services: PageServices

    @State private var measure = StatsMeasure.plays
    /// One artist's songs, worked out when the page opens.
    @State private var ofArtist: [StatsRow] = []

    private var hasSwitch: Bool {
        switch list {
        case .songs, .artists, .albums, .songsOf: true
        case .recent, .newArtists, .skipped: false
        }
    }

    var body: some View {
        SettingsPage(title: title, onBack: services.back) {
            if hasSwitch {
                Picker(title, selection: $measure) {
                    Text(StatsStrings.plays).tag(StatsMeasure.plays)
                    Text(StatsStrings.minutes).tag(StatsMeasure.minutes)
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .labelsHidden()
                .frame(height: V.Period.height)
                .padding(.horizontal, V.Period.side)
                .padding(.bottom, V.Period.gapBelow)
            }
            if let edition = services.stats.edition {
                let rows = rows(edition), isNumbered = list != .recent
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.item) { index, row in
                        line(row, number: isNumbered ? index + 1 : nil, book: edition.book, report: edition.reports[period])
                    }
                }
            }
        }
        .task(id: services.stats.edition?.number) {
            guard case let .songsOf(key) = list, let edition = services.stats.edition, let artist = edition.book.artist(key) else { return }
            ofArtist = await Task.detached { edition.book.page(.artist, artist, today: edition.today).songs }.value
        }
    }

    private var title: String {
        switch list {
        case .songs, .songsOf: StatsStrings.topSongs
        case .artists: StatsStrings.topArtists
        case .albums: StatsStrings.topAlbums
        case .recent: SettingsStrings.recentlyPlayed
        case .newArtists: StatsStrings.newArtists
        case .skipped: StatsStrings.skipped
        }
    }

    private func rows(_ edition: Stats.Edition) -> [StatsRow] {
        guard let report = edition.reports[period] else { return [] }
        func ranked(_ ranking: StatsReport.Ranking) -> [StatsRow] { measure == .minutes ? ranking.byTime : ranking.byPlays }
        return switch list {
        case .songs: ranked(report.songs)
        case .artists: ranked(report.artists)
        case .albums: ranked(report.albums)
        case .recent: report.recent
        case .newArtists: report.newArtists ?? []
        case .skipped: report.skipped
        case .songsOf: measure == .minutes ? ofArtist.sorted { ($0.seconds, $0.plays) > ($1.seconds, $1.plays) } : ofArtist
        }
    }

    @ViewBuilder
    private func line(_ row: StatsRow, number: Int?, book: PlayBook, report: StatsReport?) -> some View {
        switch list {
        case .songs, .recent, .skipped, .songsOf:
            let song = book.songs[row.item]
            StatsSongRow(song: song, number: number, value: (list == .skipped ? .skips : measure).text(row), services: services) {
                if list == .recent { services.playFromStats(song.shown) } else { services.open(.statsSong(song.key)) }
            }
        case .artists, .newArtists:
            let artist = book.artists[row.item]
            StatsListRow(number: number, copy: report.flatMap { book.face(.artist, row.item, in: $0) }, title: artist.name, line: nil,
                         value: measure.text(row), isRound: true) { services.open(.statsArtist(artist.key)) }
        case .albums:
            let album = book.albums[row.item]
            StatsListRow(number: number, copy: report.flatMap { book.face(.album, row.item, in: $0) }, title: album.title,
                         line: album.artist.map { book.artists[$0].name }, value: measure.text(row)) { services.open(.statsAlbum(album.key)) }
        }
    }
}
