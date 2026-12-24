import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = StatsValues

/// Looking back at a year (0.51.0), with a picture to share.
struct StatsYearScreen: View {
    let year: Int
    let services: PageServices

    @State private var picture: UIImage?

    var body: some View {
        SettingsPage(title: StatsStrings.yourYear(year), onBack: services.back) {
            if let edition = services.stats.edition, let made = edition.years.first(where: { $0.year == year }) {
                content(edition.book, made)
                    .task(id: edition.number) { await draw(edition.book, made) }
            }
        }
    }

    @ViewBuilder
    private func content(_ book: PlayBook, _ made: StatsYear) -> some View {
        let report = made.report
        card(made)
        HStack(spacing: V.Box.gap) {
            if let row = report.artists.byPlays.first {
                let artist = book.artists[row.item]
                box(StatsStrings.topArtist, book.face(.artist, row.item, in: report), artist.name, row.plays, isRound: true) {
                    services.open(.statsArtist(artist.key))
                }
            }
            if let row = report.songs.byPlays.first {
                let song = book.songs[row.item]
                box(StatsStrings.topSong, song.shown, song.shown.title, row.plays, isRound: false) { services.open(.statsSong(song.key)) }
            }
        }
        .padding(.horizontal, S.Group.side)
        .padding(.top, V.Row.gap)
        if let top = report.bars.top {
            StatsChart(report.bars, height: V.Chart.year, caption: StatsStrings.mostIn(report.bars.starts[top]))
                .padding(.horizontal, S.Group.side)
                .padding(.top, V.Row.gap)
        }
        if report.newArtists != nil || made.longestDay != nil {
            SettingsGroup {
                if let new = report.newArtists {
                    StatsFact(title: StatsStrings.newArtists, value: SettingsStrings.number(new.count))
                    if made.longestDay != nil { SettingsDivider() }
                }
                if let longest = made.longestDay {
                    StatsFact(title: StatsStrings.longestDayTitle, value: StatsStrings.longestDay(longest.day, seconds: longest.seconds))
                }
            }
            .padding(.top, V.Row.gap)
        }
        shareButton
            .padding(.top, V.Row.gap)
    }

