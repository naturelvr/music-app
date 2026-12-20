import SwiftUI
import UIKit

/// The lyrics lines of Now Playing (0.17.0), 1:1 from `design/phase5/LyricsDemo.html` (v2).
/// Fills the screen under the header and the controls; a mask fades the lines out above y 236
/// and above the controls (or near the bottom while they are hidden). Touches above y 236 are
/// left to Now Playing (swipe down to close).
///
/// Redrawn every frame only while it is open, on screen, the app is active and music plays
/// (`running`); otherwise it holds still.
struct LyricsPanel: View {
    let player: Player
    let service: LyricsService
    let running: Bool
    let controlsShown: Bool
    let reduceMotion: Bool
    /// A scroll by hand (shows the controls again, restarts their 4 s).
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
                            onTouch: onTouch, onToggleControls: onToggleControls)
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

/// The touch area of the lines: below y 236 (above it, a drag closes Now Playing).
private struct LowerArea: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: LyricsValues.Mask.topOpaque, width: rect.width,
                    height: max(0, rect.maxY - LyricsValues.Mask.topOpaque)))
    }
}

/// The lines. Our own scroll (not a ScrollView) so each row can glide on its own: on a line
/// change every row moves 0.5 s and each row further down starts 0.045 s later. The held row's
/// top sits at y 330. A drag scrolls by hand (with momentum): rows go sharp, the sung line keeps
/// lighting up, and auto-scroll glides back 3 s after the finger lets go.
private struct LyricsLines: View {
    let player: Player
    let lyrics: Lyrics
    let running: Bool
    let reduceMotion: Bool
    let onTouch: () -> Void
    let onToggleControls: () -> Void
    private let items: [LyricsTiming.Item]

    private typealias L = LyricsValues

    private enum Motion { case auto, dragging, fling }

    /// Rows' offset on screen: a row's top is at its layout top + this.
    @State private var scrollY: CGFloat = LyricsValues.Lines.firstTop
    @State private var motion: Motion = .auto
    @State private var manual = false
    @State private var manualRelease = 0
    @State private var dragStart: CGFloat?
    /// Each row's top in the column, measured, and the column's height.
    @State private var tops: [Int: CGFloat] = [:]
    @State private var columnHeight: CGFloat = 0
    @State private var held: Int?

    init(player: Player, lyrics: Lyrics, running: Bool, reduceMotion: Bool, onTouch: @escaping () -> Void,
         onToggleControls: @escaping () -> Void) {
        self.player = player
        self.lyrics = lyrics
        self.running = running
        self.reduceMotion = reduceMotion
        self.onTouch = onTouch
        self.onToggleControls = onToggleControls
        items = LyricsTiming.items(lyrics)
    }

    private var synced: Bool { lyrics.sync != .plain }

    var body: some View {
        TimelineView(.animation(minimumInterval: lyrics.sync == .word ? nil : 1.0 / 30,
                                paused: !running || !synced)) { context in
            let time: Double = player.elapsedSeconds
            let anchor: Int? = LyricsTiming.anchor(items, lyrics, time: time)
            column(time: time, anchor: anchor, clock: context.date.timeIntervalSinceReferenceDate)
                .onChange(of: anchor, initial: true) { _, value in held = value }
        }
        .frame(width: NowPlayingValues.canvasWidth, height: NowPlayingValues.canvasHeight, alignment: .topLeading)
        .contentShape(LowerArea())
        .onTapGesture { onToggleControls() }
        .gesture(handScroll)
        // Back to auto-scroll 3 s after the last hand scroll.
        .task(id: manualRelease) {
            guard manual else { return }
            try? await Task.sleep(for: .seconds(L.Timing.manualResume))
            guard !Task.isCancelled, dragStart == nil else { return }
            manual = false
        }
        .onChange(of: held) { _, _ in autoScroll(animated: true) }
        .onChange(of: manual) { _, isManual in
            if !isManual {
                motion = .auto
                autoScroll(animated: true)
            }
        }
        .onChange(of: tops[held ?? -1]) { _, _ in autoScroll(animated: false) }
    }

    // MARK: Scrolling

    /// The held row's top to y 330 (before the first line: the first row at y 410).
    private func autoScroll(animated: Bool) {
        guard !manual, synced, dragStart == nil else { return }
        var y = L.Lines.firstTop
        if let held {
            guard let top = tops[held] else { return }
            y = L.Lines.currentTop - top
        }
        guard y != scrollY else { return }
        motion = .auto
        if animated, !reduceMotion {
            scrollY = y
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { scrollY = y }
        }
    }

    /// Hand scrolling stops with the first row at y 410 or the last rows above the controls.
    private func clamped(_ y: CGFloat) -> CGFloat {
        let lowest = min(L.Lines.firstTop, L.Lines.handScrollBottom - columnHeight)
        return min(L.Lines.firstTop, max(lowest, y))
    }

