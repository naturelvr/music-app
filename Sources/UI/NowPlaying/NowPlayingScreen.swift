import AVKit
import Combine
import SwiftUI
import UIKit

/// Full-screen Now Playing: `design/player-0.35/SPEC.md` (0.35.0), the rest `design/NowPlaying-values.md`.
/// Every element sits at its absolute position on the 402 x 874 pt screen (from the screen's
/// top-left, not the safe area), exactly as in the mockup.
struct NowPlayingScreen: View {
    let player: Player
    let metrics: Metrics
    /// Shared with Search: liked here shows liked there and back.
    let likes: LikedSongs
    /// The playlist picker the "..." menu opens (0.16.0).
    let playlists: Playlists
    let sheets: PlaylistSheets
    /// Lyrics of the song playing (0.17.0), fetched when the song starts.
    let lyrics: LyricsService
    /// The "..." menu; its pages open on the tab below (0.25.0).
    let services: PageServices

    private typealias V = NowPlayingValues
    private typealias L = LyricsValues

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var visible = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var cover: UIImage?
    /// The same cover, already blurred: shown over it while lyrics are open.
    @State private var softCover: UIImage?
    @State private var palette = CoverPalette.fallback
    /// The song's name on screen: the old one until it has faded out (0.37.1).
    @State private var shownName: SongName?
    @State private var nameOpacity: Double = 1
    /// What is open in the player: the lyrics (0.17.0) or the queue (0.36.0). The header is the same.
    @State private var panel: PlayerPanel?
    /// Going from one to the other: the new one comes in without a wait.
    @State private var switchingPanels = false
    /// The queue was scrolled down.
    @State private var queueHidesControls = false
    /// While lyrics are open the controls hide after 4 s without a touch (synced lyrics, playing).
    @State private var controlsShown = true
    @State private var controlsTouch = 0
    /// Debug: live readout of the drift conditions (toggle on the debug screen).
    @AppStorage(DriftDiagnostics.overlayKey) private var showDriftDiagnostics = false

    /// Artist, times, progress and lit buttons: one bright colour from the cover (0.35.0).
    private var highlight: CoverHighlight { palette.highlight }

    private var lyricsOpen: Bool { panel == .lyrics }
    private var queueOpen: Bool { panel == .queue }
    /// The small cover and the song's name at the top.
    private var headerOpen: Bool { panel != nil }

    private var entryID: UUID? { player.currentEntry?.id }

    private struct SongName: Equatable {
        let entryID: UUID?
        let title: String
        let artist: String
        let isExplicit: Bool
    }

    private var currentName: SongName {
        let song = player.nowPlaying
        return SongName(entryID: entryID, title: song?.title ?? player.currentEntry?.title ?? "",
                        artist: song?.artist ?? "", isExplicit: song?.isExplicit == true)
    }

    /// Somebody can see the player: song changes are animated.
    private var isSeen: Bool { visible && scenePhase == .active }
    private var isPlaying: Bool { player.state == .playing }
    /// Pause icon while playing or about to (buffering, extracting); play icon otherwise.
    private var showsPause: Bool { [.playing, .buffering, .resolving].contains(player.state) }

