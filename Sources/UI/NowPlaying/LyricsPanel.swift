import SwiftUI
import UIKit

/// The lyrics lines of Now Playing, 1:1 from `design/phase5/LyricsDemo.html` (v2).
/// Fills the screen under the header and the controls; a mask fades the lines out above y 203
/// and above the controls (or near the bottom while they are hidden). Touches above y 203 are
/// left to Now Playing (swipe down to close).
///
/// 0.17.2: iOS's own scroll view again (free momentum), the glide done by moving the scroll in one
/// step and easing each row back into place, and only the sung lines and the dots redraw every
/// frame (the rest changes at line changes only).
struct LyricsPanel: View {
    let player: Player
    let service: LyricsService
    let running: Bool
    let controlsShown: Bool
    let reduceMotion: Bool
    /// A scroll by hand: restarts the controls' 4 s if they show (never shows them: 0.17.3).
    let onTouch: () -> Void
    /// A tap on the lyrics outside the words: controls on / off.
    let onToggleControls: () -> Void

    private typealias L = LyricsValues

    var body: some View {
        content
            .frame(width: NowPlayingValues.canvasWidth, height: NowPlayingValues.canvasHeight, alignment: .topLeading)
            .mask { mask }
            .animation(.easeInOut(duration: L.Timing.controlsFade), value: controlsShown)
    }

