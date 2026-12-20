import SwiftUI
import UIKit

/// The lyrics lines of Now Playing (0.17.0), 1:1 from `design/phase5/LyricsDemo.html`.
/// Fills the screen under the header and the controls; a mask fades the lines out above y 236
/// and above the controls (or near the bottom while they are hidden).
///
/// Redrawn every frame only while it is open, on screen, the app is active and music plays
/// (`running`); otherwise it holds still.
struct LyricsPanel: View {
    let player: Player
    let service: LyricsService
    let running: Bool
    let controlsShown: Bool
    let reduceMotion: Bool
    /// Any touch on the lyrics (shows the controls again, restarts their 4 s).
    let onTouch: () -> Void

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
                LyricsScroll(player: player, lyrics: lyrics, running: running, reduceMotion: reduceMotion,
                             onTouch: onTouch)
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
            .contentShape(.rect)
            .onTapGesture { onTouch() }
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

/// The scrolling lines. Auto-scroll keeps the current line's top at y 330; scrolling by hand
/// makes every line sharp and dim, and auto-scroll comes back 3 s after the finger lets go.
private struct LyricsScroll: View {
    let player: Player
    let lyrics: Lyrics
    let running: Bool
    let reduceMotion: Bool
    let onTouch: () -> Void

    private typealias L = LyricsValues

    @State private var position = ScrollPosition(point: .zero)
    @State private var manual = false
    @State private var manualRelease = 0
    /// Each item's top in the scroll content, measured.
    @State private var tops: [Int: CGFloat] = [:]
    @State private var shownCurrent: Int?

    private var items: [LyricsTiming.Item] { LyricsTiming.items(lyrics) }
    private var synced: Bool { lyrics.sync != .plain }

    var body: some View {
        let items = self.items
        TimelineView(.animation(minimumInterval: lyrics.sync == .word ? nil : 1.0 / 30,
                                paused: !running || !synced)) { context in
            let time = player.elapsedSeconds
            let current = LyricsTiming.current(items, lyrics, time: time)
            let breathe = context.date.timeIntervalSinceReferenceDate
            ScrollView(.vertical) {
                linesColumn(items: items, current: current, time: time, clock: breathe)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($position)
            .onScrollPhaseChange { _, phase in
                // A finger on the lines (or their fling): hand scrolling until 3 s after the last one.
                if phase == .interacting || phase == .decelerating {
                    if !manual { manual = true }
                    manualRelease += 1
                    onTouch()
                }
            }
            .onChange(of: current) { _, value in
                shownCurrent = value
            }
            .onAppear { shownCurrent = current }
        }
        // Back to auto-scroll 3 s after the last hand scroll.
        .task(id: manualRelease) {
            guard manual else { return }
            try? await Task.sleep(for: .seconds(L.Timing.manualResume))
            guard !Task.isCancelled else { return }
            manual = false
        }
        .onChange(of: shownCurrent) { _, value in scroll(to: value, animated: true) }
        .onChange(of: manual) { _, isManual in if !isManual { scroll(to: shownCurrent, animated: true) } }
        .onChange(of: tops[shownCurrent ?? -1]) { _, _ in scroll(to: shownCurrent, animated: false) }
    }

    /// Every row, each reporting its top in the scroll content.
    private func linesColumn(items: [LyricsTiming.Item], current: Int?, time: Double, clock: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { (index: Int) in
                measuredRow(index, items: items, current: current, time: time, clock: clock)
            }
        }
        .frame(width: L.Lines.width, alignment: .leading)
        .padding(.leading, L.Lines.x)
        .padding(.top, L.Lines.firstTop)
        .padding(.bottom, NowPlayingValues.canvasHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Tops are measured in the whole scroll content (padding included), as the scroll offset is.
        .coordinateSpace(.named(Self.contentSpace))
        .contentShape(.rect)
        .onTapGesture { onTouch() }
    }

    nonisolated private static let contentSpace = "lyricsContent"

    private func measuredRow(_ index: Int, items: [LyricsTiming.Item], current: Int?, time: Double,
                             clock: Double) -> some View {
        let content: AnyView = row(index, items: items, current: current, time: time, clock: clock)
        return content.onGeometryChange(for: CGFloat.self) { (proxy: GeometryProxy) -> CGFloat in
            proxy.frame(in: .named(Self.contentSpace)).minY
        } action: { (top: CGFloat) in
            tops[index] = top
        }
    }

    /// Current item's top to y 330 (before the first line: offset 0, first line at y 410).
    private func scroll(to current: Int?, animated: Bool) {
        guard !manual, synced else { return }
        var y: CGFloat = 0
        if let current {
            guard let top = tops[current] else { return }
            y = max(0, top - L.Lines.currentTop)
        }
        if animated, !reduceMotion {
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: L.Timing.scrollDuration)) { position.scrollTo(y: y) }
        } else {
            position.scrollTo(y: y)
        }
    }

    // MARK: Rows

    private func row(_ index: Int, items: [LyricsTiming.Item], current: Int?, time: Double, clock: Double) -> AnyView {
        switch items[index] {
        case let .dots(start, end):
            AnyView(dots(start: start, end: end, active: index == current, time: time, clock: clock))
        case let .line(lineIndex):
            AnyView(line(lineIndex, index: index, items: items, current: current, time: time))
        }
    }

