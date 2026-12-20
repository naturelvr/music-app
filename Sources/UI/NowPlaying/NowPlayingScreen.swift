import AVKit
import Combine
import SwiftUI
import UIKit

/// Full-screen Now Playing, built 1:1 from `design/NowPlaying-values.md`.
/// Every element sits at its absolute position on the 402 x 874 pt screen (from the screen's
/// top-left, not the safe area), exactly as in the mockup.
struct NowPlayingScreen: View {
    let player: Player
    let metrics: Metrics
    /// Shared with Search: liked here shows liked there and back.
    let likes: LikedSongs
    /// "..." popover: Add to playlist (picker) and Add to Queue (0.16.0).
    let playlists: Playlists
    let sheets: PlaylistSheets
    /// Lyrics of the song playing (0.17.0), fetched when the song starts.
    let lyrics: LyricsService

    private typealias V = NowPlayingValues
    private typealias L = LyricsValues

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var visible = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var cover: UIImage?
    @State private var palette = CoverPalette.fallback
    @State private var showQueue = false
    @State private var showTimer = false
    /// The "..." popover (NowPlayingMenu board).
    @State private var menuShown = false
    /// Bumped to close a panel with its animation (X, a sleep timer choice); 0.14.3.
    @State private var queueCloseRequest = 0
    @State private var timerCloseRequest = 0
    /// Black scrim over Now Playing while the Queue sheet is open (0.14.2; debug "Queue glass").
    @AppStorage(QueueValues.Sheet.scrimPercentKey) private var scrimPercent = QueueValues.Sheet.scrimPercentDefault
    /// Swipe-down-to-close offset.
    @State private var dismissOffset: CGFloat = 0
    /// Lyrics view open (0.17.0, LyricsDemo).
    @State private var lyricsOpen = false
    /// While lyrics are open the controls hide after 4 s without a touch (synced lyrics, playing).
    @State private var controlsShown = true
    @State private var controlsTouch = 0
    /// Debug: live readout of the drift conditions (toggle on the debug screen).
    @AppStorage(DriftDiagnostics.overlayKey) private var showDriftDiagnostics = false

    /// Shown when the Player has no song (phase 1 test song "Les").
    private static let testTitle = "Les"

