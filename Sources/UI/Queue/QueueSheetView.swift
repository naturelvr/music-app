import SwiftUI

/// The Queue sheet inside Now Playing (0.14.0), from the boards Queue and QueueShuffleRepeat (0.26.0:
/// a swipe removes a song, no edit mode). Liquid Glass over Now Playing's moving background (Nikola,
/// 16 Dec): no fixed colour, so the panel takes the current song's colours through the glass.
///
/// Shows: the playing song, then the songs after it in the order they will play
/// (`Player.shownUpcoming`): songs added with Add to Queue first ("Next in queue"), then the rest
/// of the list from the next song on, or the autoplay songs ("Next up: Recommended tracks", shuffle
/// off only). At most 30 rows at first, 30 more when scrolling near the end.
struct QueueSheetView: View {
    let player: Player
    let close: () -> Void
    let openTimer: () -> Void

    private typealias S = QueueValues.Sheet
    private typealias Hd = QueueValues.Header
    private typealias N = QueueValues.NowRow

    @State private var window = QueueValues.List.window
    /// The topmost visible row (the pinned label follows its section).
    @State private var topRow: UUID?

    private var showsPause: Bool { [.playing, .buffering, .resolving].contains(player.state) }

    var body: some View {
        let upcoming = player.shownUpcoming
        let shown = Array(upcoming.prefix(window))
        let entries = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, $0) })
        let sections = makeSections(shown.map(\.id), entries: entries)
        // Pinned label (0.14.1): shown when any section has one; its text follows
        // the section of the topmost visible row. A section without a label (the list after added
        // songs) fades the text out; the divider stays.
        let hasLabel = sections.contains { $0.label != nil }
        let label = (sections.first { section in topRow.map { section.ids.contains($0) } ?? false } ?? sections.first)?.label
        let listTop = hasLabel ? QueueValues.List.scrollTopLabel : QueueValues.List.scrollTopNoLabel
        let listBottom = QueueValues.List.scrollBottom

        ZStack(alignment: .topLeading) {
            Color.white.opacity(S.fillOpacity)
            handle
            header
            nowRow
            if hasLabel { pinnedLabel(label) }
            QueueListView(
                sections: sections, entries: entries,
                onTap: { player.playFromQueue($0) },
                onRemove: { id in
                    player.remove([id])
                    Haptics.light()
                },
                onMove: { id, to in player.moveUpcoming(id, to: to) },
                onNearEnd: { if window < upcoming.count { window += QueueValues.List.window } },
                onTopRow: { id in if topRow != id { topRow = id } })
                .frame(width: S.width, height: listBottom - listTop)
                .offset(y: listTop)
            buttons
        }
        .frame(width: S.width, height: S.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: S.radius))
        .glassEffect(.regular, in: .rect(cornerRadius: S.radius))
        .overlay {
            RoundedRectangle(cornerRadius: S.radius)
                .strokeBorder(S.border, lineWidth: S.borderWidth)
                .allowsHitTesting(false)
        }
        .foregroundStyle(HomeValues.Colours.textMain)
    }

    /// Divider at 142.4 and the label at 154: pinned, never scroll. Cross-fades when it changes.
    private func pinnedLabel(_ text: String?) -> some View {
        typealias L = QueueValues.List
        return Group {
            L.divider
                .frame(width: S.width, height: 1)
                .offset(y: L.dividerY)
            ZStack(alignment: .leading) {
                if let text {
                    Text(text)
                        .font(.system(size: L.labelSize))
                        .foregroundStyle(HomeValues.Colours.textMain.opacity(L.labelOpacity))
                        .lineLimit(1)
                        .id(text)
                        .transition(.opacity)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .frame(width: S.width - 2 * Hd.titleX, height: L.labelLineHeight, alignment: .leading)
            .animation(.easeInOut(duration: L.labelFade), value: text)
            .offset(x: Hd.titleX, y: L.labelY + QueueText.label)
        }
        .allowsHitTesting(false)
    }

    private func makeSections(_ ids: [UUID], entries: [UUID: QueueEntry]) -> [QueueListView.Section] {
        let parts = QueueOrdering.split(shown: ids) { entries[$0]?.source == .userAdded }
        var sections: [QueueListView.Section] = []
        if !parts.added.isEmpty {
            sections.append(.init(id: 0, label: QueueStrings.nextInQueue, ids: parts.added))
        }
        if !parts.rest.isEmpty {
            // Autoplay queues only, and only with shuffle off (Nikola); lists get no label.
            let label = player.context?.kind == .single && !player.shuffle ? QueueStrings.recommended : nil
            sections.append(.init(id: 1, label: label, ids: parts.rest))
        }
        return sections
    }

    // MARK: Top

    private var handle: some View {
        typealias H = QueueValues.Handle
        return Capsule()
            .fill(H.colour)
            .frame(width: H.width, height: H.height)
            .offset(x: H.x, y: H.y)
            .allowsHitTesting(false)
    }

    private var header: some View {
        Group {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(QueueStrings.title)
                    .font(.system(size: Hd.titleSize, weight: .bold))
                    .tracking(Hd.titleTracking)
            }
            .lineLimit(1)
            .frame(height: Hd.titleLineHeight)
            .offset(x: Hd.titleX, y: Hd.titleY + QueueText.title)
            .allowsHitTesting(false)
            .accessibilityAddTraits(.isHeader)

            if let context = player.context {
                HStack(spacing: 0) {
                    Text(QueueStrings.playing + " ").foregroundStyle(HomeValues.Colours.textMain.opacity(Hd.playingDim))
                    Text(QueueStrings.contextName(context.name)).truncationMode(.tail)
                }
                    .font(.system(size: Hd.playingSize))
                    .lineLimit(1)
                    .frame(width: S.width - 2 * Hd.titleX, height: Hd.playingLineHeight, alignment: .leading)
                    .offset(x: Hd.titleX, y: Hd.playingY + QueueText.playing)
                    .allowsHitTesting(false)
            }

        }
    }

    private var nowRow: some View {
        let coverY = N.coverY
        let problem = player.problem
        let entry = player.currentEntry
        let textWidth = S.width - N.textX - N.textRight
        return Group {
            CoverArt(url: entry?.song?.artworkURL, size: QueueValues.Rows.coverSize)
                .clipShape(.rect(cornerRadius: QueueValues.Rows.coverRadius))
                .offset(x: N.coverX, y: coverY)
                .allowsHitTesting(false)
            Text(entry?.title ?? "")
                .font(.system(size: QueueValues.Rows.titleSize))
                .foregroundStyle(AppAccent.color)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: textWidth, height: QueueValues.Rows.titleLineHeight, alignment: .leading)
                .offset(x: N.textX, y: coverY + N.titleDY + QueueText.rowTitle)
                .allowsHitTesting(false)
            QueueSubtitle(song: entry?.song, fallback: "")
                .frame(width: textWidth, height: QueueValues.Rows.subtitleLineHeight, alignment: .leading)
                .clipped()
                .offset(x: N.textX, y: coverY + N.subtitleDY + QueueText.rowSubtitle)
                .allowsHitTesting(false)
            Button { player.playPauseTapped() } label: {
                Group {
                    if problem != nil, player.canRetry {
                        Image(systemName: "arrow.clockwise").font(.system(size: N.buttonIconSize, weight: .bold))
                    } else {
                        SymbolIcon(name: problem == nil && showsPause ? AppSymbol.pause : AppSymbol.play,
                                   width: N.buttonIconSize * 0.62)
                            .frame(width: N.buttonIconSize, height: N.buttonIconSize)
                            .opacity(problem == nil ? 1 : NowPlayingValues.Transport.offOpacity)
                            .loadingPulse(player.showsLoading && problem == nil)
                    }
                }
                    .foregroundStyle(N.buttonInk)
                    .frame(width: N.buttonSize, height: N.buttonSize)
                    .background(N.buttonFill, in: .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(problem != nil ? PlaybackStrings.retry : showsPause ? QueueStrings.pause : QueueStrings.play)
            .offset(x: N.buttonX - (44 - N.buttonSize) / 2, y: coverY + N.buttonDY - (44 - N.buttonSize) / 2)
        }
    }

    // MARK: Bottom

    private var buttons: some View {
        typealias B = QueueValues.Buttons
        let accent = AppAccent.color
        let ink = HomeValues.Colours.textMain
        return Group {
            barButton(x: B.xs[0], label: QueueStrings.shuffleButton, on: player.shuffle,
                      accessibility: QueueStrings.shuffle(on: player.shuffle), action: { player.toggleShuffle() }) {
                IconImage(name: NowPlayingValues.Icon.shuffle, width: B.shuffleIconWidth, height: B.shuffleIconHeight)
                    .foregroundStyle(player.shuffle ? accent : ink)
            }
            barButton(x: B.xs[1], label: player.repeatMode == .one ? QueueStrings.repeatOneButton : QueueStrings.repeatButton,
                      on: player.repeatMode != .off, accessibility: QueueStrings.repeatLabel(player.repeatMode),
                      action: { player.cycleRepeat() }) {
                IconImage(name: NowPlayingValues.Icon.repeat, width: B.repeatIconSize, height: B.repeatIconSize)
                    .foregroundStyle(player.repeatMode == .off ? ink : accent)
                    .overlay {
                        if player.repeatMode == .one {
                            let r = QueueValues.RepeatOne.self
                            RepeatOneMark()
                                .stroke(accent, style: StrokeStyle(lineWidth: r.line * B.repeatIconSize / r.grid,
                                                                   lineCap: .round, lineJoin: .round))
                        }
                    }
            }
            barButton(x: B.xs[2], label: QueueStrings.timerButton, on: player.sleepChoice != nil,
                      accessibility: QueueStrings.timerButton, action: openTimer) {
                StopwatchShape()
                    .stroke(player.sleepChoice != nil ? accent : ink,
                            style: StrokeStyle(lineWidth: B.timerStroke * B.timerIconSize / 24, lineCap: .round))
                    .frame(width: B.timerIconSize, height: B.timerIconSize)
            }
        }
    }

    private func barButton<Icon: View>(x: CGFloat, label: String, on: Bool, accessibility: String,
                                       action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        typealias B = QueueValues.Buttons
        return Button(action: action) {
            // Fixed positions from the button's top (0.14.2). b36 bug: the ZStack had no full-size child
            // (the fill moved to .background), so it was only as tall as its tallest icon and the
            // 56.4 frame centred it: content ~15 pt too low, and each label followed its icon's height.
            ZStack(alignment: .topLeading) {
                Color.clear
                icon()
                    .frame(width: B.width, height: B.iconBoxHeight)
                    .offset(y: B.iconBoxY)
                Text(label)
                    .font(.system(size: B.labelSize))
                    .foregroundStyle(on ? AppAccent.color : HomeValues.Colours.textMain)
                    .lineLimit(1)
                    .frame(width: B.width, height: QueueText.buttonLabelFrame)
                    .offset(y: QueueText.buttonLabelTop)
            }
            .frame(width: B.width, height: B.height, alignment: .topLeading)
            // 0.14.1: plain white 10%, no glass, no border, nothing behind it.
            .background(B.fill, in: .rect(cornerRadius: B.radius))
            .contentShape(.rect(cornerRadius: B.radius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
        .offset(x: x, y: B.y)
    }
}