    var body: some View {
        let _ = recordDriftConditions()
        ZStack(alignment: .topLeading) {
            V.Colours.screenBase

            NowPlayingBackground(
                running: isPlaying && visible && scenePhase == .active && !lowPower && !reduceMotion,
                reduceMotion: reduceMotion,
                palette: palette)

            coverView
            if lyricsOpen {
                LyricsPanel(player: player, service: lyrics,
                            running: isPlaying && visible && scenePhase == .active,
                            controlsShown: controlsShown, reduceMotion: reduceMotion, onTouch: scrolledLyrics,
                            onToggleControls: toggleControls)
                    .transition(panelTransition)
            }
            if queueOpen {
                QueuePanel(player: player, highlight: highlight, onControlsHidden: { queueHidesControls = $0 })
                    .transition(panelTransition)
            }
            topLine
            smallCover
            titleBlock
            songActions
            Group {
                ProgressScrubber(player: player, highlight: highlight.bright.color)
                transportRow
                bottomRow
            }
            .opacity(controlsVisible ? 1 : 0)
            // Scrolling the queue slides them out; with the lyrics they only fade.
            .offset(y: queueOpen && !controlsVisible && !reduceMotion ? QueueValues.List.controlsShift : 0)
            .allowsHitTesting(controlsVisible)
            .simultaneousGesture(TapGesture().onEnded { touchedLyrics() })
            .animation(controlsAnimation, value: controlsVisible)
            if showDriftDiagnostics {
                DriftDiagnosticsOverlay().offset(x: 14, y: 120)
            }
            if case let .pick(songs, source) = sheets.sheet {
                DragSheet(
                    name: "Playlist picker",
                    frame: CGRect(x: 0, y: MyPlaylistValues.AddSheet.top, width: V.canvasWidth,
                                  height: MyPlaylistValues.AddSheet.height),
                    scrim: MyPlaylistValues.Picker.scrim,
                    closeRequest: sheets.closeRequest,
                    excluded: { _ in false },
                    onClosed: { sheets.closed() },
                    content: AnyView(PlaylistPickerSheet(songs: songs, source: source, playlists: playlists,
                                                         likes: likes, metrics: metrics,
                                                         onClose: { sheets.requestClose() },
                                                         onNewPlaylist: {
                                                             sheets.replace(with: .create(songs: songs, source: source))
                                                         })))
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .transition(.identity)
            }
            if case let .create(songs, source) = sheets.sheet {
                NewPlaylistForSongsSheet(songs: songs, source: source, playlists: playlists, metrics: metrics,
                                         sheets: sheets)
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .ignoresSafeArea(.keyboard)
                    .transition(.identity)
            }
        }
        .frame(width: V.canvasWidth, height: V.canvasHeight, alignment: .topLeading)
        .clipped()
        // 0.22.0 (2d): no own swipe-down any more; Now Playing opens with iOS's zoom from the mini
        // player (RootView), and iOS's own swipe down shrinks it back (Nikola's choice, 21 Dec).
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear {
            shownName = currentName
            nameOpacity = 1
            visible = true
            reopenLyricsIfNeeded()
        }
        .onDisappear {
            visible = false
            // A picker opened here goes with Now Playing (it must not reappear on the page below).
            if sheets.sheet != nil { sheets.dismissNow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: player.nowPlaying?.artworkURL) { await loadCover() }
        .onChange(of: currentName) { old, new in changeName(from: old, to: new) }
        // The next cover's file is there before the song changes, so it blends in with the name (0.37.1).
        .task(id: entryID) {
            try? await Task.sleep(for: .seconds(V.Motion.nextCoverAfter))
            guard !Task.isCancelled, isSeen, let url = player.nextSong?.artworkURL else { return }
            await ArtworkLoader.shared.prefetch(url, pixels: V.Cover.requestPixels)
        }
        // Controls hide 4 s after the last touch while lyrics are open, synced and playing.
        .task(id: ControlsTimer(touch: controlsTouch, open: lyricsOpen, playing: isPlaying, synced: lyricsSynced)) {
            guard lyricsOpen, isPlaying, lyricsSynced else {
                if !controlsShown { controlsShown = true }
                return
            }
            try? await Task.sleep(for: .seconds(L.Timing.controlsHide))
            guard !Task.isCancelled else { return }
            controlsShown = false
        }
    }

    // MARK: Lyrics (0.17.0)

    private struct ControlsTimer: Hashable {
        let touch: Int
        let open: Bool
        let playing: Bool
        let synced: Bool
    }

    private var controlsVisible: Bool {
        switch panel {
        case .lyrics: controlsShown
        case .queue: !queueHidesControls
        case nil: true
        }
    }

    private var controlsAnimation: Animation {
        guard queueOpen else { return .easeInOut(duration: L.Timing.controlsFade) }
        return controlsVisible ? .easeOut(duration: QueueValues.List.showDuration)
                               : .easeIn(duration: QueueValues.List.hideDuration)
    }

    /// The current song's lyrics are loaded and timed (plain text and "no lyrics" keep the controls).
    private var lyricsSynced: Bool {
        guard lyrics.videoID == player.nowPlaying?.videoID, case let .loaded(found) = lyrics.status else { return false }
        return found.sync != .plain
    }

    /// Looked for and not found (while loading or after a failure the button stays on).
    private var noLyrics: Bool {
        lyrics.videoID == player.nowPlaying?.videoID && lyrics.status == .none
    }

    private func touchedLyrics() {
        controlsTouch += 1
        if !controlsShown { controlsShown = true }
    }

    /// Scrolling the lyrics by hand keeps full screen (controls hidden) as it is; with the controls
    /// showing, their 4 s start again.
    private func scrolledLyrics() {
        if controlsShown { controlsTouch += 1 }
    }

    /// Name, artist, star and dots move as one piece with this spring.
    private var slide: Animation {
        .spring(response: L.Motion.slideResponse, dampingFraction: L.Motion.slideDamping)
    }

    /// Lyrics and queue come in after a short wait and leave first; from one to the other, no wait.
    private var panelTransition: AnyTransition {
        .asymmetric(
            insertion: AnyTransition.opacity.animation(.easeOut(duration: L.Motion.linesIn)
                .delay(switchingPanels ? 0 : L.Motion.linesDelay)),
            removal: AnyTransition.opacity.animation(.easeOut(duration: L.Motion.linesOut)))
    }

    private func toggleLyrics() { show(lyricsOpen ? nil : .lyrics) }
    private func toggleQueue() { show(queueOpen ? nil : .queue) }

    private func show(_ next: PlayerPanel?) {
        controlsShown = true
        controlsTouch += 1
        queueHidesControls = false
        switchingPanels = panel != nil && next != nil
        withAnimation(slide) { panel = next }
        lyrics.viewOpen = next == .lyrics
    }

    /// A tap on the lyrics outside the words: controls off, or on (and their 4 s start again).
    private func toggleControls() {
        if controlsShown {
            controlsShown = false
        } else {
            touchedLyrics()
        }
    }

    /// Now Playing opened while the lyrics view was left open: it slides in with the big cover,
    /// then moves into lyrics (as in Nikola's recording).
    private func reopenLyricsIfNeeded() {
        guard lyrics.viewOpen, panel == nil else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(L.Motion.reopenDelay))
            guard visible, lyrics.viewOpen, panel == nil else { return }
            show(.lyrics)
        }
    }

    /// The small cover of the lyrics and queue header: fades in place, never moves or grows.
    private var smallCover: some View {
        ZStack {
            V.Colours.screenBase
            BlendingCover(image: cover, blends: isSeen)
        }
        .frame(width: L.Thumbnail.size, height: L.Thumbnail.size)
        .clipShape(.rect(cornerRadius: L.Thumbnail.cornerRadius))
        .opacity(headerOpen ? 1 : 0)
        .animation(.easeInOut(duration: L.Motion.thumbnailFade), value: headerOpen)
        .offset(x: L.Thumbnail.x, y: L.Thumbnail.y)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Debug readout: the exact values the drift gate uses.
    private func recordDriftConditions() {
        let d = DriftDiagnostics.shared
        d.playerState = ".\(player.state)"
        d.iconShowsPause = showsPause
        d.visible = visible
        d.scenePhase = switch scenePhase {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "unknown"
        }
        d.lowPower = lowPower
        d.reduceMotion = reduceMotion
    }

    // MARK: Cover

    private var coverView: some View {
        BlendingCover(image: cover, blends: isSeen)
            .frame(width: V.Cover.width, height: V.Cover.height)
            .overlay {
                // Lyrics or queue open: blurred and darkened into the background. The blurred picture is made
                // once per song (`CoverSoftener`), so opening only fades it in.
                BlendingCover(image: softCover, blends: isSeen, interpolation: .high)
                    .colorMultiply(Color(white: L.Cover.brightness))
                    .opacity(headerOpen ? 1 : 0)
                    .animation(headerOpen ? .linear(duration: L.Motion.blurIn) : .easeInOut(duration: L.Motion.blurOut),
                               value: headerOpen)
            }
            .clipped()
            .mask {
                LinearGradient(stops: [.init(color: .black, location: V.Cover.fadeStart),
                                       .init(color: .clear, location: V.Cover.fadeEnd)],
                               startPoint: .top, endPoint: .bottom)
            }
            .offset(x: V.Cover.x, y: V.Cover.y)
            .accessibilityHidden(true)
    }

    /// Loads the art at 1620 px, then the colours. Keeps the old art until the new one is there.
    private func loadCover() async {
        guard let song = player.nowPlaying, let url = song.artworkURL else {
            cover = nil
            softCover = nil
            palette = .fallback
            return
        }
        guard let image = await ArtworkLoader.shared.image(for: url, pixels: V.Cover.requestPixels),
              !Task.isCancelled else {
            if !Task.isCancelled {
                cover = nil
                softCover = nil
                palette = .fallback
                metrics.recordQueueEvent("Cover art \(song.videoID): failed to load, fallback colours")
            }
            return
        }
        let (analysis, soft) = await Task.detached(priority: .userInitiated) {
            (CoverColourExtractor.analyse(image), CoverSoftener.soften(image, blurShare: LyricsValues.Cover.blurShare))
        }.value
        guard !Task.isCancelled else { return }
        cover = image
        softCover = soft
        palette = analysis.palette

        // Cover test (debug log): delivered size, original size, letterbox rows, colours.
        let original = await CoverArtProbe.originalSize(of: url)
        guard !Task.isCancelled else { return }
        let delivered = image.cgImage.map { "\($0.width)x\($0.height)" } ?? "?"
        let originalText = original.map { "\($0.width)x\($0.height)" } ?? "unknown"
        let bars = analysis.darkRowsTop + analysis.darkRowsBottom > 0
            ? "black rows top \(analysis.darkRowsTop)/64, bottom \(analysis.darkRowsBottom)/64"
            : "no black bars"
        let colours = analysis.fallbackReason.map { "fallback colours (\($0))" }
            ?? "\(analysis.distinctFound) distinct colour(s)\(analysis.lowColour ? ", low-colour art (kept desaturated)" : "")"
        let share = String(format: "colour share %.1f%% (limit %.0f%%)", analysis.colourShare * 100,
                           NowPlayingValues.CoverColours.lowColourShare * 100)
        metrics.recordQueueEvent("Cover art \(song.videoID): got \(delivered) px (asked 1620), original \(originalText), \(bars), \(colours), \(share), host \(url.host ?? "?")")
    }

    // MARK: Top line

    /// In place of the close button (0.35.0): a tap closes the player, also with lyrics open.
    private var topLine: some View {
        let t = V.TopLine.self
        return Button { dismiss() } label: {
            Capsule()
                .fill(V.Colours.topLine)
                .frame(width: t.width, height: t.height)
                .frame(width: t.hitWidth, height: t.hitHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "nowPlaying.close", defaultValue: "Close player"))
        .offset(x: t.centreX - t.hitWidth / 2, y: t.centreY - t.hitHeight / 2)
    }

    // MARK: Title, artist, star, dots

    /// Another song: the old name fades out, then the new one in. The same song's name only got
    /// complete: shown at once.
    private func changeName(from old: SongName, to new: SongName) {
        guard isSeen, old.entryID != new.entryID else {
            // While the old name fades out, the end of the fade takes the newest one.
            if nameOpacity == 1 || !isSeen {
                shownName = new
                nameOpacity = 1
            }
            return
        }
        guard nameOpacity > 0 else { return }
        withAnimation(.easeIn(duration: V.Motion.nameOut)) {
            nameOpacity = 0
        } completion: {
            shownName = currentName
            withAnimation(.easeOut(duration: V.Motion.nameIn)) { nameOpacity = 1 }
        }
    }

    /// One block that slides between its place on the player and the header over lyrics and queue (0.35.0).
    private var titleBlock: some View {
        let name = shownName ?? currentName
        return ZStack(alignment: .topLeading) {
            Text(name.title)
                .font(.system(size: V.SongTitle.fontSize, weight: V.SongTitle.fontWeight))
                .foregroundStyle(V.Colours.textMain)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: V.SongTitle.width, height: V.SongTitle.lineHeight, alignment: .leading)
                .scaleEffect(headerOpen ? L.Header.titleScale : 1, anchor: .topLeading)

            HStack(spacing: V.ArtistRow.badgeGap) {
                if name.isExplicit {
                    Text(V.ExplicitBadge.letter)
                        .font(.system(size: V.ExplicitBadge.fontSize, weight: V.ExplicitBadge.fontWeight))
                        .foregroundStyle(V.Colours.explicitBadgeLetter)
                        .frame(width: V.ExplicitBadge.size, height: V.ExplicitBadge.size)
                        .background(V.Colours.explicitBadgeFill, in: .rect(cornerRadius: V.ExplicitBadge.cornerRadius))
                        .accessibilityLabel("Explicit")
                }
                // 0.18.0: tapping the name opens the artist page (Now Playing closes).
                Text(name.artist)
                    .font(.system(size: V.ArtistRow.fontSize, weight: V.ArtistRow.fontWeight))
                    .foregroundStyle(highlight.bright.color.opacity(V.ArtistRow.opacity))
                    .animation(.easeInOut(duration: V.Motion.highlightFade), value: highlight)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentShape(.rect)
                    .onTapGesture { goToArtist() }
                    .accessibilityAddTraits(.isButton)
            }
            .frame(width: headerOpen ? L.Header.artistWidth : V.ArtistRow.width, height: V.ArtistRow.lineHeight,
                   alignment: .leading)
            .offset(y: headerOpen ? L.Header.artistDY : V.ArtistRow.y - V.SongTitle.y)
        }
        .opacity(nameOpacity)
        .offset(x: headerOpen ? L.Header.x : V.SongTitle.x, y: headerOpen ? L.Header.titleY : V.SongTitle.y)
        .animation(reduceMotion ? nil : slide, value: headerOpen)
    }

    private var songActions: some View {
        let a = V.Actions.self
        let song = player.nowPlaying
        let liked = song.map { likes.isLiked($0.videoID) } ?? false
        return ZStack(alignment: .topLeading) {
            Button {
                if let song { services.like(song) }
            } label: {
                LikeStar(liked: liked, width: a.starWidth, colour: V.Colours.transportIcons,
                         likedColour: V.Colours.transportIcons)
                    // A new song brings its own star, without the pop.
                    .id(song?.videoID)
                    .transition(.identity)
                    .frame(width: a.hitSize, height: a.hitSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(song == nil) // the test-song placeholder can't be liked
            .accessibilityLabel(liked ? String(localized: "nowPlaying.unlike", defaultValue: "Remove from Liked songs")
                                      : String(localized: "nowPlaying.like", defaultValue: "Add to Liked songs"))
            .offset(x: a.starX - a.hitSize / 2)

            // The dots are drawn under the menu, so they slide exactly with the star.
            SymbolIcon(name: AppSymbol.more, width: a.dotsWidth)
                .foregroundStyle(V.Colours.transportIcons)
                .frame(width: a.hitSize, height: a.hitSize)
                .overlay {
                    Menu {
                        if let song {
                            SongMenu(song: song, context: "Now Playing", place: .nowPlaying, services: services)
                        }
                        SleepTimerMenu(player: player)
                    } label: {
                        Color.clear
                            .frame(width: a.hitSize, height: a.hitSize)
                            .contentShape(.rect)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .disabled(song == nil)
                    .accessibilityLabel("More options")
                }
                .offset(x: a.dotsX - a.hitSize / 2)
        }
        .offset(y: (headerOpen ? L.Header.actionsY : a.centreY) - a.hitSize / 2)
        .animation(reduceMotion ? nil : slide, value: headerOpen)
    }

    // MARK: Transport

    /// In play's place when the song failed (0.26.0). Where trying again can't help (not available,
    /// YouTube's pause already tried once): play, dimmed and off.
    private var retryButton: some View {
        let t = V.Transport.self
        return Button { player.playPauseTapped() } label: {
            Group {
                if player.canRetry {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: t.retryIconSize, weight: .medium))
                } else {
                    SymbolIcon(name: AppSymbol.play, width: t.playWidth)
                        .offset(x: t.playShift)
                        .opacity(t.offOpacity)
                }
            }
            .foregroundStyle(V.Colours.transportIcons)
            .frame(width: t.hitWidth, height: t.hitHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!player.canRetry)
        .accessibilityLabel(PlaybackStrings.retry)
    }

    private var transportRow: some View {
        let t = V.Transport.self
        let y = t.centreY - t.hitHeight / 2
        return Group {
            PlayerControlButton(label: QueueStrings.previous, dips: true) { player.previous() } icon: {
                SymbolIcon(name: AppSymbol.previous, width: t.skipWidth)
            }
            .offset(x: t.previousX - t.hitWidth / 2, y: y)

            Group {
                if player.problem != nil {
                    retryButton
                } else {
                    PlayerControlButton(label: showsPause ? QueueStrings.pause : QueueStrings.play) {
                        player.playPauseTapped()
                    } icon: {
                        ZStack {
                            SymbolIcon(name: AppSymbol.pause, width: t.pauseWidth)
                                .swapped(in: showsPause)
                            SymbolIcon(name: AppSymbol.play, width: t.playWidth)
                                .offset(x: t.playShift)
                                .swapped(in: !showsPause)
                        }
                    }
                }
            }
            .offset(x: t.playPauseX - t.hitWidth / 2, y: y)

            PlayerControlButton(label: QueueStrings.next, dips: true) { player.next() } icon: {
                SymbolIcon(name: AppSymbol.next, width: t.skipWidth)
            }
            .offset(x: t.nextX - t.hitWidth / 2, y: y)
        }
    }

    /// 0.18.0: the song's artist page on the tab below (RootView closes Now Playing).
    private func goToArtist() {
        guard let song = player.nowPlaying else { return }
        services.open(.artist(ArtistRef(id: song.artistID, name: song.artist, song: song)))
    }

    // MARK: Bottom row

    /// Lit while its page is open: a circle in the highlight colour, dark icon.
    private func panelIcon(_ name: String, width: CGFloat, open: Bool, dimmed: Bool = false) -> some View {
        let b = V.BottomRow.self
        return ZStack {
            Circle()
                .fill(highlight.bright.color)
                .frame(width: b.litSize, height: b.litSize)
                .opacity(open ? 1 : 0)
            SymbolIcon(name: name, width: width)
                .foregroundStyle(V.Colours.bottomIcons)
                .opacity(open ? 0 : dimmed ? b.noLyricsOpacity : 1)
            SymbolIcon(name: name, width: width)
                .foregroundStyle(highlight.ink.color)
                .opacity(open ? 1 : 0)
        }
        .animation(.easeInOut(duration: b.litFade), value: open)
        .animation(.easeInOut(duration: V.Motion.highlightFade), value: highlight)
        .frame(width: b.hitSize, height: b.hitSize)
        .contentShape(.rect)
    }

    private var bottomRow: some View {
        let b = V.BottomRow.self
        let y = b.centreY - b.hitSize / 2
        return Group {
            Button(action: toggleLyrics) {
                panelIcon(AppSymbol.lyrics, width: b.lyricsWidth, open: lyricsOpen, dimmed: noLyrics)
            }
            .buttonStyle(.plain)
            // Open stays closable: the next song may have none.
            .disabled(noLyrics && !lyricsOpen)
            .accessibilityLabel(String(localized: "nowPlaying.lyrics", defaultValue: "Lyrics"))
            .accessibilityAddTraits(lyricsOpen ? .isSelected : [])
            .offset(x: b.lyricsX - b.hitSize / 2, y: y)

            SymbolIcon(name: AppSymbol.device, width: b.outputWidth)
                .foregroundStyle(V.Colours.bottomIcons)
                .frame(width: b.hitSize, height: b.hitSize)
                .overlay { RoutePicker() } // the system's output picker, invisible, takes the tap
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Output device")
                .accessibilityAddTraits(.isButton)
                .offset(x: b.outputX - b.hitSize / 2, y: y)

            Button(action: toggleQueue) {
                panelIcon(AppSymbol.queue, width: b.queueWidth, open: queueOpen)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(QueueStrings.title)
            .accessibilityAddTraits(queueOpen ? .isSelected : [])
            .offset(x: b.queueX - b.hitSize / 2, y: y)
        }
    }
}

/// What can be open inside the player.
private enum PlayerPanel {
    case lyrics, queue
}

// MARK: - Pieces

/// The system output-device picker with its own icon made invisible; our SVG icon shows through.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .clear
        view.activeTintColor = .clear
        view.prioritizesVideoDevices = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Progress bar and times. Draggable (Nikola): thickens to 12 pt with a spring, fully round,
/// no knob, seeks on release. Polls the player twice a second, only while on screen.
struct ProgressScrubber: View {
    let player: Player
    /// Fill and times, from the cover (0.35.0).
    let highlight: Color

    private typealias P = NowPlayingValues.Progress
    private typealias T = NowPlayingValues.Times
    private typealias C = NowPlayingValues.Colours

    /// Fraction while dragging.
    @State private var dragFraction: Double?
    /// At a song change the bar glides to its new place (0.37.1). A box: written while drawing.
    @State private var glide = GlideBox()
    /// While it glides, the bar is drawn 60 times a second instead of twice.
    @State private var gliding = false
    /// After release, shown until the player has caught up, so the bar doesn't jump back.
    @State private var pendingSeek: (fraction: Double, at: Date)?

    var body: some View {
        TimelineView(.periodic(from: .now, by: gliding ? 1 / 60 : 0.5)) { context in
            // While the song loads: the length from the list.
            let duration = player.currentDuration ?? player.nowPlaying?.durationSeconds ?? 0
            let elapsed = player.elapsedSeconds
            let fraction = shownFraction(elapsed: elapsed, duration: duration, now: context.date)
            let shownSeconds = duration > 0 ? fraction * duration : elapsed
            let problem = player.problem
            let barFraction = dragFraction ?? glide.value.fraction(
                song: player.currentEntry?.id, live: fraction,
                now: Date.now.timeIntervalSinceReferenceDate, // the tick can be half a second old
                ease: { CubicBezier.value($0, x1: 0.4, y1: 0, x2: 0.2, y2: 1) })
            let height = dragFraction == nil ? P.height : P.draggingHeight
            let radius = dragFraction == nil ? P.cornerRadius : P.draggingCornerRadius

            ZStack(alignment: .topLeading) {
                // Bar: grows around its centre line (y 654 + 3.5).
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: radius).fill(C.progressTrack)
                    // Slides out from the left inside the bar: round at both ends from the first second.
                    RoundedRectangle(cornerRadius: radius).fill(highlight)
                        .offset(x: P.width * (barFraction - 1))
                }
                .frame(width: P.width, height: height)
                .clipShape(.rect(cornerRadius: radius))
                .frame(width: P.width, height: P.height) // keep the centre line
                .animation(.spring, value: dragFraction == nil)
                .frame(width: P.width, height: 44) // 44 pt touch target around the bar
                .contentShape(.rect)
                .gesture(scrub(duration: player.currentDuration ?? 0))
                .offset(x: P.x, y: P.y + P.height / 2 - 22)

                if player.showsLoading, problem == nil {
                    LoadingSweep().offset(x: P.x, y: P.y)
                }

                HStack {
                    if let problem {
                        Text(PlaybackStrings.sentence(problem))
                            .foregroundStyle(C.textMain)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    } else {
                        Text(formatLength(shownSeconds))
                    }
                    Spacer(minLength: 0)
                    if problem == nil {
                        Text("-" + formatLength(max(duration - shownSeconds.rounded(.down), 0)))
                    }
                }
                .font(.system(size: T.fontSize, weight: T.fontWeight))
                .foregroundStyle(highlight.opacity(T.opacity))
                .frame(width: NowPlayingValues.canvasWidth - T.leftX - T.rightInset, height: T.lineHeight)
                .offset(x: T.leftX, y: T.y)
                .allowsHitTesting(false)
            }
            .animation(.easeInOut(duration: NowPlayingValues.Motion.highlightFade), value: highlight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song position")
            .accessibilityValue(problem.map(PlaybackStrings.sentence) ?? "\(formatLength(shownSeconds)) of \(formatLength(duration))")
        }
        .task(id: player.currentEntry?.id) {
            gliding = true
            try? await Task.sleep(for: .seconds(ProgressGlide.duration + 0.05))
            if !Task.isCancelled { gliding = false }
        }
    }

    private final class GlideBox {
        var value = ProgressGlide()
    }

    private func shownFraction(elapsed: Double, duration: Double, now: Date) -> Double {
        if let dragFraction { return dragFraction }
        guard duration > 0 else { return 0 }
        let live = min(max(elapsed / duration, 0), 1)
        if let pending = pendingSeek, now.timeIntervalSince(pending.at) < 2, abs(live - pending.fraction) * duration > 1.5 {
            return pending.fraction
        }
        return live
    }

    private func scrub(duration: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard duration > 0 else { return }
                dragFraction = min(max(value.location.x / P.width, 0), 1)
            }
            .onEnded { value in
                guard duration > 0 else { dragFraction = nil; return }
                let fraction = Double(min(max(value.location.x / P.width, 0), 1))
                player.seek(to: fraction * duration)
                pendingSeek = (fraction, Date())
                dragFraction = nil
            }
    }
}