    @ViewBuilder
    private var content: some View {
        let song = player.nowPlaying?.videoID
        if song != nil, service.videoID == song {
            switch service.status {
            case let .loaded(lyrics):
                LyricsLines(player: player, lyrics: lyrics, running: running, reduceMotion: reduceMotion,
                            onTouch: onTouch, onToggleControls: onToggleControls, note: service.note)
                    .id(song)
            case .none:
                message(String(localized: "lyrics.none", defaultValue: "No lyrics for this song"))
            case .failed:
                message(String(localized: "lyrics.failed", defaultValue: "Couldn't load lyrics"))
            case .loading:
                Color.clear
            }
        } else if song == nil {
            message(String(localized: "lyrics.none", defaultValue: "No lyrics for this song"))
        } else {
            Color.clear
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: L.Empty.fontSize, weight: L.Empty.fontWeight))
            .foregroundStyle(L.Empty.colour)
            .frame(width: NowPlayingValues.canvasWidth - 2 * L.Lines.x, alignment: .leading)
            .offset(x: L.Lines.x, y: L.Empty.y)
            .allowsHitTesting(false)
    }

    private var mask: some View {
        let h = NowPlayingValues.canvasHeight
        let bottom = controlsShown ? L.Mask.bottomShown : L.Mask.bottomHidden
        return LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .clear, location: L.Mask.topClear / h),
            .init(color: .black, location: L.Mask.topOpaque / h),
            .init(color: .black, location: (bottom - L.Mask.bottomFade) / h),
            .init(color: .clear, location: bottom / h),
            .init(color: .clear, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - State at a moment

/// What the rows show at a moment. Changes only when a line starts or ends, so the rows are
/// rebuilt only then.
private struct LyricsSnapshot: Equatable, Sendable {
    enum LineState: Equatable, Sendable {
        case upcoming
        case active
        /// Just sung (word sync): its letters are still settling.
        case settling
        case done
    }

    var anchor: Int?
    var lines: [LineState]
    /// Per row: dots that are showing.
    var dots: [Bool]

    static func make(_ lyrics: Lyrics, _ items: [LyricsTiming.Item], time: Double) -> LyricsSnapshot {
        let lines: [LineState] = lyrics.lines.indices.map { (index: Int) -> LineState in
            switch LyricsTiming.state(lyrics, line: index, time: time) {
            case .upcoming:
                return .upcoming
            case .active:
                return .active
            case .done:
                let settling = lyrics.sync == .word
                    && time < LyricsTiming.lineEnd(lyrics, index) + LyricsTiming.letterSettle + 0.1
                return settling ? .settling : .done
            }
        }
        let dots: [Bool] = items.map { (item: LyricsTiming.Item) -> Bool in
            guard case let .dots(start, end) = item else { return false }
            return LyricsTiming.dots(start: start, end: end, time: time).shown
        }
        return LyricsSnapshot(anchor: LyricsTiming.anchor(items, lyrics, time: time), lines: lines, dots: dots)
    }
}

/// The scroll view's offset, read when a glide starts (not observed: it changes every frame).
@MainActor
private final class ScrollOffset {
    var y: CGFloat = 0
}

/// Moves the page back to the playing line, frame by frame (0.46.0). The scroll view really is where it
/// looks, so a finger can take over at any moment.
@MainActor
private final class ReturnMove {
    /// Where the playing line is now; a line change on the way moves it.
    var target: CGFloat = 0
    private var clock: FrameClock?

    var isRunning: Bool { clock != nil }

    func start(from y: CGFloat, to target: CGFloat, move: @escaping (CGFloat) -> Void, onArrival: @escaping () -> Void) {
        stop()
        self.target = target
        var way = LyricsReturn(from: y, to: target)
        let clock = FrameClock(framesPerSecond: 120) { [weak self] seconds in
            guard let self else { return false }
            let next = way.advance(seconds, target: self.target)
            move(next.y)
            guard next.isDone else { return true }
            self.clock = nil
            onArrival()
            return false
        }
        self.clock = clock
        clock.start()
    }

    func stop() {
        clock?.stop()
        clock = nil
    }
}

// MARK: - Scrolling

/// The scroll view. Auto-scroll keeps the held row's top at y 297: on a line change the scroll
/// jumps to the new place in one step while every row is drawn where it was, then each row eases
/// back over 0.5 s, every row further down 0.045 s later. Scrolling by hand: rows sharp, the sung
/// line keeps lighting up; 3 s after the finger and the fling stop the page moves back as one piece.
private struct LyricsLines: View {
    let player: Player
    let lyrics: Lyrics
    let running: Bool
    let reduceMotion: Bool
    let onTouch: () -> Void
    let onToggleControls: () -> Void
    let note: (String) -> Void
    private let items: [LyricsTiming.Item]

    private typealias L = LyricsValues

    @State private var snapshot: LyricsSnapshot
    /// The row auto-scroll holds: the snapshot's anchor, or a tapped row while the player seeks.
    @State private var held: Int?
    @State private var tapped: Int?
    @State private var tappedAt = Date.distantPast
    @State private var position = ScrollPosition(point: .zero)
    @State private var offset = ScrollOffset()
    @State private var manual = false
    @State private var fingerDown = false
    @State private var manualRelease = 0
    /// Each row's top in the scroll content (padding included, as the scroll offset is).
    @State private var tops: [Int: CGFloat] = [:]
    @State private var glide: CGFloat = 0
    @State private var glideFrom = 0
    @State private var placed = false
    @State private var back = ReturnMove()
    /// On the way back: the blur waits for its end.
    @State private var returning = false

    init(player: Player, lyrics: Lyrics, running: Bool, reduceMotion: Bool, onTouch: @escaping () -> Void,
         onToggleControls: @escaping () -> Void, note: @escaping (String) -> Void) {
        self.player = player
        self.lyrics = lyrics
        self.running = running
        self.reduceMotion = reduceMotion
        self.onTouch = onTouch
        self.onToggleControls = onToggleControls
        self.note = note
        let items = LyricsTiming.items(lyrics)
        self.items = items
        let first = LyricsSnapshot.make(lyrics, items, time: player.elapsedSeconds)
        _snapshot = State(initialValue: first)
        _held = State(initialValue: first.anchor)
    }

    private var synced: Bool { lyrics.sync != .plain }

    var body: some View {
        ScrollView(.vertical) {
            LyricsColumn(lyrics: lyrics, items: items, snapshot: snapshot, held: held, manual: manual,
                         returning: returning, glide: glide, glideFrom: glideFrom, running: running,
                         reduceMotion: reduceMotion, player: player,
                         onSeek: { row, start in seek(row: row, to: start) },
                         onTap: onToggleControls,
                         onTop: { row, top in tops[row] = top })
                .equatable()
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { (geometry: ScrollGeometry) -> CGFloat in
            geometry.contentOffset.y
        } action: { (_: CGFloat, y: CGFloat) in
            offset.y = y
        }
        .onScrollPhaseChange { (_: ScrollPhase, phase: ScrollPhase) in
            fingerDown = phase == .interacting
            // A finger stops the way back, also without moving.
            let isStopped = phase == .tracking && back.isRunning
            if phase == .interacting || phase == .decelerating || isStopped {
                stopReturn()
                if !manual {
                    manual = true
                    note("hand scroll")
                }
                onTouch()
            }
            manualRelease += 1
        }
        .frame(width: NowPlayingValues.canvasWidth, height: NowPlayingValues.canvasHeight - L.Scroll.top)
        .padding(.top, L.Scroll.top)
        .frame(width: NowPlayingValues.canvasWidth, height: NowPlayingValues.canvasHeight, alignment: .topLeading)
        .background { clock }
        // Back to auto-scroll 3 s after the finger and the fling stop.
        .task(id: manualRelease) {
            guard manual, !fingerDown else { return }
            try? await Task.sleep(for: .seconds(L.Timing.manualResume))
            guard !Task.isCancelled, !fingerDown else { return }
            comeBack()
        }
        .onDisappear { back.stop() }
        .onChange(of: snapshot.anchor) { (_: Int?, anchor: Int?) in
            if let tapped, Date().timeIntervalSince(tappedAt) < L.Scroll.tapHold, anchor != tapped { return }
            tapped = nil
            held = anchor
        }
        .onChange(of: held) { (_: Int?, _: Int?) in follow(animated: true) }
        .onChange(of: manual) { (_: Bool, isManual: Bool) in
            if !isManual { follow(animated: true) }
        }
        .onChange(of: tops) { (_: [Int: CGFloat], _: [Int: CGFloat]) in follow(animated: false) }
        // On open: straight to the held row, as soon as the rows are measured.
        .task {
            for _ in 0..<40 where !placed {
                follow(animated: false)
                if placed { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            note(placed ? "opened at row \(held.map(String.init) ?? "-") of \(items.count)"
                        : "opened, rows not measured (\(tops.count) of \(items.count))")
        }
    }

    /// Reads the playback time 30 times a second while playing, twice a second while paused (a seek
    /// on the progress bar moves the lyrics too); the snapshot changes only at line changes, so
    /// nothing else redraws on its ticks.
    private var clock: some View {
        TimelineView(.animation(minimumInterval: running ? 1.0 / 30 : 0.5, paused: !synced)) { _ in
            let now = LyricsSnapshot.make(lyrics, items, time: player.elapsedSeconds)
            Color.clear
                .onChange(of: now, initial: true) { (_: LyricsSnapshot, value: LyricsSnapshot) in
                    if snapshot != value { snapshot = value }
                }
        }
    }

    /// The scroll offset with the held row's top at y 297 (before the first line: the first row at y 377).
    /// Nil until that row is measured.
    private var heldOffset: CGFloat? {
        guard let held else { return 0 }
        return tops[held].map { max(0, $0 - (L.Lines.currentTop - L.Scroll.top)) }
    }

    private func follow(animated: Bool) {
        guard !manual, synced, let target = heldOffset else { return }
        guard !back.isRunning else {
            back.target = target
            return
        }
        let wasPlaced = placed
        placed = true
        let delta = target - offset.y
        guard abs(delta) > 0.5 else { return }
        let glides = animated && wasPlaced && !reduceMotion
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            position.scrollTo(y: target)
            glideFrom = held ?? 0
            glide = glides ? delta : 0
        }
        offset.y = target
        guard glides else { return }
        // One frame later (so the rows are drawn where they were first): every row eases back.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(20))
            glide = 0
        }
    }

    /// After scrolling by hand: softly back to the held row (with Reduce Motion at once, by `follow`).
    private func comeBack() {
        if synced, !reduceMotion, let target = heldOffset, abs(target - offset.y) > 0.5 {
            returning = true
            back.start(from: offset.y, to: target) { y in
                position.scrollTo(y: y)
                offset.y = y
            } onArrival: {
                returning = false
            }
        }
        manual = false
    }

    private func stopReturn() {
        guard back.isRunning else { return }
        back.stop()
        returning = false
    }

    /// A tap on a word: the song jumps to the row's start, and the view goes there at once
    /// (without waiting for the player to finish seeking).
    private func seek(row: Int, to start: Double) {
        player.seek(to: start)
        note("tap row \(row) at \(String(format: "%.1f", start)) s")
        stopReturn()
        tapped = row
        tappedAt = Date()
        manual = false
        held = row
        // While paused the clock is still: read the time again once the seek is done.
        Task { @MainActor in
            for delay in [150, 600] {
                try? await Task.sleep(for: .milliseconds(delay))
                let now = LyricsSnapshot.make(lyrics, items, time: player.elapsedSeconds)
                if snapshot != now { snapshot = now }
            }
        }
    }
}

// MARK: - Rows

/// Every row. Equatable: SwiftUI skips it while nothing it shows has changed.
private struct LyricsColumn: View, Equatable {
    let lyrics: Lyrics
    let items: [LyricsTiming.Item]
    let snapshot: LyricsSnapshot
    let held: Int?
    let manual: Bool
    let returning: Bool
    let glide: CGFloat
    let glideFrom: Int
    let running: Bool
    let reduceMotion: Bool
    let player: Player
    let onSeek: (Int, Double) -> Void
    let onTap: () -> Void
    let onTop: (Int, CGFloat) -> Void

    private typealias L = LyricsValues

    nonisolated static func == (a: LyricsColumn, b: LyricsColumn) -> Bool {
        a.snapshot == b.snapshot && a.held == b.held && a.manual == b.manual && a.returning == b.returning
            && a.glide == b.glide && a.glideFrom == b.glideFrom && a.running == b.running
            && a.reduceMotion == b.reduceMotion && a.player === b.player && a.lyrics == b.lyrics
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { (index: Int) in
                placedRow(index)
            }
            credit
        }
        .frame(width: L.Lines.width, alignment: .leading)
        .padding(.leading, L.Lines.x)
        .padding(.top, L.Lines.firstTop - L.Scroll.top)
        // 0.17.3: just enough below the last row for it to reach y 297 (a whole screen let a fling
        // run past the end into a blank screen).
        .padding(.bottom, NowPlayingValues.canvasHeight - L.Lines.currentTop - L.Credit.height)
        .frame(maxWidth: .infinity, alignment: .leading)
        .coordinateSpace(.named(Self.contentSpace))
        // A tap outside the words: controls on / off (the words take their own taps).
        .contentShape(.rect)
        .onTapGesture { onTap() }
    }

    nonisolated private static let contentSpace = "lyricsContent"

    /// "Lyrics from …" below the last line (0.48.0), moving and blurred like one more row. A tap opens the
    /// source's page.
    private var credit: some View {
        let source = lyrics.source.credit
        let isSharp = manual || lyrics.sync == .plain
        let blur: CGFloat = isSharp ? 0 : CGFloat(LyricsTiming.distanceBlur(items: items, index: items.count, anchor: held))
        return Link(destination: URL(string: source.address)!) {
            Text(String(localized: "lyrics.credit", defaultValue: "Lyrics from \(source.name)"))
                .font(.system(size: L.Credit.fontSize, weight: L.Credit.fontWeight))
                .foregroundStyle(L.Credit.colour)
                .frame(height: L.Credit.height, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .blur(radius: blur)
        .animation(blurAnimation, value: blur)
        .offset(y: glide)
        .animation(glideAnimation(items.count), value: glide)
    }

    private func placedRow(_ index: Int) -> some View {
        let blur: CGFloat = rowBlur(index)
        return row(index)
            .onGeometryChange(for: CGFloat.self) { (proxy: GeometryProxy) -> CGFloat in
                proxy.frame(in: .named(Self.contentSpace)).minY
            } action: { (top: CGFloat) in
                onTop(index, top)
            }
            .blur(radius: blur)
            .animation(blurAnimation, value: blur)
            .offset(y: glide)
            .animation(glideAnimation(index), value: glide)
    }

    private var blurAnimation: Animation {
        returning ? .easeOut(duration: L.Timing.returnBlurFade).delay(L.Timing.returnBlurDelay)
                  : .easeOut(duration: L.Lines.blurFade)
    }

    private func glideAnimation(_ index: Int) -> Animation? {
        guard !reduceMotion else { return nil }
        let steps = min(L.Timing.staggerRows, max(0, index - glideFrom))
        return .timingCurve(0.2, 0.8, 0.2, 1, duration: L.Timing.glideDuration)
            .delay(Double(steps) * L.Timing.staggerDelay)
    }

    /// 0 while scrolling by hand and for rows being sung; otherwise by distance from the held row.
    private func rowBlur(_ index: Int) -> CGFloat {
        guard !manual, lyrics.sync != .plain else { return 0 }
        if case let .group(group) = items[index],
           group.lines.contains(where: { snapshot.lines[$0] == .active }) {
            return 0
        }
        return CGFloat(LyricsTiming.distanceBlur(items: items, index: index, anchor: held))
    }

    private func row(_ index: Int) -> AnyView {
        switch items[index] {
        case let .dots(start, end):
            return AnyView(DotsRow(player: player, start: start, end: end, shown: snapshot.dots[index],
                                   running: running, reduceMotion: reduceMotion))
        case let .group(group):
            return AnyView(groupView(group, row: index))
        }
    }

    /// A main line with its background-vocal lines 3 pt under it.
    private func groupView(_ group: LyricsTiming.Group, row: Int) -> some View {
        let start: Double = LyricsTiming.groupStart(lyrics, group)
        return VStack(alignment: .leading, spacing: L.Background.gapAbove) {
            ForEach(group.lines, id: \.self) { (lineIndex: Int) in
                lineView(lineIndex, row: row, seekTo: start)
            }
        }
        .padding(.bottom, L.Lines.gap)
    }

    @ViewBuilder
    private func lineView(_ lineIndex: Int, row: Int, seekTo: Double) -> some View {
        let line = lyrics.lines[lineIndex]
        let style = LyricsTextStyle(background: line.isBackground)
        if lyrics.sync == .plain {
            Text(line.text)
                .font(style.font)
                .lineSpacing(style.lineHeight - style.uiFont.lineHeight)
                .foregroundStyle(L.Lines.plain)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: L.Lines.width, alignment: .leading)
        } else {
            let state: LyricsSnapshot.LineState = snapshot.lines[lineIndex]
            let sung: Bool = state == .settling || state == .done
            let seek: () -> Void = { onSeek(row, seekTo) }
            Group {
                if lyrics.sync == .word, state == .active || state == .settling {
                    SungLine(player: player, lyrics: lyrics, lineIndex: lineIndex, style: style, running: running,
                             reduceMotion: reduceMotion, onWord: seek)
                } else {
                    StillLine(line: line, style: style,
                              colour: state == .upcoming ? L.Lines.dim : L.Lines.sung, fades: lyrics.sync == .line, onWord: seek)
                }
            }
            .frame(width: L.Lines.width, alignment: .leading)
            // A sung line stays white and fades to dim over 0.3 s.
            .opacity(sung ? L.Lines.doneOpacity : 1)
            .animation(.easeOut(duration: L.Lines.doneFade), value: sung)
        }
    }
}

// MARK: - Lines

@MainActor
private struct LyricsTextStyle {
    let font: Font
    let uiFont: UIFont
    let lineHeight: CGFloat
    let spaceWidth: CGFloat

    init(background: Bool) {
        if background {
            font = Self.backgroundFont
            uiFont = Self.backgroundUIFont
            lineHeight = LyricsValues.Background.lineHeight
            spaceWidth = Self.backgroundSpace
        } else {
            font = Self.mainFont
            uiFont = Self.mainUIFont
            lineHeight = LyricsValues.Lines.lineHeight
            spaceWidth = Self.mainSpace
        }
    }

    private static let mainFont = Font.system(size: LyricsValues.Lines.fontSize, weight: LyricsValues.Lines.fontWeight)
    private static let backgroundFont = Font.system(size: LyricsValues.Background.fontSize,
                                                    weight: LyricsValues.Background.fontWeight)
    private static let mainUIFont = UIFont.systemFont(ofSize: LyricsValues.Lines.fontSize, weight: .bold)
    private static let backgroundUIFont = UIFont.systemFont(ofSize: LyricsValues.Background.fontSize, weight: .semibold)
    private static let mainSpace: CGFloat = (" " as NSString).size(withAttributes: [.font: mainUIFont]).width
    private static let backgroundSpace: CGFloat = (" " as NSString).size(withAttributes: [.font: backgroundUIFont]).width
}

/// A line not being sung: whole words, one colour; each word takes taps (seek to the row).
private struct StillLine: View {
    let line: LyricLine
    let style: LyricsTextStyle
    let colour: Color
    /// Line timing: the line whose turn it is fades to white (0.48.0).
    let fades: Bool
    let onWord: () -> Void

    var body: some View {
        let pieces = LyricsTiming.pieces(line)
        WordFlow(spacing: style.spaceWidth, rowHeight: style.lineHeight) {
            ForEach(pieces.groups.indices, id: \.self) { (g: Int) in
                Text(pieces.groups[g].map { pieces.texts[$0] }.joined())
                    .font(style.font)
                    .foregroundStyle(colour)
                    .animation(fades ? .easeOut(duration: LyricsValues.Lines.startFade) : nil, value: colour)
                    .contentShape(.rect)
                    .onTapGesture { onWord() }
            }
        }
    }
}

/// The line being sung (word sync), redrawn every frame on its own: the white fill with its soft
/// edge runs through the letters, and each letter rises, grows and glows as the fill reaches it.
private struct SungLine: View {
    let player: Player
    let lyrics: Lyrics
    let lineIndex: Int
    let style: LyricsTextStyle
    let running: Bool
    let reduceMotion: Bool
    let onWord: () -> Void

    private typealias L = LyricsValues

    var body: some View {
        let pieces = LyricsTiming.pieces(lyrics.lines[lineIndex])
        TimelineView(.animation(paused: !running)) { _ in
            let time: Double = player.elapsedSeconds
            WordFlow(spacing: style.spaceWidth, rowHeight: style.lineHeight) {
                ForEach(pieces.groups.indices, id: \.self) { (g: Int) in
                    HStack(spacing: 0) {
                        ForEach(pieces.groups[g], id: \.self) { (k: Int) in
                            letters(pieces.texts[k],
                                    span: LyricsTiming.wordSpan(lyrics, line: lineIndex, word: k, count: pieces.texts.count),
                                    time: time)
                        }
                    }
                    .contentShape(.rect)
                    .onTapGesture { onWord() }
                }
            }
        }
    }

    private func letters(_ text: String, span: (start: Double, end: Double), time: Double) -> some View {
        let characters: [Character] = Array(text)
        let front: Double = LyricsTiming.fillFront(span: span, time: time)
        return HStack(spacing: 0) {
            ForEach(characters.indices, id: \.self) { (i: Int) in
                letter(characters[i], index: i, count: characters.count, front: front, span: span, time: time)
            }
        }
    }

    private func letter(_ character: Character, index: Int, count: Int, front: Double,
                        span: (start: Double, end: Double), time: Double) -> some View {
        let fill = LyricsTiming.letterFill(front: front, letter: index, count: count)
        let lift: CGFloat = reduceMotion
            ? 0 : CGFloat(LyricsTiming.letterLift(span: span, letter: index, count: count, time: time))
        let gradient = LinearGradient(colors: [L.Lines.sung, L.Lines.dim],
                                      startPoint: UnitPoint(x: fill.from, y: 0.5),
                                      endPoint: UnitPoint(x: fill.to, y: 0.5))
        let glow: Color = .white.opacity(L.Letter.glowOpacity * Double(lift))
        return Text(String(character))
            .font(style.font)
            .foregroundStyle(gradient)
            .shadow(color: glow, radius: L.Letter.glowRadius * lift)
            .scaleEffect(1 + L.Letter.grow * lift, anchor: UnitPoint(x: 0.5, y: 0.8))
            .offset(y: -L.Letter.lift * lift)
    }
}

/// Three dots in a gap. They always keep their space (so nothing moves when they show); while
/// they show they fill one after another and breathe, redrawn on their own.
private struct DotsRow: View {
    let player: Player
    let start: Double
    let end: Double
    let shown: Bool
    let running: Bool
    let reduceMotion: Bool

    private typealias L = LyricsValues

    var body: some View {
        Group {
            if shown {
                TimelineView(.animation(paused: !running)) { context in
                    let state = LyricsTiming.dots(start: start, end: end, time: player.elapsedSeconds)
                    let clock: Double = context.date.timeIntervalSinceReferenceDate
                    let phase: Double = clock.truncatingRemainder(dividingBy: L.Dots.breathePeriod) / L.Dots.breathePeriod
                    let breathe: CGFloat = running && !reduceMotion ? CGFloat((1 - cos(2 * Double.pi * phase)) / 2) : 0
                    dots(fill: state.fill)
                        .scaleEffect(1 + (L.Dots.breatheScale - 1) * breathe, anchor: .leading)
                }
            } else {
                dots(fill: [0, 0, 0])
            }
        }
        .frame(height: L.Dots.size, alignment: .leading)
        .opacity(shown ? 1 : 0)
        .animation(.easeOut(duration: L.Lines.doneFade), value: shown)
        .padding(.bottom, L.Lines.gap)
    }

    private func dots(fill: [Double]) -> some View {
        HStack(spacing: L.Dots.spacing) {
            ForEach(0..<3, id: \.self) { (k: Int) in
                Circle()
                    .fill(Self.colour.opacity(L.Dots.dim + (1 - L.Dots.dim) * fill[k]))
                    .frame(width: L.Dots.size, height: L.Dots.size)
            }
        }
    }

    private static let colour = Color(.sRGB, red: 244.0 / 255, green: 246.0 / 255, blue: 247.0 / 255, opacity: 1)
}

/// Words left to right, wrapping at the width; every row is `rowHeight` tall, words centred in it.
struct WordFlow: Layout {
    let spacing: CGFloat
    let rowHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = layoutRows(subviews, width: width)
        let used = rows.map { $0.width }.max() ?? 0
        return CGSize(width: proposal.width ?? used, height: CGFloat(rows.count) * rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (r, row) in layoutRows(subviews, width: bounds.width).enumerated() {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + CGFloat(r) * rowHeight + (rowHeight - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private func layoutRows(_ subviews: Subviews, width: CGFloat) -> [(indices: [Int], width: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat)] = []
        var current: [Int] = []
        var x: CGFloat = 0
        for index in subviews.indices {
            let w = subviews[index].sizeThatFits(.unspecified).width
            if !current.isEmpty, x + spacing + w > width {
                rows.append((current, x))
                current = []
                x = 0
            }
            x += (current.isEmpty ? 0 : spacing) + w
            current.append(index)
        }
        if !current.isEmpty { rows.append((current, x)) }
        return rows
    }
}
