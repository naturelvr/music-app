import SwiftUI

enum AppTab: Hashable {
    case home, search, library
}

/// The shared id of Now Playing's zoom source: the mini player (0.22.0, 2d).
enum PlayerZoom {
    static let sourceID = "nowPlaying"
}

extension View {
    /// The mini player as the tab bar's bottom accessory, only while a song is loaded where the
    /// system allows it (iOS 26.2 added `isEnabled`; before that it always shows, as in b25).
    @ViewBuilder
    func miniPlayerAccessory<Content: View>(shown: Bool, @ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 26.2, *) {
            tabViewBottomAccessory(isEnabled: shown, content: content)
        } else {
            tabViewBottomAccessory(content: content)
        }
    }
}

/// Play/pause (Retry when the song failed, 0.26.0): Apple's icons (0.35.0), white, in a 44 x 44 touch area.
struct DockPlayPauseButton: View {
    let player: Player

    private typealias I = HomeValues.PlayPauseIcon

    /// Pause icon while playing or about to (same rule as Now Playing).
    private var showsPause: Bool { [.playing, .buffering, .resolving].contains(player.shownState) }

    var body: some View {
        let problem = player.problem
        return Button { player.playPauseTapped() } label: {
            Group {
                if problem != nil, player.canRetry {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: I.retrySize, weight: .semibold))
                } else if problem != nil {
                    SymbolIcon(name: AppSymbol.play, width: I.playWidth)
                        .opacity(HomeValues.PlayPauseIcon.offOpacity)
                } else if showsPause {
                    SymbolIcon(name: AppSymbol.pause, width: I.pauseWidth)
                        .loadingPulse(player.showsLoading)
                } else {
                    SymbolIcon(name: AppSymbol.play, width: I.playWidth)
                }
            }
            .foregroundStyle(HomeValues.Colours.playPause)
            .frame(width: HomeValues.MiniPlayer.buttonSize, height: HomeValues.MiniPlayer.buttonSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(problem != nil ? PlaybackStrings.retry : showsPause ? HomeStrings.pause : HomeStrings.play)
    }
}

/// The mini player in the native tab bar's accessory (0.22.0, 2d, after Apple Music): round
/// cover, title and artist, play / pause and skip. Inline (bar minimised): smaller cover, title
/// only, play / pause only. Tapping it zooms Now Playing out of it.
struct NativeMiniPlayer: View {
    let player: Player
    let zoom: Namespace.ID
    /// Now Playing covers it: a long name stands still.
    let isCovered: Bool
    let onOpenPlayer: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.scenePhase) private var scenePhase

    private typealias M = HomeValues.MiniPlayer
    private typealias A = HomeValues.Accessory

    var body: some View {
        let inline = placement == .inline
        HStack(spacing: A.gap) {
            CoverArt(url: player.shownSong?.artworkURL, size: inline ? A.inlineCoverSize : A.coverSize)
                .clipShape(.circle) // 0.34.1, Nikola
            VStack(alignment: .leading, spacing: 0) {
                ScrollingName(text: HomeLayout.shortTitle(player.shownSong?.title ?? player.shownEntry?.title ?? ""),
                              runs: !isCovered && scenePhase == .active)
                    .font(.system(size: M.titleSize, weight: M.titleWeight))
                if !inline {
                    HStack(spacing: M.deviceGap) {
                        // The music is on the laptop (0.59.0).
                        if let device = player.devices?.shown {
                            SymbolIcon(name: device.symbol, width: device.kind == .phone ? M.phoneWidth : M.laptopWidth)
                                .foregroundStyle(AppAccent.color)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(DeviceStrings.playsOn(device.name))
                        }
                        Text(player.problem.map(PlaybackStrings.short) ?? player.shownSong?.artist ?? "")
                            .font(.system(size: M.artistSize, weight: M.artistWeight))
                            .foregroundStyle(player.problem == nil ? HomeValues.Colours.textSecondary : HomeValues.Colours.textMain)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, A.gap)
            DockPlayPauseButton(player: player)
            if !inline {
                Button { player.next() } label: {
                    Image(systemName: AppSymbol.next)
                        .font(.system(size: A.skipSize))
                        .foregroundStyle(HomeValues.Colours.playPause)
                        .frame(width: M.buttonSize, height: M.buttonSize)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HomeStrings.next)
            }
        }
        .padding(.leading, A.paddingLeft)
        .padding(.trailing, A.paddingRight)
        .foregroundStyle(HomeValues.Colours.textMain)
        .contentShape(.rect)
        .onTapGesture(perform: onOpenPlayer)
        .matchedTransitionSource(id: PlayerZoom.sourceID, in: zoom)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: HomeStrings.openPlayer, onOpenPlayer)
    }
}
