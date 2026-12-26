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
    /// The same cover, already blurred: shown behind it while lyrics or queue are open.
    @State private var softCover: UIImage?
    /// Whose picture `cover` is, and whether it is the large one (0.39.0).
    @State private var coverSource: CoverSource?
    @State private var palette = CoverPalette.fallback
    /// The old song's colour until a mix is over (0.48.0): it goes with the name, not with the cover.
    @State private var mixHighlight: CoverHighlight?
    @State private var coverBrightness: Double = 1
    /// The album's moving cover, over the still one (0.46.0).
    @State private var moving: MovingAlbum?
    @State private var stage = MovingCoverStage()
    @AppStorage(MovingCoverSettings.isOnKey) private var movingOn = true
    @AppStorage(MovingCoverSettings.styleKey) private var movingStyle = MovingCoverStyle.soft
    @AppStorage(PlayerLook.key) private var look = PlayerLook.standard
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
    /// A finger on the progress bar: the controls stay for as long as it does (0.39.0).
    @State private var barHeld = false
    @State private var showsDevices = false

    /// Artist, times, progress and lit buttons: one bright colour from the cover (0.35.0).
    private var highlight: CoverHighlight { mixHighlight ?? palette.highlight }

    private var lyricsOpen: Bool { panel == .lyrics }
    private var queueOpen: Bool { panel == .queue }
    /// The small cover and the song's name at the top.
    private var headerOpen: Bool { panel != nil }

    private var entryID: UUID? { player.shownEntry?.id }
    /// Whose cover this is: from the middle of a mix on the new song's (0.48.0).
    private var coverSong: Song? { player.coverEntry?.song }
    /// Seconds for one cover to go over into the next: in a mix all of its second half.
    private var coverBlend: Double {
        guard let mixing = player.mixing, mixing.part == .second else { return V.Motion.coverBlend }
        return max(mixing.length / 2, V.Motion.coverBlend)
    }

    private struct SongName: Equatable {
        let entryID: UUID?
        let title: String
        let artist: String
    }

    private struct CoverSource: Equatable {
        let url: URL
        let isLarge: Bool
    }

    private struct MovingAlbum {
        let cover: MovingCover
        /// `albumKey` of the song it was found for; nil if that song has no album name.
        let key: String?
        let videoID: String
    }

    private var currentName: SongName {
        let song = player.shownSong
        return SongName(entryID: entryID, title: song?.title ?? player.shownEntry?.title ?? "",
                        artist: song?.artist ?? "")
    }

    /// Somebody can see the player: song changes are animated.
    private var isSeen: Bool { visible && scenePhase == .active }
    private var isPlaying: Bool { player.isSounding }
    /// The blurred cover fills the screen: nobody sees the colours behind it (0.47.0).
    private var isCovered: Bool { softCover != nil && (look != .colour || headerOpen) }
    /// Pause icon while playing or about to (buffering, extracting); play icon otherwise.
    private var showsPause: Bool { [.playing, .buffering, .resolving].contains(player.shownState) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            V.Colours.screenBase

            NowPlayingBackground(
                running: isPlaying && visible && scenePhase == .active && !lowPower && !reduceMotion && !isCovered,
                reduceMotion: reduceMotion,
                palette: palette, blend: player.mixing == nil ? nil : coverBlend)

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
            titleBlock
            songActions
            if lyricsOpen, controlsVisible { lyricsStop }
            Group {
                ProgressScrubber(player: player, highlight: highlight.bright.color,
                                 smooth: isPlaying && isSeen && controlsVisible && !lowPower,
                                 onHeld: { barHeld = $0 })
                transportRow
                bottomRow
            }
            .opacity(controlsVisible ? 1 : 0)
            // Scrolling the queue slides them out; with the lyrics they only fade.
            .offset(y: queueOpen && !controlsVisible && !reduceMotion ? QueueValues.List.controlsShift : 0)
            .allowsHitTesting(controlsVisible)
            .simultaneousGesture(TapGesture().onEnded { touchedLyrics() })
            .animation(controlsAnimation, value: controlsVisible)
            deviceMenu
            if case let .pick(songs, source) = sheets.sheet {
                DragSheet(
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
            openWithCover()
            visible = true
            reopenLyricsIfNeeded()
        }
        .onDisappear {
            visible = false
            showsDevices = false
            stage.close()
            // A picker opened here goes with Now Playing (it must not reappear on the page below).
            if sheets.sheet != nil { sheets.dismissNow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: player.mixing != nil) { _, isMixing in mixHighlight = isMixing ? palette.highlight : nil }
        // Before `movingScene`: the moving cover leaves in the same time.
        .onChange(of: coverBlend, initial: true) { _, seconds in stage.blend = seconds }
        .task(id: coverSong?.artworkURL) { await loadCover() }
        .task(id: coverSong?.artworkURL) { await bridgeSlowCover() }
        .onChange(of: currentName) { old, new in changeName(from: old, to: new) }
        .task(id: MovingSearch(entryID: player.coverEntry?.id, runs: movingAllowed && isSeen)) { await findMovingCover() }
        .onChange(of: player.coverEntry?.id) { dropOldMovingCover() }
        .onChange(of: coverSource) { dropOldMovingCover() }
        .onChange(of: movingScene, initial: true) { _, scene in stage.update(scene) }
        .onChange(of: stillStyle) { _, style in changeBlur(to: style) }
        // The next cover's file is there before the song changes, so it blends in with the name (0.37.1).
        .task(id: player.currentEntry?.id) {
            try? await Task.sleep(for: .seconds(V.Motion.nextCoverAfter))
            guard !Task.isCancelled, isSeen, let url = player.nextSong?.artworkURL else { return }
            await ArtworkLoader.shared.prefetch(url, pixels: V.Cover.requestPixels)
        }
        // Controls hide 4 s after the last touch while lyrics are open, synced and playing.
        .task(id: ControlsTimer(touch: controlsTouch, open: lyricsOpen, playing: isPlaying, synced: lyricsSynced,
                                held: barHeld || showsDevices)) {
            guard lyricsOpen, isPlaying, lyricsSynced, !barHeld, !showsDevices else {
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
        let held: Bool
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
        guard lyrics.videoID == player.shownSong?.videoID, case let .loaded(found) = lyrics.status else { return false }
        return found.sync != .plain
    }

    /// Looked for and not found (while loading or after a failure the button stays on).
    private var noLyrics: Bool {
        lyrics.videoID == player.shownSong?.videoID && lyrics.status == .none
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

    /// The lyrics go on behind the controls, out of sight. What is tapped there isn't meant for them: the
    /// song stays where it is, the controls stay for another 4 s (0.39.0).
    private var lyricsStop: some View {
        Color.clear
            .frame(width: V.canvasWidth, height: V.canvasHeight - L.Mask.touchBottom)
            .contentShape(.rect)
            .onTapGesture { touchedLyrics() }
            .offset(y: L.Mask.touchBottom)
            .transition(.identity)
            .accessibilityHidden(true)
    }

    // MARK: Cover

    /// One picture that moves between the player and the header (0.39.0).
    private var coverView: some View {
        Group {
            if reduceMotion {
                FadingPlayerCover(cover: cover, softCover: softCover, blends: isSeen, blend: coverBlend, look: look,
                                  isShaded: queueOpen && stillStyle == .vivid, open: headerOpen)
            } else {
                PlayerCover(cover: cover, softCover: softCover, blends: isSeen, blend: coverBlend, stage: stage,
                            look: look, isShaded: queueOpen && stillStyle == .vivid, progress: headerOpen ? 1 : 0)
                    .animation(.spring(response: headerOpen ? L.CoverMove.openResponse : L.CoverMove.closeResponse,
                                       dampingFraction: L.CoverMove.damping), value: headerOpen)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The player opens with the picture that a list, the mini player or the lock screen already has, not
    /// with none until the large one is there (0.39.0).
    private func openWithCover() {
        guard cover == nil, let url = coverSong?.artworkURL,
              let known = ArtworkLoader.shared.ready(url, width: V.Cover.requestPixels, height: V.Cover.requestPixels) else { return }
        let analysis = CoverColourExtractor.analyse(known)
        cover = known
        coverSource = CoverSource(url: url, isLarge: false)
        palette = analysis.palette
        coverBrightness = analysis.brightness
    }

    /// Loads the art at 1620 px, then the colours. Keeps the old art until the new one is there, and tries
    /// again after a failure (0.39.0).
    private func loadCover() async {
        guard let song = coverSong, let url = song.artworkURL else { return clearCover() }
        // Opened with a known picture: its blurred one comes now.
        if let cover, softCover == nil, coverSource?.url == url { await show(cover, of: url, isLarge: false) }
        var attempt = 0
        while !Task.isCancelled {
            switch await ArtworkLoader.shared.load(url, width: V.Cover.requestPixels, height: V.Cover.requestPixels) {
            case let .image(image):
                guard let analysis = await show(image, of: url, isLarge: true) else { return }
                record(image, analysis, of: song)
                return
            case .missing:
                guard !Task.isCancelled else { return }
                if coverSource?.url != url { clearCover() }
                metrics.recordQueueEvent("Cover art \(song.videoID): no such picture")
                return
            case .failed:
                guard !Task.isCancelled else { return }
                if attempt == 0 {
                    // Not the last song's cover any longer.
                    if coverSource?.url != url {
                        let isKnown = await showKnown(url)
                        if !isKnown { clearCover() }
                    }
                    metrics.recordQueueEvent("Cover art \(song.videoID): failed to load, trying again")
                }
                try? await Task.sleep(for: ArtworkLoader.retryDelay(attempt))
            }
            attempt += 1
        }
    }

    /// Song change with a slow connection: after a moment the small picture, not the last song's (0.39.0).
    private func bridgeSlowCover() async {
        guard let url = coverSong?.artworkURL, cover != nil, coverSource?.url != url else { return }
        try? await Task.sleep(for: .seconds(V.Motion.earlyCoverAfter))
        guard !Task.isCancelled, coverSource?.url != url else { return }
        await showKnown(url)
    }

    @discardableResult
    private func showKnown(_ url: URL) async -> Bool {
        guard let known = ArtworkLoader.shared.ready(url, width: V.Cover.requestPixels, height: V.Cover.requestPixels) else { return false }
        await show(known, of: url, isLarge: false)
        return true
    }

    /// Picture, blurred picture and colours together. Nil if the song changed meanwhile, or the large one is there.
    @discardableResult
    private func show(_ image: UIImage, of url: URL, isLarge: Bool) async -> CoverAnalysis? {
        let (analysis, soft) = await Task.detached(priority: .userInitiated) { [stillStyle] in
            (CoverColourExtractor.analyse(image), CoverSoftener.soften(image, style: stillStyle))
        }.value
        guard !Task.isCancelled, isLarge || coverSource != CoverSource(url: url, isLarge: true) else { return nil }
        cover = image
        softCover = soft
        palette = analysis.palette
        coverBrightness = analysis.brightness
        coverSource = CoverSource(url: url, isLarge: isLarge)
        return analysis
    }

    private func clearCover() {
        cover = nil
        softCover = nil
        coverSource = nil
        palette = .fallback
    }

    private func record(_ image: UIImage, _ analysis: CoverAnalysis, of song: Song) {
        let size = image.cgImage.map { "\($0.width)x\($0.height)" } ?? "?"
        let colours = analysis.fallbackReason.map { "fallback colours (\($0))" }
            ?? "\(analysis.distinctFound) distinct colour(s)\(analysis.lowColour ? ", low-colour art (kept desaturated)" : "")"
        metrics.recordQueueEvent("Cover art \(song.videoID): \(size) px, black rows top \(analysis.darkRowsTop)/64, bottom \(analysis.darkRowsBottom)/64, \(colours)")
    }

    // MARK: Moving cover (0.46.0)

    private struct MovingSearch: Hashable {
        let entryID: UUID?
        let runs: Bool
    }

    private var movingAllowed: Bool { movingOn && !lowPower && !reduceMotion }
    /// A still cover has the blur of the chosen style, too (0.47.0). The styles belong to the moving covers.
    private var stillStyle: MovingCoverStyle { movingOn && movingStyle == .vivid ? .vivid : .soft }

    /// Another style was chosen in Settings: the song on screen gets it, too.
    private func changeBlur(to style: MovingCoverStyle) {
        guard let cover, let source = coverSource else { return }
        Task {
            let soft = await Task.detached(priority: .userInitiated) { CoverSoftener.soften(cover, style: style) }.value
            guard coverSource == source, stillStyle == style else { return }
            softCover = soft
        }
    }

    private var movingScene: MovingCoverStage.Scene {
        .init(cover: movingAllowed ? moving?.cover : nil, style: movingStyle, look: look, runs: isPlaying && isSeen,
              isBehind: headerOpen, brightness: coverBrightness)
    }

    /// This song's, saved or from Apple Music, and a little later the next song's.
    private func findMovingCover() async {
        guard movingAllowed, isSeen, let song = coverSong else { return }
        stage.note = { [metrics] in metrics.recordQueueEvent($0) }
        if let source = song.coverSource {
            if let saved = await MovingCovers.shared.saved(source) {
                show(saved, of: song)
            } else {
                try? await Task.sleep(for: MovingCoverScout.after)
                await player.songComesFirst()
                guard !Task.isCancelled else { return }
                await loadMovingCover(of: source) { show($0, of: song) }
            }
        }
        guard !Task.isCancelled else { return }
        try? await Task.sleep(for: .seconds(V.Motion.nextCoverAfter))
        guard !Task.isCancelled, let next = player.nextSong?.coverSource, await MovingCovers.shared.saved(next) == nil else { return }
        await loadMovingCover(of: next) { _ in }
    }

    private func show(_ cover: MovingCover, of song: Song) {
        moving = MovingAlbum(cover: cover, key: song.coverSource?.albumKey, videoID: song.videoID)
    }

    /// First its first seconds, then all of it (0.47.0). The song itself comes first, above all on a slow
    /// mobile connection: the larger rest waits until enough of it is loaded.
    private func loadMovingCover(of source: MovingCoverSource.Song, _ show: (MovingCover) -> Void) async {
        let covers = MovingCovers.shared
        let found = await covers.find(source)
        note(found.note)
        guard !Task.isCancelled, let id = found.albumID else { return }
        let start = await covers.start(id)
        note(start.note)
        guard !Task.isCancelled else { return }
        if let cover = start.cover { show(cover) }
        while !player.isReadyForCoverDownload {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
        }
        let whole = await covers.whole(id)
        note(whole.note)
        guard !Task.isCancelled, let cover = whole.cover else { return }
        show(cover)
    }

    private func note(_ line: String?) {
        if let line { metrics.recordQueueEvent(line) }
    }

    /// Another album: the last one's moving cover goes when the new still cover is there, not before.
    private func dropOldMovingCover() {
        guard let old = moving else { return }
        let song = coverSong
        if let song, song.videoID == old.videoID || old.key != nil && old.key == song.coverSource?.albumKey { return }
        guard coverSource == nil || coverSource?.url == song?.artworkURL else { return }
        moving = nil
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
            ScrollingName(text: name.title, runs: isSeen)
                .font(.system(size: V.SongTitle.fontSize, weight: V.SongTitle.fontWeight))
                .foregroundStyle(V.Colours.textMain)
                .frame(width: V.SongTitle.width, height: V.SongTitle.lineHeight, alignment: .leading)
                .scaleEffect(headerOpen ? L.Header.titleScale : 1, anchor: .topLeading)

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
        let song = player.shownSong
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
            .accessibilityLabel(liked ? String(localized: "nowPlaying.unlike", defaultValue: "Remove from Liked Songs")
                                      : String(localized: "nowPlaying.like", defaultValue: "Add to Liked Songs"))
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
        guard let song = player.shownSong else { return }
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

            deviceButton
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

// MARK: - Devices (0.59.0)

extension NowPlayingScreen {
    /// Lit while another device plays. Vela is open only here: Apple's own list, directly.
    private var deviceButton: some View {
        let b = V.BottomRow.self
        let shown = player.devices?.shown
        return ZStack {
            SymbolIcon(name: AppSymbol.device, width: b.outputWidth)
                .foregroundStyle(V.Colours.bottomIcons)
                .opacity(shown == nil ? 1 : 0)
            Circle()
                .fill(highlight.bright.color)
                .frame(width: b.litSize, height: b.litSize)
                .overlay {
                    SymbolIcon(name: shown?.symbol ?? AppSymbol.laptop,
                               width: shown?.kind == .phone ? V.DeviceMenu.phoneWidth : b.laptopWidth)
                        .foregroundStyle(highlight.ink.color)
                }
                .opacity(shown == nil ? 0 : 1)
        }
        .animation(.easeInOut(duration: b.litFade), value: shown)
        .animation(.easeInOut(duration: V.Motion.highlightFade), value: highlight)
        .frame(width: b.hitSize, height: b.hitSize)
        .overlay {
            if hasDevices {
                Button(action: openDevices) { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain)
            } else {
                RoutePicker() // the system's output picker, invisible, takes the tap
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DeviceStrings.title)
        .accessibilityValue(shown?.name ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if hasDevices { openDevices() } }
    }

    private var hasDevices: Bool {
        guard let devices = player.devices else { return false }
        return !devices.others.isEmpty || devices.shown != nil
    }

    private func openDevices() {
        // The others load the song, so the music moves without a pause.
        player.devices?.prepareAll()
        withAnimation(reduceMotion ? .easeOut(duration: V.DeviceMenu.closeTime)
                                   : .spring(response: V.DeviceMenu.openResponse, dampingFraction: V.DeviceMenu.openDamping)) { showsDevices = true }
    }

    private func closeDevices() {
        withAnimation(.easeOut(duration: V.DeviceMenu.closeTime)) { showsDevices = false }
    }

    @ViewBuilder
    private var deviceMenu: some View {
        if showsDevices, let devices = player.devices {
            Color.clear
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .contentShape(.rect)
                .onTapGesture(perform: closeDevices)
                .transition(.identity)
                .accessibilityHidden(true)
            DeviceMenu(devices: devices, onClose: closeDevices)
                .transition(reduceMotion ? .opacity : .scale(scale: V.DeviceMenu.opensFrom, anchor: .bottom).combined(with: .opacity))
                .padding(.leading, V.DeviceMenu.left)
                .padding(.bottom, V.DeviceMenu.bottom)
                .frame(width: V.canvasWidth, height: V.canvasHeight, alignment: .bottomLeading)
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
    var onOpen: () -> Void = {}

    final class Watcher: NSObject, AVRoutePickerViewDelegate {
        var onOpen: () -> Void = {}
        func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) { onOpen() }
    }

    func makeCoordinator() -> Watcher { Watcher() }

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.delegate = context.coordinator
        view.tintColor = .clear
        view.activeTintColor = .clear
        view.prioritizesVideoDevices = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) { context.coordinator.onOpen = onOpen }
}