    private var entryID: UUID? { player.currentEntry?.id }
    private var title: String { player.nowPlaying?.title ?? player.currentEntry?.title ?? Self.testTitle }
    private var artist: String { player.nowPlaying?.artist ?? "" }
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
                            running: isPlaying && visible && scenePhase == .active && !showQueue,
                            controlsShown: controlsShown, reduceMotion: reduceMotion, onTouch: scrolledLyrics,
                            onToggleControls: toggleControls)
                    .transition(.opacity)
                // 0.17.2: above y 236 a drag closes Now Playing; the lyrics' scroll view starts below it,
                // so the two never compete for one drag.
                Color.clear
                    .frame(width: V.canvasWidth, height: L.Scroll.top)
                    .contentShape(.rect)
                    .gesture(dismissGesture)
            }
            topBar
            lyricsHeader
            titleBlock
                .opacity(lyricsOpen ? 0 : 1)
            addButton
            Group {
                ProgressScrubber(player: player)
                transportRow
                bottomRow
            }
            .opacity(controlsVisible ? 1 : 0)
            .allowsHitTesting(controlsVisible)
            .simultaneousGesture(TapGesture().onEnded { touchedLyrics() })
            .animation(.easeInOut(duration: L.Timing.controlsFade), value: controlsVisible)
            if showDriftDiagnostics {
                DriftDiagnosticsOverlay().offset(x: 14, y: 120)
            }
            if showQueue {
                // 0.14.3: scrim, panel and pull-to-close all in UIKit (`DragSheet`); the scrim is
                // under the panel, follows the pull, and a tap on it closes the sheet. The system
                // status bar is drawn by iOS above the app.
                DragSheet(
                    name: "Queue",
                    frame: CGRect(x: QueueValues.Sheet.x, y: QueueValues.Sheet.y,
                                  width: QueueValues.Sheet.width, height: QueueValues.Sheet.height),
                    scrim: Double(scrimPercent) / 100,
                    closeRequest: queueCloseRequest,
                    excluded: Self.queueHandleArea,
                    onClosed: { showTimer = false; showQueue = false },
                    content: AnyView(QueueSheetView(player: player, close: closeQueue, openTimer: { showTimer = true })))
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .transition(.identity)
            }
            if showTimer {
                DragSheet(
                    name: "Sleep timer",
                    frame: SleepTimerSheet.frame(active: player.sleepChoice != nil),
                    scrim: QueueValues.SleepTimer.dimAlpha,
                    closeRequest: timerCloseRequest,
                    excluded: { _ in false },
                    onClosed: { showTimer = false },
                    content: AnyView(SleepTimerSheet(player: player, close: closeTimer)))
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .transition(.identity)
            }
            if menuShown {
                Color.black.opacity(MyPlaylistValues.NowPlayingMenu.scrim)
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .contentShape(.rect)
                    .onTapGesture { closeMenu() }
                    .transition(.opacity)
                moreMenu
                    .offset(x: MyPlaylistValues.NowPlayingMenu.x, y: MyPlaylistValues.NowPlayingMenu.y)
                    .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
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
        .offset(y: dismissOffset)
        // While the Queue sheet or the sleep timer is open, their own gestures (list scroll, drag
        // handles) win; swipe-down-to-close of Now Playing is off.
        // Lyrics open: the lines (below y 236) scroll; a drag from the top area (its own layer above)
        // closes.
        .gesture(dismissGesture, including: showQueue || showTimer || menuShown || sheets.sheet != nil || lyricsOpen
                 ? .subviews : .all)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear {
            visible = true
            reopenLyricsIfNeeded()
            // A song menu's "Go to Queue" opened Now Playing: show the Queue sheet.
            if sheets.openQueueOnPlayer {
                sheets.openQueueOnPlayer = false
                showQueue = true
            }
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

    private var controlsVisible: Bool { !lyricsOpen || controlsShown }

    /// The current song's lyrics are loaded and timed (plain text and "no lyrics" keep the controls).
    private var lyricsSynced: Bool {
        guard lyrics.videoID == player.nowPlaying?.videoID, case let .loaded(found) = lyrics.status else { return false }
        return found.sync != .plain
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

    private func toggleLyrics() {
        controlsShown = true
        controlsTouch += 1
        withAnimation(.timingCurve(0.25, 0.1, 0.25, 1, duration: L.openDuration)) { lyricsOpen.toggle() }
        lyrics.viewOpen = lyricsOpen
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
        guard lyrics.viewOpen, !lyricsOpen else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(L.openDuration))
            guard visible, lyrics.viewOpen, !lyricsOpen else { return }
            controlsShown = true
            controlsTouch += 1
            withAnimation(.timingCurve(0.25, 0.1, 0.25, 1, duration: L.openDuration)) { lyricsOpen = true }
        }
    }

    /// Thumbnail, title and artist at the top while lyrics are open.
    private var lyricsHeader: some View {
        Group {
            ZStack {
                V.Colours.screenBase
                if let cover {
                    Image(uiImage: cover).resizable().scaledToFill()
                }
            }
            .frame(width: L.Thumbnail.size, height: L.Thumbnail.size)
            .clipShape(.rect(cornerRadius: L.Thumbnail.cornerRadius))
            .scaleEffect(lyricsOpen ? 1 : L.Thumbnail.closedScale, anchor: .topLeading)
            .offset(x: L.Thumbnail.x, y: L.Thumbnail.y)
            .accessibilityHidden(true)

            Text(title)
                .font(.system(size: V.SongTitle.fontSize, weight: V.SongTitle.fontWeight))
                .foregroundStyle(V.Colours.textMain)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: L.Header.width, height: V.SongTitle.lineHeight, alignment: .leading)
                .offset(x: L.Header.x, y: L.Header.titleY)

            Text(artist)
                .font(.system(size: V.ArtistRow.fontSize, weight: V.ArtistRow.fontWeight))
                .foregroundStyle(V.Colours.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: L.Header.width, height: V.ArtistRow.lineHeight, alignment: .leading)
                .offset(x: L.Header.x, y: L.Header.artistY)
        }
        .opacity(lyricsOpen ? 1 : 0)
        .allowsHitTesting(false)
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
        ZStack {
            if let cover {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: V.Cover.width, height: V.Cover.height)
        .clipped()
        // Lyrics open: blurred and darkened into the background (CSS blur(18px) brightness(.55)).
        .blur(radius: lyricsOpen ? L.Cover.blur : 0)
        .colorMultiply(Color(white: lyricsOpen ? L.Cover.brightness : 1))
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
            palette = .fallback
            return
        }
        guard let image = await ArtworkLoader.shared.image(for: url, pixels: V.Cover.requestPixels),
              !Task.isCancelled else {
            if !Task.isCancelled {
                cover = nil
                palette = .fallback
                metrics.recordQueueEvent("Cover art \(song.videoID): failed to load, fallback colours")
            }
            return
        }
        let analysis = await Task.detached(priority: .userInitiated) { CoverColourExtractor.analyse(image) }.value
        guard !Task.isCancelled else { return }
        cover = image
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

    // MARK: Top bar

    /// 0.14.3: the queue's context name, the same string as the Queue sheet's "Playing <context>"
    /// line (restored with the queue after relaunch). Empty queue: the old placeholder.
    private var contextTitle: String {
        guard player.currentEntry != nil, let context = player.context else { return V.ContextTitle.text }
        return QueueStrings.contextName(context.name)
    }

    private var topBar: some View {
        Group {
            GlassCircleButton(icon: V.Icon.chevronDown, iconSize: V.Close.iconSize, label: "Close player") {
                dismiss()
            }
            .offset(x: V.Close.x, y: V.Close.y)

            Text(contextTitle)
                .font(.system(size: V.ContextTitle.fontSize, weight: V.ContextTitle.fontWeight))
                .foregroundStyle(V.Colours.textMain)
                .lineLimit(1)
                .frame(width: V.ContextTitle.width, height: V.ContextTitle.height)
                .offset(x: V.ContextTitle.x, y: V.ContextTitle.y)

            GlassCircleButton(icon: V.Icon.more, iconSize: V.More.iconSize, label: "More options") {
                withAnimation(.easeOut(duration: 0.2)) { menuShown.toggle() }
            }
            .offset(x: V.More.x, y: V.More.y)
        }
    }

    // MARK: Title, artist, add

    private var titleBlock: some View {
        Group {
            Text(title)
                .font(.system(size: V.SongTitle.fontSize, weight: V.SongTitle.fontWeight))
                .foregroundStyle(V.Colours.textMain)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: V.SongTitle.width, height: V.SongTitle.lineHeight, alignment: .leading)
                .offset(x: V.SongTitle.x, y: V.SongTitle.y)

            HStack(spacing: V.ArtistRow.badgeGap) {
                // The E badge needs an explicit flag; search results don't carry one yet.
                // 0.18.0: tapping the name opens the artist page (Now Playing closes).
                Text(artist)
                    .font(.system(size: V.ArtistRow.fontSize, weight: V.ArtistRow.fontWeight))
                    .foregroundStyle(V.Colours.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentShape(.rect)
                    .onTapGesture { goToArtist() }
                    .accessibilityAddTraits(.isButton)
            }
            .frame(width: V.ArtistRow.width, height: V.ArtistRow.lineHeight, alignment: .leading)
            .offset(x: V.ArtistRow.x, y: V.ArtistRow.y)
        }
    }

    private var addButton: some View {
        let song = player.nowPlaying
        let added = song.map { likes.isLiked($0.videoID) } ?? false
        return Button {
            if let song { likes.toggle(song) }
        } label: {
            Group {
                if added {
                    IconImage(name: V.Icon.added, width: V.AddButton.iconSize, height: V.AddButton.iconSize)
                        .foregroundStyle(V.Colours.addedCheck)
                } else {
                    IconImage(name: V.Icon.add, width: V.AddButton.iconSize, height: V.AddButton.iconSize)
                        .foregroundStyle(V.Colours.addIcon)
                }
            }
            .frame(width: V.AddButton.hitSize, height: V.AddButton.hitSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(song == nil) // the test-song placeholder can't be liked
        .accessibilityLabel(added ? String(localized: "nowPlaying.unlike", defaultValue: "Remove from Liked songs")
                                  : String(localized: "nowPlaying.like", defaultValue: "Add to Liked songs"))
        .offset(x: V.AddButton.x, y: lyricsOpen ? L.Like.openY : V.AddButton.y)
    }

    // MARK: Transport

    private var transportRow: some View {
        let t = V.Transport.self
        return Group {
            IconButton(icon: V.Icon.shuffle, width: t.shuffleIconWidth, height: t.shuffleIconHeight,
                       hitWidth: t.buttonSize, hitHeight: t.buttonSize,
                       colour: player.shuffle ? AppAccent.color : V.Colours.transportIcons,
                       label: QueueStrings.shuffle(on: player.shuffle)) { player.toggleShuffle() }
                .offset(x: t.shuffleX, y: t.y)

            IconButton(icon: V.Icon.previous, width: t.previousIconSize, height: t.previousIconSize,
                       hitWidth: t.buttonSize, hitHeight: t.buttonSize, colour: V.Colours.transportIcons,
                       label: QueueStrings.previous) { player.previous() }
                .offset(x: t.previousX, y: t.y)

            Group {
                if showsPause {
                    IconButton(icon: V.Icon.pause, width: t.pauseIconSize, height: t.pauseIconSize,
                               hitWidth: t.playPauseWidth, hitHeight: t.playPauseHeight,
                               colour: V.Colours.transportIcons, label: "Pause") { playPause() }
                } else {
                    IconButton(icon: V.Icon.play, width: t.playIconSize, height: t.playIconSize,
                               hitWidth: t.playPauseWidth, hitHeight: t.playPauseHeight,
                               colour: V.Colours.transportIcons, label: "Play") { playPause() }
                }
            }
            .offset(x: t.playPauseX, y: t.playPauseY)

            IconButton(icon: V.Icon.next, width: t.nextIconSize, height: t.nextIconSize,
                       hitWidth: t.buttonSize, hitHeight: t.buttonSize, colour: V.Colours.transportIcons,
                       label: QueueStrings.next) { player.next() }
                .offset(x: t.nextX, y: t.y)

            IconButton(icon: V.Icon.repeat, width: t.repeatIconSize, height: t.repeatIconSize,
                       hitWidth: t.buttonSize, hitHeight: t.buttonSize,
                       colour: player.repeatMode == .off ? V.Colours.transportIcons : AppAccent.color,
                       label: QueueStrings.repeatLabel(player.repeatMode)) { player.cycleRepeat() }
                .overlay {
                    if player.repeatMode == .one {
                        let r = QueueValues.RepeatOne.self
                        RepeatOneMark()
                            .stroke(AppAccent.color,
                                    style: StrokeStyle(lineWidth: r.line * t.repeatIconSize / r.grid,
                                                       lineCap: .round, lineJoin: .round))
                            .frame(width: t.repeatIconSize, height: t.repeatIconSize)
                            .allowsHitTesting(false)
                    }
                }
                .offset(x: t.repeatX, y: t.y)
        }
    }

    // MARK: "..." popover (0.16.0, NowPlayingMenu board)

    /// Two items as a simple list (Nikola fills more in deliberately later). 0.18.0: Go to album
    /// and Go to artist as a second row.
    private var moreMenu: some View {
        typealias M = MyPlaylistValues.NowPlayingMenu
        let items: [(title: String, icon: MenuIcon, action: () -> Void)] = [
            (MyPlaylistStrings.nowPlayingAddToPlaylist, .addToPlaylist, { menuAddToPlaylist() }),
            (MyPlaylistStrings.nowPlayingAddToQueue, .addToQueue, { menuAddToQueue() }),
            (ArtistStrings.goToAlbum, .album, { goToAlbum() }),
            (ArtistStrings.goToArtist, .artist, { goToArtist() }),
        ]
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThinMaterial)
            MyPlaylistValues.SongMenu.fill
            ForEach(items.indices, id: \.self) { i in
                Button {
                    items[i].action()
                } label: {
                    VStack(spacing: M.textGap) {
                        items[i].icon.shape
                            .stroke(V.Colours.textMain, style: StrokeStyle(lineWidth: MyPlaylistValues.SongMenu.iconStroke,
                                                                         lineCap: .round, lineJoin: .round))
                            .frame(width: MyPlaylistValues.SongMenu.iconSize, height: MyPlaylistValues.SongMenu.iconSize)
                            .frame(height: M.iconBox)
                        Text(items[i].title)
                            .font(.system(size: M.textSize))
                            .lineSpacing(M.lineHeight - UIFont.systemFont(ofSize: M.textSize).lineHeight)
                            .multilineTextAlignment(.center)
                            .fixedSize()
                            .foregroundStyle(V.Colours.textMain)
                    }
                    .frame(width: M.columnWidth)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .offset(x: M.columnX[i % 2], y: M.itemTop + CGFloat(i / 2) * M.rowPitch)
            }
        }
        .frame(width: M.width, height: M.twoRowHeight, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: M.radius))
        .overlay {
            RoundedRectangle(cornerRadius: M.radius)
                .strokeBorder(MyPlaylistValues.SongMenu.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func closeMenu() {
        withAnimation(.easeOut(duration: 0.2)) { menuShown = false }
    }

    private func menuAddToPlaylist() {
        closeMenu()
        guard let song = player.nowPlaying else {
            metrics.recordQueueEvent("Now Playing menu: Add to playlist: no song")
            return
        }
        sheets.openPicker([song], source: "Now Playing")
    }

    /// 0.18.0: the song's artist / album page on the tab below (RootView closes Now Playing).
    private func goToArtist() {
        closeMenu()
        guard let song = player.nowPlaying else { return }
        sheets.requestPage(.artist(ArtistRef(id: song.artistID, name: song.artist, song: song)))
    }

    private func goToAlbum() {
        closeMenu()
        guard let song = player.nowPlaying else { return }
        sheets.requestPage(.album(AlbumRef(id: song.albumID, title: song.album ?? "", song: song)))
    }

    /// The current song plays again after the songs already added (existing queue rule).
    private func menuAddToQueue() {
        closeMenu()
        guard let song = player.nowPlaying else {
            metrics.recordQueueEvent("Now Playing menu: Add to Queue: no song")
            return
        }
        player.addToQueue([song], from: "Now Playing")
    }

    /// The panels animate themselves out, then clear `showQueue` / `showTimer` (`onClosed`).
    private func closeQueue() {
        queueCloseRequest += 1
    }

    private func closeTimer() {
        timerCloseRequest += 1
    }

    /// The Queue's reorder handles (the 44 pt touch area right of the rows) never start a pull.
    private static func queueHandleArea(_ p: CGPoint) -> Bool {
        p.y >= QueueValues.List.topEdit
            && p.x >= QueueValues.Rows.handleTouchMinX && p.x <= QueueValues.Rows.handleTouchMaxX
    }

    private func playPause() {
        switch player.state {
        case .playing, .buffering, .paused: player.togglePause()
        case .failed: player.retry()
        case .idle where player.currentEntry == nil: player.play(videoID: V.TestSong.videoID)
        case .idle, .resolving: break
        }
    }

    // MARK: Bottom row

    private var bottomRow: some View {
        let b = V.BottomRow.self
        return Group {
            Button(action: toggleLyrics) {
                Group {
                    if lyricsOpen {
                        // Filled, full white (LyricsDemo); the asset keeps its own colours.
                        Image(V.Icon.lyricsOn).resizable().frame(width: b.lyricsIconSize, height: b.lyricsIconSize)
                    } else {
                        IconImage(name: V.Icon.lyrics, width: b.lyricsIconSize, height: b.lyricsIconSize)
                            .foregroundStyle(V.Colours.lyricsIcon)
                    }
                }
                .frame(width: b.hitSize, height: b.hitSize)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "nowPlaying.lyrics", defaultValue: "Lyrics"))
            .accessibilityAddTraits(lyricsOpen ? .isSelected : [])
            .offset(x: b.lyricsX, y: b.y)

            IconImage(name: V.Icon.outputDevice, width: b.outputIconWidth, height: b.outputIconHeight)
                .foregroundStyle(V.Colours.bottomIcons)
                .frame(width: b.hitSize, height: b.hitSize)
                .overlay { RoutePicker() } // the system's output picker, invisible, takes the tap
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Output device")
                .accessibilityAddTraits(.isButton)
                .offset(x: b.outputX, y: b.y)

            IconButton(icon: V.Icon.queue, width: b.queueIconSize, height: b.queueIconSize,
                       hitWidth: b.hitSize, hitHeight: b.hitSize, colour: V.Colours.bottomIcons,
                       label: "Queue") { showQueue = true }
                .offset(x: b.queueX, y: b.y)
        }
    }

    // MARK: Swipe down to close

    private var dismissGesture: some Gesture {
        // Global space: the screen moves with the drag, so local positions would move under the finger.
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                dismissOffset = max(value.translation.height, 0)
            }
            .onEnded { value in
                let distance = value.translation.height
                let projected = value.predictedEndTranslation.height
                if distance > 140 || projected > 420 {
                    dismiss()
                } else {
                    withAnimation(.spring) { dismissOffset = 0 }
                }
            }
    }
}

// MARK: - Pieces

/// An SVG asset from `design/icons`, as a template image at its exact size.
struct IconImage: View {
    let name: String
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }
}

