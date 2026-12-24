import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = StatsValues

/// Bars in a group: the highest in the accent colour, with its text over the right end.
struct StatsChart: View {
    let values: [Int]
    let top: Int?
    /// "110 min", "Most at 22:00".
    let caption: String
    let labels: [(bar: Int, text: String)]
    /// The bars with the text over them.
    let height: CGFloat

    private typealias Ch = V.Chart

    private var gap: CGFloat { values.count > Ch.mostWide ? Ch.narrowGap : Ch.wideGap }
    private var barWidth: CGFloat {
        max((Ch.width - gap * CGFloat(values.count - 1)) / CGFloat(max(values.count, 1)), 1)
    }

    var body: some View {
        let most = CGFloat(max(values.max() ?? 0, 1)), width = barWidth, radius = min(Ch.radius, width / 2)
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Text(top == nil ? "" : caption)
                    .font(.system(size: Ch.textSize))
                    .monospacedDigit()
                    .foregroundStyle(Ch.caption)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(values.indices, id: \.self) { i in
                        UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius)
                            .fill(i == top ? AppAccent.color : Ch.bar)
                            .frame(width: width, height: max(Ch.lowest, (height - Ch.textHeight) * CGFloat(values[i]) / most))
                    }
                }
            }
            .frame(width: Ch.width, height: height)
            Ch.line.frame(height: 1)
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(labels, id: \.bar) { label in
                    Text(label.text)
                        .font(.system(size: Ch.textSize))
                        .foregroundStyle(Ch.label)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: Ch.labelWidth, alignment: alignment(label.bar))
                        .offset(x: place(label.bar))
                }
            }
            .padding(.top, Ch.labelTop)
            .frame(height: Ch.below - 1)
        }
        .padding(.top, Ch.padding)
        .padding(.horizontal, Ch.padding)
        .modifier(StatsBox())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
    }

    private var hasOneEach: Bool { labels.count == values.count }

    /// The first text begins with its bar and the last ends with it, unless every bar has one.
    private func alignment(_ bar: Int) -> Alignment {
        hasOneEach ? .center : bar == 0 ? .leading : bar == values.count - 1 ? .trailing : .center
    }

    private func place(_ bar: Int) -> CGFloat {
        let middle = (barWidth + gap) * CGFloat(bar) + barWidth / 2
        if hasOneEach { return middle - Ch.labelWidth / 2 }
        return min(max(middle - Ch.labelWidth / 2, 0), Ch.width - Ch.labelWidth)
    }
}

extension StatsChart {
    /// A chart over time. `caption`: from the highest bar's number, unless given.
    init(_ bars: StatsBars, height: CGFloat, caption: String? = nil) {
        let most = bars.values.max() ?? 0
        self.init(values: bars.values, top: bars.top,
                  caption: caption ?? (bars.isMinutes ? StatsStrings.short(minutes: most) : SettingsStrings.plays(most)),
                  labels: bars.labelled.map { ($0, StatsStrings.start(bars.starts[$0], bars.unit, count: bars.values.count)) }, height: height)
    }
}

/// The look of a group, for what isn't rows.
struct StatsBox: ViewModifier {
    var radius: CGFloat = S.Group.radius

    func body(content: Content) -> some View {
        content
            .background(C.groupFill, in: .rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(C.groupBorder, lineWidth: 1) }
    }
}

