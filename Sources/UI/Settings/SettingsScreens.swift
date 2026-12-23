import SwiftUI
import UIKit

// Settings (0.23.0, 2c): the "N" button on Your Library opens it; each category is its own
// pushed page (native edge swipe back).

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours

// MARK: - Page frame

/// A Settings page: black, content from y 122, the glass back button at (16, 62) and the centred
/// title over a soft blur.
struct SettingsPage<Content: View>: View {
    let title: String
    let onBack: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.top, S.contentTop)
                    .padding(.bottom, S.contentBottom)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .hidesSystemTopBlur()
            .ignoresSafeArea()
            ScrolledHeader(title: title, reach: 1, weight: .semibold, inset: S.Title.side)
            PageBackButton(action: onBack)
        }
        .frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight, alignment: .topLeading)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(C.text)
    }
}

// MARK: - Settings

struct SettingsScreen: View {
    let history: PlayHistory
    let onOpen: (AppRoute) -> Void
    let onBack: () -> Void

    private var cache: AppCache.Usage { .shared }

    var body: some View {
        let songs = history.listeningSongs
        let top = ListeningStats.topArtists(songs, limit: 1).first
        SettingsPage(title: SettingsStrings.title, onBack: onBack) {
            Text(LibraryStrings.profileInitial)
                .font(.system(size: S.Avatar.letterSize, weight: .semibold))
                .frame(width: S.Avatar.size, height: S.Avatar.size)
                .glassEffect(.regular, in: .circle)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            Text(SettingsStrings.onThisPhone)
                .font(.system(size: S.Avatar.captionSize))
                .foregroundStyle(C.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, S.Avatar.captionGap)

            listeningCard(name: top?.name, plays: ListeningStats.totalPlays(songs), songs: songs.count)
                .padding(.top, S.Card.gapAbove)

            SettingsGroup {
                SettingsCategoryCell(glyph: .play, title: SettingsStrings.playback,
                                     subtitle: SettingsStrings.playbackSub) {
                    onOpen(.settingsPlayback)
                }
                SettingsDivider()
                SettingsCategoryCell(glyph: .brush, title: SettingsStrings.appearance,
                                     subtitle: SettingsStrings.appearanceSub) {
                    onOpen(.settingsAppearance)
                }
                SettingsDivider()
                SettingsCategoryCell(glyph: .disk, title: SettingsStrings.storage,
                                     subtitle: SettingsStrings.cacheLine(cache.text)) {
                    onOpen(.settingsStorage)
                }
            }
            .padding(.top, S.Group.gapAbove)

            Text(Self.versionLine)
                .font(.system(size: S.Version.size))
                .foregroundStyle(C.faint)
                .frame(maxWidth: .infinity)
                .padding(.top, S.Version.gapAbove)
        }
        .task { await cache.refresh() }
    }