/// A transparent button with an icon centred in its hit area.
/// The "1" drawn inside the repeat icon for Repeat One, in the icon's 24 x 24 grid.
struct RepeatOneMark: Shape {
    func path(in rect: CGRect) -> Path {
        let r = QueueValues.RepeatOne.self
        let sx = rect.width / r.grid, sy = rect.height / r.grid
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r.flagX * sx, y: rect.minY + r.flagY * sy))
        p.addLine(to: CGPoint(x: rect.minX + r.stemX * sx, y: rect.minY + r.stemTop * sy))
        p.addLine(to: CGPoint(x: rect.minX + r.stemX * sx, y: rect.minY + r.stemBottom * sy))
        return p
    }
}

struct IconButton: View {
    let icon: String
    let width: CGFloat
    let height: CGFloat
    let hitWidth: CGFloat
    let hitHeight: CGFloat
    let colour: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            IconImage(name: icon, width: width, height: height)
                .foregroundStyle(colour)
                .frame(width: hitWidth, height: hitHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 44 x 44 glass circle (Liquid Glass, Nikola's choice) with an icon.
struct GlassCircleButton: View {
    let icon: String
    let iconSize: CGFloat
    let label: String
    let action: () -> Void

    private typealias V = NowPlayingValues

    var body: some View {
        Button(action: action) {
            IconImage(name: icon, width: iconSize, height: iconSize)
                .foregroundStyle(V.Colours.textMain)
                .frame(width: V.Close.size, height: V.Close.size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }
}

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

    private typealias P = NowPlayingValues.Progress
    private typealias T = NowPlayingValues.Times
    private typealias C = NowPlayingValues.Colours

    /// Fraction while dragging.
    @State private var dragFraction: Double?
    /// After release, shown until the player has caught up, so the bar doesn't jump back.
    @State private var pendingSeek: (fraction: Double, at: Date)?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = player.currentDuration ?? 0
            let elapsed = player.elapsedSeconds
            let fraction = shownFraction(elapsed: elapsed, duration: duration, now: context.date)
            let shownSeconds = duration > 0 ? fraction * duration : elapsed
            let height = dragFraction == nil ? P.height : P.draggingHeight
            let radius = dragFraction == nil ? P.cornerRadius : P.draggingCornerRadius

            ZStack(alignment: .topLeading) {
                // Bar: grows around its centre line (y 654 + 3.5).
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: radius).fill(C.progressTrack)
                    RoundedRectangle(cornerRadius: radius).fill(C.progressFill)
                        .frame(width: P.width * fraction)
                }
                .frame(width: P.width, height: height)
                .frame(width: P.width, height: P.height) // keep the centre line
                .animation(.spring, value: dragFraction == nil)
                .frame(width: P.width, height: 44) // 44 pt touch target around the bar
                .contentShape(.rect)
                .gesture(scrub(duration: duration))
                .offset(x: P.x, y: P.y + P.height / 2 - 22)

                HStack {
                    Text(formatLength(shownSeconds))
                    Spacer(minLength: 0)
                    Text("-" + formatLength(max(duration - shownSeconds.rounded(.down), 0)))
                }
                .font(.system(size: T.fontSize, weight: T.fontWeight))
                .foregroundStyle(C.textSecondary)
                .frame(width: NowPlayingValues.canvasWidth - T.leftX - T.rightInset, height: T.lineHeight)
                .offset(x: T.leftX, y: T.y)
                .allowsHitTesting(false)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song position")
            .accessibilityValue("\(formatLength(shownSeconds)) of \(formatLength(duration))")
        }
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