/// The accent-coloured card's background.
struct StatsCardFill: View {
    var body: some View {
        LinearGradient(stops: [.init(color: AppAccent.color, location: 0), .init(color: C.cardEnd, location: 0.78)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A cover that may still have to be looked for.
struct StatsCover: View {
    let copy: PlayBook.Copy?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let url = copy.flatMap({ FoundSongs.shared.cover(of: $0) }) {
                CoverArt(url: url, size: size)
            } else {
                SymbolIcon(name: AppSymbol.note, width: size / 3)
                    .foregroundStyle(ImportValues.Colours.emptyNote)
                    .frame(width: size, height: size)
                    .background(ImportValues.Colours.emptyCover)
            }
        }
        .clipShape(.rect(cornerRadius: radius))
        .task(id: copy?.key) {
            guard let copy, copy.artworkURL == nil else { return }
            // Without an answer it is tried again while the cover is on the screen.
            for wait in [0, 20, 60, 60] {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                await FoundSongs.shared.find(copy)
                if FoundSongs.shared.cover(of: copy) != nil || FoundSongs.shared.missing.contains(copy.key) { return }
            }
        }
    }
}

/// Numbers in a list: "24 plays", "114 min", "3 skips".
enum StatsMeasure: Hashable {
    case plays, minutes, skips

    func text(_ row: StatsRow) -> String {
        switch self {
        case .plays: SettingsStrings.plays(row.plays)
        case .minutes: StatsStrings.short(minutes: row.minutes)
        case .skips: StatsStrings.skips(row.plays)
        }
    }
}

/// A row in any of the statistics' lists.
struct StatsListRow: View {
    let number: Int?
    let copy: PlayBook.Copy?
    let title: String
    let line: String?
    let value: String
    var isRound = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                if let number {
                    Text("\(number)")
                        .font(.system(size: number > 99 ? S.Row.numberSize - 2 : S.Row.numberSize, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(C.secondary)
                        .fixedSize()
                        .frame(width: V.Row.numberWidth - 8)
                        .padding(.trailing, 8)
                }
                StatsCover(copy: copy, size: S.Row.cover, radius: isRound ? S.Row.cover / 2 : S.Row.coverRadius)
                VStack(alignment: .leading, spacing: S.Row.artistGap) {
                    Text(title)
                        .font(.system(size: S.Row.titleSize))
                    if let line {
                        Text(line)
                            .font(.system(size: S.Row.artistSize))
                            .foregroundStyle(C.rowSecondary)
                    }
                }
                .lineLimit(1)
                .padding(.leading, V.Row.gap)
                Spacer(minLength: V.Row.gap)
                Text(value)
                    .font(.system(size: S.Row.countSize))
                    .monospacedDigit()
                    .foregroundStyle(C.secondary)
                    .fixedSize()
            }
            .padding(.leading, number == nil ? S.Row.side : V.Row.side)
            .padding(.trailing, S.Row.side)
            .frame(height: S.Row.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A song's row with its menu.
struct StatsSongRow: View {
    let song: PlayBook.Song
    let number: Int?
    let value: String
    /// Its artist, unless the page is about one.
    var line: String?
    let services: PageServices
    let action: () -> Void

    var body: some View {
        let copy = song.shown, known = FoundSongs.shared.song(for: copy)
        let row = StatsListRow(number: number, copy: copy, title: copy.title, line: line ?? copy.artist, value: value, action: action)
        if let known {
            row.holdMenu(SongMenu(song: known, context: SettingsStrings.listening, services: services))
        } else {
            row
        }
    }
}

/// An artist or album, one beside the other.
struct StatsTile: View {
    let copy: PlayBook.Copy?
    let title: String
    let line: String
    let size: CGFloat
    let isRound: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: isRound ? .center : .leading, spacing: 0) {
                StatsCover(copy: copy, size: size, radius: isRound ? size / 2 : V.AlbumTile.radius)
                Text(title)
                    .font(.system(size: V.Tile.nameSize, weight: .semibold))
                    .padding(.top, V.Tile.nameGap)
                Text(line)
                    .font(.system(size: V.Tile.playsSize))
                    .foregroundStyle(C.secondary)
                    .padding(.top, V.Tile.playsGap)
            }
            .lineLimit(1)
            .frame(width: size, alignment: isRound ? .center : .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// "First heard   3 May 2021"
struct StatsFact: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: S.Group.gap) {
            Text(title)
                .font(.system(size: S.Group.titleSize))
            Spacer(minLength: 0)
            Text(value)
                .font(.system(size: S.Group.valueSize))
                .foregroundStyle(C.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, S.Group.padding)
        .frame(minHeight: S.Group.cellHeight)
        .accessibilityElement(children: .combine)
    }
}

/// The white Play button.
struct StatsPlayPill: View {
    let isOff: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                PlayGlyph(box: 20)
                Text(StatsStrings.play)
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(ImportValues.Colours.pillText)
            .frame(maxWidth: .infinity)
            .frame(height: ImportValues.Pill.height)
            .background(C.text, in: .capsule)
            .opacity(isOff ? 0.35 : 1)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(isOff)
        .padding(.horizontal, ImportValues.Pill.side)
    }
}

extension PlayBook {
    /// The most played song that stands for an artist or album: one with a cover, if there is one.
    func face(_ kind: Kind, _ item: Int, in report: StatsReport) -> Copy? {
        func isOf(_ row: StatsRow) -> Bool { kind == .artist ? songs[row.item].artist == item : songs[row.item].album == item }
        let first = report.songs.byPlays.first(where: isOf)
        let withCover = report.songs.byPlays.prefix(200).first { isOf($0) && songs[$0.item].shown.artworkURL != nil }
        return (withCover ?? first).map { songs[$0.item].shown } ?? songs.first { (kind == .artist ? $0.artist : $0.album) == item }?.shown
    }
}