    private func listeningCard(name: String?, plays: Int, songs: Int) -> some View {
        Button { onOpen(.settingsListening) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(SettingsStrings.cardLabel)
                    .font(.system(size: S.Card.labelSize, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(C.cardLabel)
                Text(name ?? SettingsStrings.cardEmptyName)
                    .font(.system(size: S.Card.nameSize, weight: .bold))
                    .tracking(-0.3)
                    .lineLimit(1)
                    .padding(.top, S.Card.nameGap)
                Text(name == nil ? SettingsStrings.cardEmptyLine : SettingsStrings.cardLine(plays: plays, songs: songs))
                    .font(.system(size: S.Card.lineSize))
                    .foregroundStyle(C.cardLine)
                    .lineLimit(1)
                    .padding(.top, S.Card.lineGap)
            }
            .padding(S.Card.padding)
            .padding(.trailing, S.Card.chevronRight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                LinearGradient(stops: [.init(color: AppAccent.color, location: 0), .init(color: C.cardEnd, location: 0.75)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .overlay(alignment: .topTrailing) {
                SettingsChevron(colour: .white)
                    .padding(.trailing, S.Card.chevronRight)
                    .padding(.top, S.Card.padding + 4)
            }
            .clipShape(.rect(cornerRadius: S.Card.radius))
            .contentShape(.rect(cornerRadius: S.Card.radius))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, S.Card.side)
    }

    private static var versionLine: String {
        let info = Bundle.main.infoDictionary
        return SettingsStrings.version(info?["CFBundleShortVersionString"] as? String ?? "?",
                                       info?["CFBundleVersion"] as? String ?? "?")
    }
}

// MARK: - Your listening

struct ListeningScreen: View {
    let history: PlayHistory
    let player: Player
    let services: PageServices
    let onOpen: (AppRoute) -> Void
    let onBack: () -> Void

    var body: some View {
        let songs = history.listeningSongs
        SettingsPage(title: SettingsStrings.listening, onBack: onBack) {
            HStack(spacing: S.Stats.gap) {
                statTile(SettingsStrings.number(ListeningStats.totalPlays(songs)), SettingsStrings.playsLabel)
                statTile(SettingsStrings.number(songs.count), SettingsStrings.songsLabel)
            }
            .padding(.horizontal, S.Stats.side)

            if songs.isEmpty {
                Text(SettingsStrings.listeningEmpty)
                    .font(.system(size: S.Foot.size))
                    .foregroundStyle(C.foot)
                    .padding(.horizontal, S.Foot.side)
                    .padding(.top, S.Section.gapAbove)
            } else {
                SettingsSectionTitle(title: SettingsStrings.recentlyPlayed, more: SettingsStrings.showAll) {
                    onOpen(.settingsRecent)
                }
                ForEach(rows(ListeningStats.recent(songs, limit: S.Row.recentShown)), id: \.videoID) { entry in
                    SettingsSongRow(entry: entry, number: nil, player: player, services: services)
                }

                SettingsSectionTitle(title: SettingsStrings.mostPlayed)
                let most = rows(ListeningStats.mostPlayed(songs, limit: S.Row.mostShown))
                ForEach(Array(most.enumerated()), id: \.element.videoID) { index, entry in
                    SettingsSongRow(entry: entry, number: index + 1, player: player, services: services)
                }

                SettingsSectionTitle(title: SettingsStrings.topArtists)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: S.ArtistTile.gap) {
                        ForEach(ListeningStats.topArtists(songs, limit: S.ArtistTile.shown), id: \.name) { artist in
                            artistTile(artist)
                        }
                    }
                    .padding(.horizontal, S.ArtistTile.side)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func rows(_ ranked: [ListeningStats.Song]) -> [PlayHistory.Entry] {
        let byID = Dictionary(history.entries.map { ($0.videoID, $0) }, uniquingKeysWith: { first, _ in first })
        return ranked.compactMap { byID[$0.id] }
    }

    private func statTile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: S.Stats.valueSize, weight: .bold))
                .tracking(-0.3)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: S.Stats.labelSize))
                .foregroundStyle(C.muted)
        }
        .padding(.horizontal, S.Stats.padding)
        .padding(.top, S.Stats.padding)
        .padding(.bottom, S.Stats.paddingBottom)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(C.groupFill, in: .rect(cornerRadius: S.Stats.radius))
        .overlay { RoundedRectangle(cornerRadius: S.Stats.radius).strokeBorder(C.groupBorder, lineWidth: 1) }
    }

    /// Opens the artist's page, found from their most played song (0.26.0).
    private func artistTile(_ artist: ListeningStats.Artist) -> some View {
        let top = history.entries.first { $0.videoID == artist.topSongID }
        return Button {
            onOpen(.artist(ArtistRef(id: top?.song.artistID, name: artist.name, song: top?.song)))
        } label: {
            VStack(spacing: 0) {
                CoverArt(url: top?.artworkURL, size: S.ArtistTile.size)
                    .clipShape(.circle)
                Text(artist.name)
                    .font(.system(size: S.ArtistTile.nameSize, weight: .semibold))
                    .lineLimit(1)
                    .padding(.top, S.ArtistTile.nameGap)
                Text(SettingsStrings.plays(artist.plays))
                    .font(.system(size: S.ArtistTile.playsSize))
                    .foregroundStyle(C.muted)
            }
            .frame(width: S.ArtistTile.size)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// "Show all" under Recently played: every song in the history, newest first.
struct RecentlyPlayedScreen: View {
    let history: PlayHistory
    let player: Player
    let services: PageServices
    let onBack: () -> Void

    var body: some View {
        SettingsPage(title: SettingsStrings.recentlyPlayed, onBack: onBack) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(history.entries.sorted { $0.lastPlayed > $1.lastPlayed }, id: \.videoID) { entry in
                    SettingsSongRow(entry: entry, number: nil, player: player, services: services)
                }
            }
        }
    }
}

// MARK: - Playback

/// Autoplay and Crossfade (0.38.0), the same switches as in the queue.
struct PlaybackSettingsScreen: View {
    let onBack: () -> Void

    @AppStorage(PlaybackSettings.autoplayKey) private var autoplay = true
    @AppStorage(PlaybackSettings.crossfadeKey) private var crossfade = false