    /// Three dots in a gap: they take space only while current (or while scrolling by hand,
    /// invisible), fill one after another and breathe while music plays.
    @ViewBuilder
    private func dots(start: Double, end: Double, active: Bool, time: Double, clock: Double) -> some View {
        let state = LyricsTiming.dots(start: start, end: end, time: time)
        let shown = active && state.shown
        if shown || manual {
            let phase: Double = clock.truncatingRemainder(dividingBy: L.Dots.breathePeriod) / L.Dots.breathePeriod
            let breathing: Bool = shown && running && !reduceMotion
            let breathe: CGFloat = breathing ? CGFloat((1 - cos(2 * Double.pi * phase)) / 2) : 0
            let scale: CGFloat = 1 + (L.Dots.breatheScale - 1) * breathe
            HStack(spacing: L.Dots.spacing) {
                ForEach(0..<3, id: \.self) { (k: Int) in
                    dot(fill: state.fill[k])
                }
            }
            .scaleEffect(scale, anchor: .leading)
            .frame(height: L.Dots.size)
            .opacity(shown ? 1 : 0)
            .padding(.bottom, L.Lines.gap)
        }
    }

    private func dot(fill: Double) -> some View {
        let opacity: Double = L.Dots.dim + (1 - L.Dots.dim) * fill
        return Circle()
            .fill(Self.dotColour.opacity(opacity))
            .frame(width: L.Dots.size, height: L.Dots.size)
    }

    private static let dotColour = Color(.sRGB, red: 244.0 / 255, green: 246.0 / 255, blue: 247.0 / 255, opacity: 1)

    @ViewBuilder
    private func line(_ lineIndex: Int, index: Int, items: [LyricsTiming.Item], current: Int?, time: Double) -> some View {
        let line = lyrics.lines[lineIndex]
        if !synced {
            Text(line.text)
                .font(.system(size: L.Lines.fontSize, weight: L.Lines.fontWeight))
                .lineSpacing(L.Lines.lineHeight - Self.font.lineHeight)
                .foregroundStyle(L.Lines.plain)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: L.Lines.width, alignment: .leading)
                .padding(.bottom, L.Lines.gap)
        } else {
            let active = !manual && LyricsTiming.isActive(items, lyrics, index: index, current: current, time: time)
            let blur: Double = LyricsTiming.blur(items: items, lyrics: lyrics, index: index, current: current, time: time,
                                         manual: manual)
            let onCurrent = index == current && !manual
            let pieces = LyricsTiming.pieces(line)
            WordFlow(spacing: Self.spaceWidth, rowHeight: L.Lines.lineHeight) {
                ForEach(pieces.groups.indices, id: \.self) { (g: Int) in
                    wordGroup(pieces.groups[g], texts: pieces.texts, lineIndex: lineIndex, onCurrent: onCurrent,
                              active: active, time: time)
                }
            }
            .frame(width: L.Lines.width, alignment: .leading)
            .blur(radius: CGFloat(blur))
            .animation(.easeOut(duration: L.Lines.blurFade), value: blur)
            .padding(.bottom, L.Lines.gap)
            .contentShape(.rect)
            .onTapGesture {
                player.seek(to: line.start)
                manual = false
                onTouch()
            }
        }
    }

    /// One word on screen: its pieces side by side, never wrapped inside.
    private func wordGroup(_ group: [Int], texts: [String], lineIndex: Int, onCurrent: Bool, active: Bool,
                           time: Double) -> some View {
        HStack(spacing: 0) {
            ForEach(group, id: \.self) { (k: Int) in
                piece(texts[k], lineIndex: lineIndex, k: k, count: texts.count, onCurrent: onCurrent,
                      active: active, time: time)
            }
        }
    }

    /// One word (or syllable). Word sync: a white fill with an 18 % soft edge runs across it
    /// while it is sung, and it rises 2 pt with a glow. Line sync: the whole line turns white.
    private func piece(_ text: String, lineIndex: Int, k: Int, count: Int, onCurrent: Bool, active: Bool,
                       time: Double) -> AnyView {
        let base: Text = Text(text).font(.system(size: L.Lines.fontSize, weight: L.Lines.fontWeight))
        guard lyrics.sync == .word else {
            let colour: Color = active ? L.Lines.sung : L.Lines.dim
            return AnyView(base.foregroundStyle(colour))
        }
        let span = LyricsTiming.wordSpan(lyrics, line: lineIndex, word: k, count: count)
        let fill: Double = LyricsTiming.fill(span: span, onCurrentLine: onCurrent, time: time, manual: manual) / 100
        let lift: Double = reduceMotion
            ? 0 : LyricsTiming.lift(span: span, onCurrentLine: onCurrent, time: time, manual: manual)
        let gradient = LinearGradient(colors: [L.Lines.sung, L.Lines.dim],
                                      startPoint: UnitPoint(x: fill, y: 0.5),
                                      endPoint: UnitPoint(x: fill + L.Word.edge, y: 0.5))
        let glow: Color = .white.opacity(L.Word.glowOpacity * lift)
        let radius: CGFloat = L.Word.glowRadius * CGFloat(lift)
        let rise: CGFloat = -L.Word.lift * CGFloat(lift)
        return AnyView(base.foregroundStyle(gradient).shadow(color: glow, radius: radius).offset(y: rise))
    }

    private static let font = UIFont.systemFont(ofSize: LyricsValues.Lines.fontSize, weight: .bold)
    private static let spaceWidth: CGFloat = (" " as NSString).size(withAttributes: [.font: font]).width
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