    private var handScroll: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                if dragStart == nil {
                    dragStart = scrollY
                    motion = .dragging
                    manual = true
                    onTouch()
                }
                scrollY = clamped((dragStart ?? scrollY) + value.translation.height)
            }
            .onEnded { value in
                let target = clamped((dragStart ?? scrollY) + value.predictedEndTranslation.height)
                dragStart = nil
                motion = reduceMotion ? .dragging : .fling
                scrollY = target
                manualRelease += 1
            }
    }

    /// Per row: auto glides with the stagger, dragging follows the finger, a fling eases out.
    private func rowAnimation(_ index: Int) -> Animation? {
        switch motion {
        case .dragging:
            return nil
        case .fling:
            return .timingCurve(0.2, 0.8, 0.2, 1, duration: L.Timing.flingDuration)
        case .auto:
            guard !reduceMotion else { return nil }
            let steps = min(L.Timing.staggerRows, max(0, index - (held ?? 0)))
            return .timingCurve(0.2, 0.8, 0.2, 1, duration: L.Timing.glideDuration)
                .delay(Double(steps) * L.Timing.staggerDelay)
        }
    }

    // MARK: Rows

    private func column(time: Double, anchor: Int?, clock: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { (index: Int) in
                placedRow(index, time: time, anchor: anchor, clock: clock)
            }
        }
        .frame(width: L.Lines.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .coordinateSpace(.named(Self.columnSpace))
        .onGeometryChange(for: CGFloat.self) { (proxy: GeometryProxy) -> CGFloat in
            proxy.size.height
        } action: { (height: CGFloat) in
            columnHeight = height
        }
        .padding(.leading, L.Lines.x)
    }

    private func placedRow(_ index: Int, time: Double, anchor: Int?, clock: Double) -> some View {
        let blur: Double = LyricsTiming.blur(items: items, lyrics: lyrics, index: index, anchor: anchor, time: time,
                                             manual: manual)
        return row(index, time: time, clock: clock)
            .onGeometryChange(for: CGFloat.self) { (proxy: GeometryProxy) -> CGFloat in
                proxy.frame(in: .named(Self.columnSpace)).minY
            } action: { (top: CGFloat) in
                tops[index] = top
            }
            .blur(radius: CGFloat(blur))
            .animation(.easeOut(duration: L.Lines.blurFade), value: blur)
            .offset(y: scrollY)
            .animation(rowAnimation(index), value: scrollY)
    }

    private func row(_ index: Int, time: Double, clock: Double) -> AnyView {
        switch items[index] {
        case let .dots(start, end):
            return AnyView(dots(start: start, end: end, time: time, clock: clock))
        case let .group(group):
            return AnyView(groupView(group, time: time))
        }
    }

    /// A main line with its background-vocal lines 3 pt under it.
    private func groupView(_ group: LyricsTiming.Group, time: Double) -> some View {
        VStack(alignment: .leading, spacing: L.Background.gapAbove) {
            ForEach(group.lines, id: \.self) { (lineIndex: Int) in
                lineView(lineIndex, seekTo: lyrics.lines[group.main].start, time: time)
            }
        }
        .padding(.bottom, L.Lines.gap)
    }

    /// Three dots in a gap: they take space only while current (or while scrolling by hand,
    /// invisible), fill one after another and breathe while music plays.
    @ViewBuilder
    private func dots(start: Double, end: Double, time: Double, clock: Double) -> some View {
        let state = LyricsTiming.dots(start: start, end: end, time: time)
        if state.shown || manual {
            let phase: Double = clock.truncatingRemainder(dividingBy: L.Dots.breathePeriod) / L.Dots.breathePeriod
            let breathing: Bool = state.shown && running && !reduceMotion
            let breathe: CGFloat = breathing ? CGFloat((1 - cos(2 * Double.pi * phase)) / 2) : 0
            let scale: CGFloat = 1 + (L.Dots.breatheScale - 1) * breathe
            HStack(spacing: L.Dots.spacing) {
                ForEach(0..<3, id: \.self) { (k: Int) in
                    dot(fill: state.fill[k])
                }
            }
            .scaleEffect(scale, anchor: .leading)
            .frame(height: L.Dots.size)
            .opacity(state.shown ? 1 : 0)
            .padding(.bottom, L.Lines.gap)
        }
    }

    private func dot(fill: Double) -> some View {
        let opacity: Double = L.Dots.dim + (1 - L.Dots.dim) * fill
        return Circle()
            .fill(Self.dotColour.opacity(opacity))
            .frame(width: L.Dots.size, height: L.Dots.size)
    }

    // MARK: Lines

    @ViewBuilder
    private func lineView(_ lineIndex: Int, seekTo: Double, time: Double) -> some View {
        let line = lyrics.lines[lineIndex]
        let style = TextStyle(background: line.isBackground)
        if !synced {
            Text(line.text)
                .font(style.font)
                .lineSpacing(style.lineHeight - style.uiFont.lineHeight)
                .foregroundStyle(L.Lines.plain)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: L.Lines.width, alignment: .leading)
        } else {
            let state: LyricsTiming.LineState = LyricsTiming.state(lyrics, line: lineIndex, time: time)
            let pieces = LyricsTiming.pieces(line)
            let lineEnd: Double = LyricsTiming.lineEnd(lyrics, lineIndex)
            let animating: Bool = lyrics.sync == .word
                && (state == .active || (state == .done && time < lineEnd + LyricsTiming.letterSettle + 0.2))
            WordFlow(spacing: style.spaceWidth, rowHeight: style.lineHeight) {
                ForEach(pieces.groups.indices, id: \.self) { (g: Int) in
                    word(pieces.groups[g], texts: pieces.texts, lineIndex: lineIndex, state: state,
                         animating: animating, style: style, time: time)
                        .contentShape(.rect)
                        .onTapGesture { seek(to: seekTo) }
                }
            }
            .frame(width: L.Lines.width, alignment: .leading)
            // A sung line stays white and fades to dim over 0.3 s.
            .opacity(state == .done ? L.Lines.doneOpacity : 1)
            .animation(.easeOut(duration: L.Lines.doneFade), value: state == .done)
        }
    }

    /// One word on screen. While its line is sung (word sync), letter by letter: the white fill
    /// with its soft edge runs through the letters, and each letter rises, grows and glows as the
    /// fill reaches it. Otherwise the whole word: dim before it is sung, white after (line sync:
    /// white while the line is sung).
    private func word(_ group: [Int], texts: [String], lineIndex: Int, state: LyricsTiming.LineState,
                      animating: Bool, style: TextStyle, time: Double) -> AnyView {
        if animating {
            return AnyView(HStack(spacing: 0) {
                ForEach(group, id: \.self) { (k: Int) in
                    letters(texts[k], span: LyricsTiming.wordSpan(lyrics, line: lineIndex, word: k, count: texts.count),
                            style: style, time: time)
                }
            })
        }
        let text = group.map { texts[$0] }.joined()
        let colour: Color = state == .upcoming ? L.Lines.dim : L.Lines.sung
        return AnyView(Text(text).font(style.font).kerning(0).foregroundStyle(colour))
    }

    private func letters(_ text: String, span: (start: Double, end: Double), style: TextStyle, time: Double) -> some View {
        let characters: [Character] = Array(text)
        let front: Double = LyricsTiming.fillFront(span: span, time: time)
        return HStack(spacing: 0) {
            ForEach(characters.indices, id: \.self) { (i: Int) in
                letter(characters[i], index: i, count: characters.count, front: front, span: span, style: style,
                       time: time)
            }
        }
    }

    private func letter(_ character: Character, index: Int, count: Int, front: Double,
                        span: (start: Double, end: Double), style: TextStyle, time: Double) -> some View {
        let fill = LyricsTiming.letterFill(front: front, letter: index, count: count)
        let lift: CGFloat = reduceMotion
            ? 0 : CGFloat(LyricsTiming.letterLift(span: span, letter: index, count: count, time: time))
        let gradient = LinearGradient(colors: [L.Lines.sung, L.Lines.dim],
                                      startPoint: UnitPoint(x: fill.from, y: 0.5),
                                      endPoint: UnitPoint(x: fill.to, y: 0.5))
        let glow: Color = .white.opacity(L.Letter.glowOpacity * Double(lift))
        return Text(String(character))
            .font(style.font)
            .kerning(0)
            .foregroundStyle(gradient)
            .shadow(color: glow, radius: L.Letter.glowRadius * lift)
            .scaleEffect(1 + L.Letter.grow * lift, anchor: UnitPoint(x: 0.5, y: 0.8))
            .offset(y: -L.Letter.lift * lift)
    }

    private func seek(to start: Double) {
        player.seek(to: start)
        manual = false
    }

    @MainActor
    private struct TextStyle {
        let font: Font
        let uiFont: UIFont
        let lineHeight: CGFloat
        let spaceWidth: CGFloat

        init(background: Bool) {
            if background {
                font = LyricsLines.backgroundFont
                uiFont = LyricsLines.backgroundUIFont
                lineHeight = LyricsValues.Background.lineHeight
                spaceWidth = LyricsLines.backgroundSpace
            } else {
                font = LyricsLines.mainFont
                uiFont = LyricsLines.mainUIFont
                lineHeight = LyricsValues.Lines.lineHeight
                spaceWidth = LyricsLines.mainSpace
            }
        }
    }

    nonisolated private static let columnSpace = "lyricsColumn"
    private static let dotColour = Color(.sRGB, red: 244.0 / 255, green: 246.0 / 255, blue: 247.0 / 255, opacity: 1)
    private static let mainFont = Font.system(size: LyricsValues.Lines.fontSize, weight: LyricsValues.Lines.fontWeight)
    private static let backgroundFont = Font.system(size: LyricsValues.Background.fontSize,
                                                    weight: LyricsValues.Background.fontWeight)
    private static let mainUIFont = UIFont.systemFont(ofSize: LyricsValues.Lines.fontSize, weight: .bold)
    private static let backgroundUIFont = UIFont.systemFont(ofSize: LyricsValues.Background.fontSize, weight: .semibold)
    private static let mainSpace: CGFloat = (" " as NSString).size(withAttributes: [.font: mainUIFont]).width
    private static let backgroundSpace: CGFloat = (" " as NSString).size(withAttributes: [.font: backgroundUIFont]).width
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