    var body: some View {
        SettingsPage(title: SettingsStrings.playback, onBack: onBack) {
            SettingsGroup {
                SettingsSwitchCell(title: SettingsStrings.autoplay, hint: SettingsStrings.autoplayFoot, isOn: $autoplay)
            }
            SettingsFoot(text: SettingsStrings.autoplayFoot)

            VStack(alignment: .leading, spacing: 0) {
                SettingsGroup {
                    SettingsSwitchCell(title: SettingsStrings.crossfade, hint: SettingsStrings.crossfadeFoot, isOn: $crossfade)
                    if crossfade {
                        VStack(spacing: 0) {
                            SettingsDivider()
                            CrossfadeLengthRow()
                        }
                        .transition(.opacity)
                    }
                }
                SettingsFoot(text: SettingsStrings.crossfadeFoot)
            }
            .animation(.smooth(duration: S.Playback.openDuration), value: crossfade)
            .padding(.top, S.Group.gapAbove)
        }
    }
}

/// "Length", 1 to 12 s in whole seconds.
private struct CrossfadeLengthRow: View {
    @AppStorage(PlaybackSettings.crossfadeLengthKey) private var length = CrossfadeRules.defaultLength
    /// The knob follows the finger and settles on the second when it lets go.
    @State private var knob = PlaybackSettings.crossfadeLength

    private static let range = Double(CrossfadeRules.lengths.lowerBound)...Double(CrossfadeRules.lengths.upperBound)

    var body: some View {
        HStack(spacing: S.Playback.lengthGap) {
            Text(SettingsStrings.crossfadeLength)
                .font(.system(size: S.Group.titleSize))
                .accessibilityHidden(true)
            Slider(value: $knob, in: Self.range) {
                Text(SettingsStrings.crossfadeLength)
            } onEditingChanged: { editing in
                if !editing { withAnimation(.snappy) { knob = Double(length) } }
            }
            .tint(AppAccent.color)
            .accessibilityValue(SettingsStrings.secondsSpoken(length))
            Text(SettingsStrings.seconds(length))
                .font(.system(size: S.Group.valueSize))
                .monospacedDigit()
                .foregroundStyle(C.secondary)
                .frame(width: S.Playback.secondsWidth, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, S.Group.padding)
        .frame(minHeight: S.Group.cellHeight)
        .onChange(of: knob) { _, new in
            let seconds = Int(new.rounded())
            if seconds != length { length = seconds }
        }
    }
}

// MARK: - Appearance

struct AppearanceSettingsScreen: View {
    let onBack: () -> Void

