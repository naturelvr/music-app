import SwiftUI

/// The queue inside the player (0.36.0, `design/player-0.35/SPEC.md`): Shuffle, Repeat, AutoPlay and
/// Crossfade, then the songs to come in one list: added songs first, then the rest of the list or autoplay's
/// similar songs. Positions are the screen's.
struct QueuePanel: View {
    let player: Player
    let highlight: CoverHighlight
    let onControlsHidden: (Bool) -> Void

    @AppStorage(PlaybackSettings.autoplayKey) private var autoplay = true
    @AppStorage(PlaybackSettings.crossfadeKey) private var crossfade = false
    @State private var window = QueueValues.List.window
    @State private var look = QueueLook()

    private typealias B = QueueValues.Buttons
    private typealias L = QueueValues.List

    var body: some View {
        let upcoming = player.listedUpcoming
        let canClear = !player.shownUpcoming.isEmpty
        let shown = Array(upcoming.prefix(window))
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            buttons
                .offset(x: B.x, y: B.y)
            QueueListView(
                ids: shown.map(\.id),
                entries: Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
                fixedID: player.mixing == nil ? nil : player.currentEntry?.id,
                look: look,
                onTap: { player.playFromQueue($0) },
                onRemove: { id in
                    player.remove([id])
                    Haptics.light()
                },
                onMove: { id, to in player.moveUpcoming(id, to: to) },
                onNearEnd: { if window < upcoming.count { window += L.window } },
                onControlsHidden: onControlsHidden)
                .frame(width: HomeValues.canvasWidth, height: L.height)
                .offset(y: L.y)
        }
        .frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight, alignment: .topLeading)
        .onAppear {
            look.highlight = highlight.bright.color
            look.canClear = canClear
            look.onClear = { [player] in
                player.clearQueue()
                Haptics.light()
            }
        }
        .onChange(of: highlight) { _, new in
            withAnimation(.easeInOut(duration: NowPlayingValues.Motion.highlightFade)) { look.highlight = new.bright.color }
        }
        .onChange(of: canClear) { _, canClear in look.canClear = canClear }
    }

    private var buttons: some View {
        HStack(spacing: B.gap) {
            button(on: player.shuffle, label: QueueStrings.shuffle(on: player.shuffle)) { player.toggleShuffle() } icon: {
                SymbolIcon(name: AppSymbol.shuffle, width: B.shuffleWidth)
            }
            button(on: player.repeatMode != .off, label: QueueStrings.repeatLabel(player.repeatMode)) { player.cycleRepeat() } icon: {
                SymbolIcon(name: player.repeatMode == .one ? AppSymbol.repeatOne : AppSymbol.repeating, width: B.repeatWidth)
            }
            button(on: autoplay, label: QueueStrings.autoplay) { autoplay.toggle() } icon: {
                SymbolIcon(name: AppSymbol.autoplay, width: B.autoplayWidth)
            }
            button(on: crossfade, label: QueueStrings.crossfade) { crossfade.toggle() } icon: {
                CrossfadeIcon()
            }
        }
        .frame(width: B.width, height: B.height)
    }

    private func button(on: Bool, label: String, action: @escaping () -> Void,
                        @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            icon()
                .foregroundStyle(on ? highlight.ink.color : HomeValues.Colours.textMain)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(on ? highlight.bright.color : B.fill, in: .capsule)
                .contentShape(.capsule)
                .animation(.easeInOut(duration: B.changeFade), value: on)
                .animation(.easeInOut(duration: NowPlayingValues.Motion.highlightFade), value: highlight)
        }
        .buttonStyle(QueueButtonStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct QueueButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? QueueValues.Buttons.pressedScale : 1)
            .animation(.easeOut(duration: QueueValues.Buttons.pressDuration), value: configuration.isPressed)
    }
}