    private func card(_ made: StatsYear) -> some View {
        let minutes = made.report.minutes
        return VStack(alignment: .leading, spacing: 0) {
            Text(minutes > 0 ? StatsStrings.youListened : StatsStrings.youPlayed)
                .font(.system(size: V.Card.labelSize, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.5)
                .foregroundStyle(C.cardLabel)
            Text(made.time)
                .font(.system(size: V.Card.minutesSize, weight: .bold))
                .tracking(-0.4)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 3)
            if let days = StatsStrings.asDays(minutes: minutes) {
                Text(days)
                    .font(.system(size: V.Card.lineSize))
                    .foregroundStyle(C.cardLine)
                    .padding(.top, 5)
            }
        }
        .padding(V.Card.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { StatsCardFill() }
        .clipShape(.rect(cornerRadius: V.Card.radius))
        .foregroundStyle(.white)
        .padding(.horizontal, V.Card.side)
        .accessibilityElement(children: .combine)
    }

    private func box(_ label: String, _ copy: PlayBook.Copy?, _ name: String, _ plays: Int, isRound: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(label)
                    .font(.system(size: V.Box.labelSize, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(C.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                StatsCover(copy: copy, size: V.Box.cover, radius: isRound ? V.Box.cover / 2 : V.Header.radius)
                Text(name)
                    .font(.system(size: V.Box.nameSize, weight: .semibold))
                    .padding(.top, 6)
                Text(SettingsStrings.plays(plays))
                    .font(.system(size: V.Box.playsSize))
                    .foregroundStyle(C.secondary)
                    .padding(.top, 2)
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .frame(height: V.Box.height)
            .modifier(StatsBox())
            .contentShape(.rect(cornerRadius: S.Group.radius))
        }
        .buttonStyle(.plain)
    }

    // MARK: The picture

    /// iOS's own share sheet. The picture is drawn as soon as its covers are there.
    private var shareButton: some View {
        let name = StatsStrings.myYear(year)
        let image = Image(uiImage: picture ?? UIImage())
        return ShareLink(item: image, preview: SharePreview(name, image: image)) {
            Text(StatsStrings.share)
                .font(.system(size: ImportValues.Pill.textSize, weight: .semibold))
                .foregroundStyle(ImportValues.Colours.pillText)
                .frame(maxWidth: .infinity)
                .frame(height: ImportValues.Pill.height)
                .background(C.text, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(picture == nil)
        .opacity(picture == nil ? 0.35 : 1)
        .animation(.easeOut(duration: 0.2), value: picture == nil)
        .padding(.horizontal, ImportValues.Pill.side)
    }

    private func draw(_ book: PlayBook, _ made: StatsYear) async {
        // Three different covers, of the songs played most.
        var covers: [UIImage] = [], used: Set<URL> = []
        for row in made.report.songs.byPlays.prefix(12) where covers.count < 3 {
            let copy = book.songs[row.item].shown
            if copy.artworkURL == nil { await FoundSongs.shared.find(copy) }
            guard let url = FoundSongs.shared.cover(of: copy), used.insert(url).inserted else { continue }
            if let image = await ArtworkLoader.shared.image(for: url, pixels: Int(V.Picture.cover * V.Picture.scale)) { covers.append(image) }
        }
        guard !Task.isCancelled else { return }
        let view = StatsPicture(year: year, covers: covers, minutes: made.report.minutes, plays: made.report.plays,
                                artists: made.report.artists.byPlays.prefix(5).map { book.artists[$0.item].name },
                                songs: made.report.songs.byPlays.prefix(5).map { book.songs[$0.item].shown.title }, accent: AppAccent.color)
        let renderer = ImageRenderer(content: view)
        renderer.scale = V.Picture.scale
        renderer.isOpaque = true
        picture = renderer.uiImage
        StatsLab.keep(picture)
    }
}

/// What is shared: 1206 x 2145, as tall as a story.
private struct StatsPicture: View {
    let year: Int
    let covers: [UIImage]
    let minutes: Int
    let plays: Int
    let artists: [String]
    let songs: [String]
    let accent: Color

    private typealias P = StatsValues.Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Vela")
                .font(.system(size: 17, weight: .bold))
                .padding(.top, 54)
            Text(StatsStrings.myYear(year))
                .font(.system(size: 46, weight: .heavy))
                .tracking(-0.8)
                .padding(.top, 16)
            HStack(spacing: P.coverGap) {
                ForEach(covers.indices, id: \.self) { i in
                    Image(uiImage: covers[i])
                        .resizable()
                        .scaledToFill()
                        .frame(width: P.cover, height: P.cover)
                        .clipShape(.rect(cornerRadius: P.coverRadius))
                }
            }
            .frame(height: covers.isEmpty ? 0 : P.cover, alignment: .leading)
            .padding(.top, 18)
            label(minutes > 0 ? StatsStrings.minutes : StatsStrings.plays)
                .padding(.top, 28)
            Text(SettingsStrings.number(minutes > 0 ? minutes : plays))
                .font(.system(size: 40, weight: .heavy))
                .tracking(-0.6)
                .padding(.top, 3)
            HStack(alignment: .top, spacing: 10) {
                column(StatsStrings.topArtists, artists)
                column(StatsStrings.topSongs, songs)
            }
            .padding(.top, 28)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, P.side)
        .frame(width: P.width, height: P.height, alignment: .topLeading)
        .background {
            LinearGradient(stops: [.init(color: accent, location: 0), .init(color: P.middle, location: 0.52), .init(color: P.end, location: 1)],
                           startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1))
        }
        .environment(\.colorScheme, .dark)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.5)
            .foregroundStyle(.white.opacity(0.73))
    }

    private func column(_ title: String, _ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            label(title)
                .padding(.bottom, 12)
            ForEach(names.indices, id: \.self) { i in
                Text("\(i + 1)  \(names[i])")
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .frame(height: 31, alignment: .leading)
            }
        }
        .frame(width: P.column, alignment: .leading)
    }
}