    var body: some View {
        let current = AppAccent.shared.hex
        let own = !AccentHex.swatches.contains(current)
        SettingsPage(title: SettingsStrings.appearance, onBack: onBack) {
            SettingsGroupLabel(text: SettingsStrings.accentColour)
            SettingsGroup {
                HStack(spacing: S.Swatch.gap) {
                    ForEach(AccentHex.swatches, id: \.self) { hex in
                        Button { _ = AppAccent.shared.set(hex: hex) } label: {
                            swatch(Circle().fill(S.Swatch.colour(hex)), selected: current == hex)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("#\(hex)")
                        .accessibilityAddTraits(current == hex ? .isSelected : [])
                    }
                    // Apple's control takes the tap and opens its sheet; our circle is drawn over it.
                    // It has to stay fully opaque: iOS sends no taps to a nearly invisible one.
                    ColorPicker(SettingsStrings.customColour, selection: ownColour, supportsOpacity: false)
                        .labelsHidden()
                        .overlay { swatch(wheel(showsOwn: own), selected: own).allowsHitTesting(false) }
                        .frame(width: S.Swatch.size, height: S.Swatch.size)
                        .accessibilityAddTraits(own ? .isSelected : [])
                    Spacer(minLength: 0)
                }
                .padding(.top, S.Swatch.top)
                .padding(.bottom, S.Swatch.bottom)
                .padding(.horizontal, S.Swatch.side)
            }
            SettingsFoot(text: SettingsStrings.accentFoot)
            AppIconPicker()
                .padding(.top, S.IconPicker.gapAbove)
        }
    }

    /// The app follows while a colour is chosen.
    private var ownColour: Binding<Color> {
        Binding(get: { Color(uiColor: AppAccent.shared.ownUIColour) },
                set: { AppAccent.shared.setOwn(UIColor($0)) })
    }

    private func swatch(_ fill: some View, selected: Bool) -> some View {
        fill
            .frame(width: S.Swatch.size, height: S.Swatch.size)
            .overlay {
                if selected {
                    Circle()
                        .strokeBorder(C.text, lineWidth: S.Swatch.ring)
                        .frame(width: S.Swatch.size + 2 * S.Swatch.ringOutside,
                               height: S.Swatch.size + 2 * S.Swatch.ringOutside)
                }
            }
            .frame(width: S.Swatch.size, height: S.Swatch.size)
            .contentShape(.circle)
    }

    /// The rainbow circle opens iOS's colour sheet; a chosen own colour shows in its middle.
    private func wheel(showsOwn: Bool) -> some View {
        Circle()
            .fill(AngularGradient(colors: S.Swatch.wheel, center: .center))
            .overlay {
                if showsOwn {
                    Circle()
                        .fill(AppAccent.color)
                        .frame(width: S.Swatch.ownSize, height: S.Swatch.ownSize)
                        .padding(S.Swatch.ownRing)
                        .background(S.Swatch.ownRingColour, in: .circle)
                }
            }
    }
}

// MARK: - Storage

struct StorageSettingsScreen: View {
    let backup: Backup
    let onBack: () -> Void
    private var cache: AppCache.Usage { .shared }
    @State private var confirmClear = false
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .topLeading) {
            SettingsPage(title: SettingsStrings.storage, onBack: onBack) {
                SettingsGroup {
                    HStack(spacing: S.Group.gap) {
                        Text(SettingsStrings.cache)
                            .font(.system(size: S.Group.titleSize))
                        Spacer(minLength: 0)
                        Text(cache.text)
                            .font(.system(size: S.Group.valueSize))
                            .foregroundStyle(C.secondary)
                    }
                    .padding(.horizontal, S.Group.padding)
                    .frame(minHeight: S.Group.cellHeight)
                    SettingsDivider()
                    Button { confirmClear = true } label: {
                        Text(SettingsStrings.clearCache)
                            .font(.system(size: S.Group.titleSize))
                            .foregroundStyle(C.destructive)
                            .padding(.horizontal, S.Group.padding)
                            .frame(maxWidth: .infinity, minHeight: S.Group.cellHeight, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                SettingsFoot(text: SettingsStrings.storageFoot)
                BackupSection(backup: backup, showToast: show)
                    .padding(.top, S.Group.gapAbove)
            }
            PageToast(text: toast)
        }
        .frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .task { await cache.refresh() }
        .alert(SettingsStrings.clearTitle, isPresented: $confirmClear) {
            Button(SettingsStrings.clear, role: .destructive) {
                Task {
                    await cache.clear()
                    show(SettingsStrings.cleared)
                }
            }
            Button(SettingsStrings.cancel, role: .cancel) {}
        } message: {
            Text(SettingsStrings.clearMessage)
        }
    }

    private func show(_ text: String) {
        toastTask?.cancel()
        withAnimation { toast = text }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation { toast = nil }
        }
    }
}

// MARK: - Pieces

/// Rounded group: white 7%, 1 pt white 10% border, 16 from the sides.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(C.groupFill, in: .rect(cornerRadius: S.Group.radius))
            .overlay { RoundedRectangle(cornerRadius: S.Group.radius).strokeBorder(C.groupBorder, lineWidth: 1) }
            .clipShape(.rect(cornerRadius: S.Group.radius))
            .padding(.horizontal, S.Group.side)
    }
}

/// A group's small label ("ACCENT COLOUR", "BACKUP").
struct SettingsGroupLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: S.GroupLabel.size, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.5)
            .foregroundStyle(C.secondary)
            .padding(.horizontal, S.GroupLabel.side)
            .padding(.bottom, S.GroupLabel.gapBelow)
    }
}

/// 1 pt white 10%, from 16 pt in.
struct SettingsDivider: View {
    var body: some View {
        C.divider
            .frame(height: 1)
            .padding(.leading, S.Group.padding)
    }
}

struct SettingsCellText: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: S.Group.subtitleGap) {
            Text(title)
                .font(.system(size: S.Group.titleSize))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: S.Group.subtitleSize))
                    .foregroundStyle(C.secondary)
            }
        }
    }
}

/// The quiet grey icon square.
private struct SettingsIcon: View {
    let glyph: SettingsGlyph.Kind

    var body: some View {
        SettingsGlyph(kind: glyph)
            .stroke(C.text, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .frame(width: S.Group.glyph, height: S.Group.glyph)
            .frame(width: S.Group.icon, height: S.Group.icon)
            .background(C.iconFill, in: .rect(cornerRadius: S.Group.iconRadius))
    }
}

/// A setting that is only a switch, in the accent colour (0.38.0). `hint`: the text under its box.
struct SettingsSwitchCell: View {
    let title: String
    let hint: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn)
            .font(.system(size: S.Group.titleSize))
            .tint(AppAccent.color)
            .accessibilityHint(hint)
            .padding(.horizontal, S.Group.padding)
            .frame(minHeight: S.Group.cellHeight)
    }
}

