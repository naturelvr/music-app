import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = StatsValues

/// Settings > Your listening (0.51.0): everything follows the switch at the top.
struct ListeningScreen: View {
    let services: PageServices

    private var stats: Stats { services.stats }

    var body: some View {
        SettingsPage(title: SettingsStrings.listening, onBack: services.back) {
            if isNew {
                if stats.edition != nil {
                    EmptyBlock(title: StatsStrings.emptyTitle, text: StatsStrings.emptyText, button: StatsStrings.emptyButton) {
                        services.open(.importMusic)
                    }
                    .padding(.top, EmptyBlock.top - S.contentTop)
                    .transition(.opacity)
                }
            } else {
                periodRow
                if let edition = stats.edition, let report = edition.reports[stats.period] {
                    content(edition, report)
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.25), value: stats.edition == nil)
        .task {
            // The song playing now counts up to this moment.
            services.player.writeHeard()
            await stats.refresh()
        }
    }

    /// Nothing was ever played or imported (0.53.0). Until that is known the history tells.
    private var isNew: Bool { stats.edition?.book.isEmpty ?? stats.hasNoHistory }

    private var periodRow: some View {
        HStack(spacing: V.Period.gap) {
            Picker(SettingsStrings.listening, selection: Binding(get: { stats.period }, set: { stats.show($0) })) {
                ForEach(StatsPeriod.shown, id: \.self) { Text(StatsStrings.period($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .labelsHidden()
            .frame(height: V.Period.height)
            Button { services.sheets.openOwnDates() } label: {
                SymbolIcon(name: AppSymbol.calendar, width: V.Period.iconWidth)
                    .frame(width: V.Period.height, height: V.Period.height)
                    .background(isOwn ? V.Period.chosenFill : V.Period.fill, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(StatsStrings.ownDates)
        }
        .padding(.horizontal, V.Period.side)
    }

    private var isOwn: Bool { !StatsPeriod.shown.contains(stats.period) }

    @ViewBuilder
    private func content(_ edition: Stats.Edition, _ report: StatsReport) -> some View {
        let book = edition.book
        HStack(spacing: S.Stats.gap) {
            SettingsStatTile(value: SettingsStrings.number(report.minutes), label: SettingsStrings.minutesLabel)
            SettingsStatTile(value: SettingsStrings.number(report.plays), label: SettingsStrings.playsLabel)
            SettingsStatTile(value: SettingsStrings.number(report.songs.count), label: SettingsStrings.songsLabel)
        }
        .padding(.horizontal, S.Stats.side)
        .padding(.top, V.Period.gapBelow)
        if let foot = foot(edition, report) { SettingsFoot(text: foot) }

        if report.plays == 0 {
            Text(StatsStrings.nothing)
                .font(.system(size: S.Foot.size))
                .foregroundStyle(C.foot)
                .padding(.horizontal, S.Foot.side)
                .padding(.top, S.Section.gapAbove)
        } else {
            if report.bars.top != nil {
                StatsChart(report.bars, height: V.Chart.listening)
                    .padding(.horizontal, S.Group.side)
                    .padding(.top, V.gap)
            }
            songs(book, report)
            artists(book, report)
            albums(book, report)
            if report.hours.contains(where: { $0 > 0 }) { times(report) }
            recent(book, report)
        }
        more(edition, report)
    }

    private func foot(_ edition: Stats.Edition, _ report: StatsReport) -> String? {
        var lines: [String] = []
        if isOwn { lines.append(StatsStrings.period(stats.period)) }
        let first = edition.book.plays.first.map { Int($0.day) }
        if report.withoutDate > 0 {
            if let since = edition.book.logSince.map({ StatsDates.day(Date(timeIntervalSince1970: Double($0))) }) {
                // An imported history has minutes from before.
                lines.append(first.map { $0 < since } ?? false ? StatsStrings.noMinutesBefore(since) : StatsStrings.minutesSince(since))
            }
        } else if let first, let days = stats.period.days(today: edition.today), days.lowerBound < first, days.upperBound >= first,
                  edition.book.songs.contains(where: { $0.before > 0 }) {
            lines.append(StatsStrings.countedSince(first))
        }
        if report.withoutTime > 0 { lines.append(StatsStrings.withoutMinutes) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: Sections

    @ViewBuilder
    private func songs(_ book: PlayBook, _ report: StatsReport) -> some View {
        SettingsSectionTitle(title: StatsStrings.topSongs, more: SettingsStrings.showAll) { open(.songs) }
        ForEach(Array(report.songs.byPlays.prefix(V.Row.shown).enumerated()), id: \.element.item) { index, row in
            StatsSongRow(song: book.songs[row.item], number: index + 1, value: StatsMeasure.plays.text(row), services: services) {
                services.open(.statsSong(book.songs[row.item].key))
            }
        }
    }

    @ViewBuilder
    private func artists(_ book: PlayBook, _ report: StatsReport) -> some View {
        if !report.artists.byPlays.isEmpty {
            SettingsSectionTitle(title: StatsStrings.topArtists, more: SettingsStrings.showAll) { open(.artists) }
            tiles(gap: V.ArtistTile.gap) {
                ForEach(report.artists.byPlays.prefix(V.Tile.shown), id: \.item) { row in
                    let artist = book.artists[row.item]
                    StatsTile(copy: book.face(.artist, row.item, in: report), title: artist.name, line: SettingsStrings.plays(row.plays),
                              size: V.ArtistTile.size, isRound: true) { services.open(.statsArtist(artist.key)) }
                }
            }
        }
    }

    @ViewBuilder
    private func albums(_ book: PlayBook, _ report: StatsReport) -> some View {
        if !report.albums.byPlays.isEmpty {
            SettingsSectionTitle(title: StatsStrings.topAlbums, more: SettingsStrings.showAll) { open(.albums) }
            tiles(gap: V.AlbumTile.gap) {
                ForEach(report.albums.byPlays.prefix(V.Tile.shown), id: \.item) { row in
                    let album = book.albums[row.item]
                    StatsTile(copy: book.face(.album, row.item, in: report), title: album.title, line: SettingsStrings.plays(row.plays),
                              size: V.AlbumTile.size, isRound: false) { services.open(.statsAlbum(album.key)) }
                }
            }
        }
    }

    private func tiles(gap: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: gap) { content() }
                .padding(.horizontal, V.Tile.side)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func times(_ report: StatsReport) -> some View {
        SettingsSectionTitle(title: StatsStrings.whenYouListen)
        let hour = report.hours.lastIndex(of: report.hours.max() ?? 0) ?? 0
        let day = report.weekdays.lastIndex(of: report.weekdays.max() ?? 0) ?? 0
        VStack(spacing: 8) {
            StatsChart(values: report.hours, top: hour, caption: StatsStrings.mostAt(hour),
                       labels: [0, 6, 12, 18].map { ($0, StatsStrings.hour($0)) }, height: V.Chart.hours)
            StatsChart(values: report.weekdays, top: day, caption: StatsStrings.mostOn(day),
                       labels: (0..<7).map { ($0, StatsStrings.weekday($0)) }, height: V.Chart.weekdays)
        }
        .padding(.horizontal, S.Group.side)
    }

    @ViewBuilder
    private func recent(_ book: PlayBook, _ report: StatsReport) -> some View {
        SettingsSectionTitle(title: SettingsStrings.recentlyPlayed, more: SettingsStrings.showAll) { open(.recent) }
        ForEach(report.recent.prefix(V.Row.shown), id: \.item) { row in
            StatsSongRow(song: book.songs[row.item], number: nil, value: StatsMeasure.plays.text(row), services: services) {
                services.playFromStats(book.songs[row.item].shown)
            }
        }
    }

    @ViewBuilder
    private func more(_ edition: Stats.Edition, _ report: StatsReport) -> some View {
        let new = report.newArtists?.count ?? 0
        if new > 0 || !report.skipped.isEmpty {
            SettingsGroup {
                if new > 0 {
                    ImportLinkRow(title: StatsStrings.newArtists, subtitle: StatsStrings.newArtistsLine(new)) { open(.newArtists) }
                    if !report.skipped.isEmpty { SettingsDivider() }
                }
                if !report.skipped.isEmpty {
                    ImportLinkRow(title: StatsStrings.skipped, subtitle: StatsStrings.skippedLine) { open(.skipped) }
                }
            }
            .padding(.top, S.Section.gapAbove)
        }
        if let year = edition.years.first {
            yearCard(year)
                .padding(.top, V.Card.gapAbove)
            let older = edition.years.dropFirst()
            if !older.isEmpty {
                SettingsGroup {
                    ForEach(older, id: \.year) { year in
                        ImportLinkRow(title: StatsStrings.yourYear(year.year), value: year.time) { services.open(.statsYear(year.year)) }
                        if year.year != older.last?.year { SettingsDivider() }
                    }
                }
                .padding(.top, S.Section.gapBelow)
            }
        }
    }

    private func yearCard(_ year: StatsYear) -> some View {
        Button { services.open(.statsYear(year.year)) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(StatsStrings.lookBack)
                    .font(.system(size: V.Card.labelSize, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(C.cardLabel)
                Text(StatsStrings.yourYear(year.year))
                    .font(.system(size: V.Card.nameSize, weight: .bold))
                    .tracking(-0.3)
                    .padding(.top, 4)
                Text(StatsStrings.yearLine(year.time, artists: year.report.artists.count))
                    .font(.system(size: V.Card.lineSize))
                    .foregroundStyle(C.cardLine)
                    .lineLimit(1)
                    .padding(.top, 4)
            }
            .padding(V.Card.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { StatsCardFill() }
            .overlay(alignment: .topTrailing) {
                SettingsChevron(colour: .white)
                    .padding(V.Card.padding + 2)
            }
            .clipShape(.rect(cornerRadius: V.Card.radius))
            .contentShape(.rect(cornerRadius: V.Card.radius))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, V.Card.side)
    }

    private func open(_ list: StatsList) { services.open(.statsList(list, stats.period)) }
}

extension StatsYear {
    /// "18,204 minutes"; plays when nobody knows how long they were.
    var time: String {
        report.minutes > 0 ? StatsStrings.long(minutes: report.minutes) : SettingsStrings.plays(report.plays)
    }
}

@MainActor
extension PageServices {
    /// A song from the statistics; one that is only a name is looked for first.
    func playFromStats(_ copy: PlayBook.Copy) {
        func play(_ song: Song) {
            OfflineMode.shared.tap(song.videoID) { player.playSingle(song, context: SettingsStrings.listening) }
        }
        if let song = FoundSongs.shared.song(for: copy) { return play(song) }
        Task { if let song = await FoundSongs.shared.find(copy) { play(song) } }
    }
}
