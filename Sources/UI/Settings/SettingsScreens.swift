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
    let services: PageServices
    let onOpen: (AppRoute) -> Void
    let onBack: () -> Void

    private var cache: AppCache.Usage { .shared }

    var body: some View {
        SettingsPage(title: SettingsStrings.title, onBack: onBack) {
            profile

            listeningCard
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
                                     subtitle: WeeklyBackup.shared.problem == .folder
                                         ? BackupStrings.weeklyStopped : SettingsStrings.cacheLine(cache.text)) {
                    onOpen(.settingsStorage)
                }
                SettingsDivider()
                SettingsCategoryCell(glyph: .incoming, title: ImportStrings.title, subtitle: importLine) {
                    onOpen(.importMusic)
                    // Back leads to the page where everything starts.
                    if let running = services.imports.current { onOpen(.importJob(running.id)) }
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
        // Your listening opens with its numbers.
        .task { await services.stats.refresh() }
    }

    /// The own name and photo (0.53.0) and the email (0.54.0): a tap opens the account.
    private var profile: some View {
        let name = Profile.shared.name
        return Button { onOpen(.account) } label: {
            VStack(spacing: 0) {
                ProfilePicture(size: S.Avatar.size, letterSize: S.Avatar.letterSize)
                    .accessibilityHidden(true)
                Text(name ?? ProfileStrings.addName)
                    .font(.system(size: S.Avatar.nameSize, weight: .semibold))
                    .tracking(-0.2)
                    .lineLimit(1)
                    .frame(height: S.Avatar.nameLineHeight)
                    .padding(.top, S.Avatar.nameGap)
                Text(Account.shared.person?.email ?? "")
                    .font(.system(size: S.Avatar.captionSize))
                    .foregroundStyle(C.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.top, S.Avatar.captionGap)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, S.Group.side)
        .frame(maxWidth: .infinity)
    }

    private var importLine: String {
        services.imports.current.map { ImportStrings.findingLine(done: $0.done, of: $0.songs.count) } ?? ImportStrings.settingsSub
    }

    private var listeningCard: some View {
        let edition = services.stats.edition, report = edition?.reports[.allTime]
        let name = report?.artists.byPlays.first.flatMap { edition?.book.artists[$0.item].name }
        // Blank for the moment it takes to count.
        let line = report.map { name == nil ? SettingsStrings.cardEmptyLine : SettingsStrings.cardLine(plays: $0.plays, songs: $0.songs.count) }
        return Button { onOpen(.settingsListening) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(SettingsStrings.cardLabel)
                    .font(.system(size: S.Card.labelSize, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(C.cardLabel)
                Text(name ?? (report == nil ? " " : SettingsStrings.cardEmptyName))
                    .font(.system(size: S.Card.nameSize, weight: .bold))
                    .tracking(-0.3)
                    .lineLimit(1)
                    .padding(.top, S.Card.nameGap)
                Text(line ?? " ")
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

// MARK: - Playback

/// Autoplay and Crossfade (0.38.0), the same switches as in the queue, and Even volume (0.44.0).
struct PlaybackSettingsScreen: View {
    let player: Player
    let onBack: () -> Void

    @AppStorage(PlaybackSettings.autoplayKey) private var autoplay = true
    @AppStorage(PlaybackSettings.crossfadeKey) private var crossfade = false
    @AppStorage(PlaybackSettings.djKey) private var dj = true
    @AppStorage(PlaybackSettings.evenVolumeKey) private var evenVolume = true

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
                            SettingsDivider()
                            SettingsSwitchCell(title: SettingsStrings.dj, hint: SettingsStrings.djFoot, isOn: $dj)
                        }
                        .transition(.opacity)
                    }
                }
                SettingsFoot(text: crossfade && dj ? SettingsStrings.djFoot : SettingsStrings.crossfadeFoot)
            }
            .animation(.smooth(duration: S.Playback.openDuration), value: crossfade)
            .padding(.top, S.Group.gapAbove)

            VStack(alignment: .leading, spacing: 0) {
                SettingsGroup {
                    SettingsSwitchCell(title: SettingsStrings.evenVolume, hint: SettingsStrings.evenVolumeFoot, isOn: $evenVolume)
                }
                SettingsFoot(text: SettingsStrings.evenVolumeFoot)
            }
            .animation(.smooth(duration: S.Playback.openDuration), value: crossfade)
            .padding(.top, S.Group.gapAbove)
            .onChange(of: evenVolume) { player.evenVolumeChanged() }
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
            MovingCoverSection()
                .padding(.top, S.Group.gapAbove)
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

/// Moving covers on or off, what the player looks like below the cover (0.47.0, `49-2-full-screen.html`), and
/// only while moving covers are on, what they do behind lyrics and queue (0.46.0, `46-5-setting.html`).
private struct MovingCoverSection: View {
    @AppStorage(MovingCoverSettings.isOnKey) private var isOn = true
    @AppStorage(MovingCoverSettings.styleKey) private var style = MovingCoverStyle.soft
    @AppStorage(PlayerLook.key) private var look = PlayerLook.standard

    /// Only a moving cover can fill the screen.
    private var shownLook: PlayerLook { !isOn && look == .full ? .glass : look }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup {
                SettingsSwitchCell(title: SettingsStrings.movingCovers, hint: SettingsStrings.movingCoversFoot, isOn: $isOn)
            }
            SettingsFoot(text: SettingsStrings.movingCoversFoot)
            VStack(alignment: .leading, spacing: 0) {
                SettingsGroupLabel(text: SettingsStrings.look)
                SettingsGroup {
                    row(.colour, SettingsStrings.lookColour, SettingsStrings.lookColourSub)
                    SettingsDivider()
                    row(.glass, SettingsStrings.lookGlass, SettingsStrings.lookGlassSub)
                    if isOn {
                        VStack(spacing: 0) {
                            SettingsDivider()
                            row(.full, SettingsStrings.lookFull, SettingsStrings.lookFullSub)
                        }
                        .transition(.opacity)
                    }
                }
            }
            .padding(.top, S.Group.gapAbove)
            if isOn {
                VStack(alignment: .leading, spacing: 0) {
                    SettingsGroupLabel(text: SettingsStrings.movingBehind)
                    SettingsGroup {
                        row(.soft, SettingsStrings.movingSoft, SettingsStrings.movingSoftSub)
                        SettingsDivider()
                        row(.vivid, SettingsStrings.movingVivid, SettingsStrings.movingVividSub)
                        SettingsDivider()
                        row(.still, SettingsStrings.movingStill, SettingsStrings.movingStillSub)
                    }
                }
                .padding(.top, S.Group.gapAbove)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: S.Playback.openDuration), value: isOn)
        .onChange(of: isOn) {
            guard !isOn else { return }
            Task { await MovingCovers.shared.stopLoading() }
        }
    }

    private func row(_ choice: PlayerLook, _ title: String, _ subtitle: String) -> some View {
        SettingsChoiceRow(title: title, subtitle: subtitle, isChosen: shownLook == choice) { look = choice }
    }

    private func row(_ choice: MovingCoverStyle, _ title: String, _ subtitle: String) -> some View {
        SettingsChoiceRow(title: title, subtitle: subtitle, isChosen: style == choice) { style = choice }
    }
}

/// One of several choices, with a check at the chosen one.
private struct SettingsChoiceRow: View {
    let title: String
    let subtitle: String
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: S.Group.gap) {
                SettingsCellText(title: title, subtitle: subtitle)
                Spacer(minLength: 0)
                if isChosen {
                    SymbolIcon(name: AppSymbol.check, width: S.Group.checkWidth)
                        .foregroundStyle(AppAccent.color)
                }
            }
            .padding(.horizontal, S.Group.padding)
            .frame(minHeight: S.Group.tallCellHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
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
                WeeklyBackupSection(backup: backup)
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

/// A number with its name: "1,248 plays".
struct SettingsStatTile: View {
    let value: String
    let label: String

    var body: some View {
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
    let glyph: SettingsGlyph

    var body: some View {
        SymbolIcon(name: glyph.symbol, width: glyph.width)
            .foregroundStyle(C.text)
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
    let glyph: SettingsGlyph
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

/// The 8 x 14 chevron (stroke 2).
struct SettingsChevron: View {
    let colour: Color

    var body: some View {
        SymbolIcon(name: AppSymbol.open, width: S.Group.chevronWidth, weight: S.Group.chevronWeight)
            .foregroundStyle(colour)
            .frame(width: S.Group.chevronBoxWidth, height: S.Group.chevronBoxHeight)
    }
}

/// The categories' signs: Apple's, filled (0.41.0), each with its drawn width.
enum SettingsGlyph {
    case play, brush, disk, incoming

    var symbol: String {
        switch self {
        case .play: AppSymbol.play
        case .brush: AppSymbol.brush
        case .disk: AppSymbol.disk
        case .incoming: AppSymbol.incoming
        }
    }

    var width: CGFloat {
        switch self {
        case .play: 13.5
        case .brush: 17
        case .disk: 19
        case .incoming: 16
        }
    }
}