/// A category: quiet grey icon square, title and subtitle, chevron.
struct SettingsCategoryCell: View {
    let glyph: SettingsGlyph.Kind
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: S.Group.gap) {
                SettingsIcon(glyph: glyph)
                SettingsCellText(title: title, subtitle: subtitle)
                Spacer(minLength: 0)
                SettingsChevron(colour: C.faint)
            }
            .padding(.horizontal, S.Group.padding)
            .frame(minHeight: S.Group.cellHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct SettingsFoot: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: S.Foot.size))
            .foregroundStyle(C.foot)
            .padding(.horizontal, S.Foot.side)
            .padding(.top, S.Foot.top)
    }
}

struct SettingsSectionTitle: View {
    let title: String
    var more: String?
    var onMore: (() -> Void)?

    init(title: String, more: String? = nil, onMore: (() -> Void)? = nil) {
        self.title = title
        self.more = more
        self.onMore = onMore
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: S.Section.size, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let more, let onMore {
                Button(action: onMore) {
                    Text(more)
                        .font(.system(size: S.Section.moreSize, weight: .medium))
                        .foregroundStyle(C.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, S.Section.side)
        .padding(.top, S.Section.gapAbove)
        .padding(.bottom, S.Section.gapBelow)
    }
}

/// A history song: tap plays it (with autoplay, as from Search).
struct SettingsSongRow: View {
    let entry: PlayHistory.Entry
    let number: Int?
    let player: Player
    let services: PageServices

    var body: some View {
        Button {
            player.playSingle(entry.song, context: SettingsStrings.listening)
        } label: {
            HStack(spacing: S.Row.gap) {
                if let number {
                    Text("\(number)")
                        .font(.system(size: S.Row.numberSize, weight: .semibold))
                        .foregroundStyle(C.secondary)
                        .frame(width: S.Row.numberWidth)
                }
                CoverArt(url: entry.artworkURL, size: S.Row.cover)
                    .clipShape(.rect(cornerRadius: S.Row.coverRadius))
                VStack(alignment: .leading, spacing: S.Row.artistGap) {
                    Text(entry.title)
                        .font(.system(size: S.Row.titleSize))
                        .lineLimit(1)
                    Text(entry.artist)
                        .font(.system(size: S.Row.artistSize))
                        .foregroundStyle(C.rowSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(SettingsStrings.plays(entry.playCount))
                    .font(.system(size: S.Row.countSize))
                    .foregroundStyle(C.secondary)
            }
            .padding(.horizontal, S.Row.side)
            .frame(height: S.Row.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .holdMenu(SongMenu(song: entry.song, context: SettingsStrings.listening, services: services))
        .linkAhead(entry.song.videoID)
    }
}

/// The 8 x 14 chevron (stroke 2).
struct SettingsChevron: View {
    let colour: Color

    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 1.5, y: 1.5))
            p.addLine(to: CGPoint(x: 6.5, y: 7))
            p.addLine(to: CGPoint(x: 1.5, y: 12.5))
        }
        .stroke(colour, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        .frame(width: S.Group.chevronWidth, height: S.Group.chevronHeight)
        .accessibilityHidden(true)
    }
}

/// The category glyphs, drawn in a 24 x 24 box as in the demo.
struct SettingsGlyph: Shape {
    enum Kind { case play, brush, disk }
    let kind: Kind

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var p = Path()
        switch kind {
        case .play:
            p.move(to: pt(7, 4.5))
            p.addLine(to: pt(19, 12))
            p.addLine(to: pt(7, 19.5))
            p.closeSubpath()
        case .brush:
            p.addEllipse(in: CGRect(origin: pt(3.5, 3.5), size: CGSize(width: 17 * s, height: 17 * s)))
            p.addEllipse(in: CGRect(origin: pt(9, 9), size: CGSize(width: 6 * s, height: 6 * s)))
        case .disk:
            p.addRoundedRect(in: CGRect(origin: pt(4, 5), size: CGSize(width: 16 * s, height: 14 * s)),
                             cornerSize: CGSize(width: 3 * s, height: 3 * s))
            p.move(to: pt(4, 13))
            p.addLine(to: pt(20, 13))
        }
        return p
    }
}

extension PlayHistory {
    /// The history as `ListeningStats` input.
    var listeningSongs: [ListeningStats.Song] {
        entries.map { ListeningStats.Song(id: $0.videoID, artist: $0.artist, playCount: $0.playCount, lastPlayed: $0.lastPlayed) }
    }
}
