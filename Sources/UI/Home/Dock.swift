import SwiftUI
import UIKit

enum AppTab: Hashable {
    case home, search, library
}

/// Which dock is shown: the native iOS TabView (default since 0.22.0, 2d) or the old custom glass
/// overlay, kept behind a debug switch as a fallback.
enum DockStyle {
    static let customKey = "dock.useCustomDock"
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

// MARK: - Custom dock

/// The custom dock, built 1:1 from `design/Home-values.md`: mini player + tab bar (expanded),
/// or Home circle + title pill + Library circle (collapsed). Every element sits at its absolute
/// position on the 402 x 874 pt screen. Only its shapes take touches.
struct DockView: View {
    let player: Player
    @Binding var tab: AppTab
    /// Already false when no song is loaded.
    let collapsed: Bool
    /// Now Playing's zoom source (fallback dock).
    let zoom: Namespace.ID
    let onOpenPlayer: () -> Void
    /// A tap on the tab that is already selected (Search: focus the field).
    var onReselect: (AppTab) -> Void = { _ in }

    private typealias V = HomeValues
    private typealias M = HomeValues.MiniPlayer
    private typealias C = HomeValues.Collapsed
    private typealias T = HomeValues.TabBar

    private var hasSong: Bool { player.currentEntry != nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if hasSong { miniPlayer }
            tabBar
            if hasSong {
                circle(icon: V.Icon.home, width: V.TabIcon.homeBox, height: V.TabIcon.homeBox,
                       colour: tab == .home ? AppAccent.color : V.Colours.tabUnselected,
                       label: HomeStrings.tabHome) { select(.home) }
                    .offset(x: C.homeCircleX, y: C.y)
                circle(icon: V.Icon.library, width: V.TabIcon.libraryWidth, height: V.TabIcon.libraryHeight,
                       colour: tab == .library ? AppAccent.color : V.Colours.tabUnselected,
                       label: HomeStrings.tabLibrary) { select(.library) }
                    .offset(x: C.libraryCircleX, y: C.y)
            }
        }
        .frame(width: V.canvasWidth, height: V.canvasHeight, alignment: .topLeading)
        // Mockup canvas (402 x 874 = the iPhone 17 screen), anchored top-left in a full-screen frame.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(V.animation, value: collapsed)
        .ignoresSafeArea()
    }

    // MARK: Mini player / collapsed pill (one view that morphs)

    private var miniPlayer: some View {
        let w = collapsed ? C.pillWidth : M.width
        let h = collapsed ? C.height : M.height
        let r = collapsed ? C.pillRadius : M.cornerRadius
        let coverLeft = collapsed ? C.coverLeft : M.coverLeft
        let buttonSize = collapsed ? C.buttonSize : M.buttonSize
        let buttonRight = collapsed ? C.buttonRight : M.buttonRight
        let title = player.nowPlaying?.title ?? player.currentEntry?.title ?? ""
        let artist = player.nowPlaying?.artist ?? ""
        let textFade = Animation.timingCurve(0.25, 0.1, 0.25, 1, duration: V.Collapse.textFadeDuration) // CSS `ease`
        let progressFade = Animation.timingCurve(0.25, 0.1, 0.25, 1, duration: V.MiniProgress.fadeDuration)

        return ZStack(alignment: .topLeading) {
            CoverArt(url: player.nowPlaying?.artworkURL, size: M.coverSize)
                .clipShape(.circle)
                .offset(x: coverLeft, y: (h - M.coverSize) / 2)

            ExpandedText(title: title, artist: artist)
                .offset(x: M.textX)
                .opacity(collapsed ? 0 : 1)
                .animation(textFade, value: collapsed)

            MarqueeTitle(text: title, active: collapsed)
                .frame(height: h)
                .offset(x: C.textX)
                .opacity(collapsed ? 1 : 0)
                .animation(textFade, value: collapsed)

            DockPlayPauseButton(player: player)
                .frame(width: buttonSize, height: buttonSize)
                .offset(x: w - buttonRight - buttonSize, y: (h - buttonSize) / 2)

            MiniProgress(player: player, width: w, paused: collapsed)
                .offset(y: h - V.MiniProgress.height)
                .opacity(collapsed ? 0 : 1)
                .animation(progressFade, value: collapsed)
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: r))
        .contentShape(.rect(cornerRadius: r))
        .onTapGesture(perform: onOpenPlayer)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: r))
        .matchedTransitionSource(id: PlayerZoom.sourceID, in: zoom)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: HomeStrings.openPlayer, onOpenPlayer)
        .offset(x: collapsed ? C.pillX : M.x, y: collapsed ? C.y : M.y)
    }

    // MARK: Tab bar

    /// A tap on the selected tab is a re-tap (Search: focus; Library: pop to root).
    private func select(_ value: AppTab) {
        if tab == value { onReselect(value) } else { tab = value }
    }

    private var tabBar: some View {
        HStack(spacing: T.tabGap) {
            tabButton(.home, icon: V.Icon.home, width: V.TabIcon.homeBox, height: V.TabIcon.homeBox, label: HomeStrings.tabHome)
            tabButton(.search, icon: V.Icon.search, width: V.TabIcon.searchBox, height: V.TabIcon.searchBox, label: HomeStrings.tabSearch)
            tabButton(.library, icon: V.Icon.library, width: V.TabIcon.libraryWidth, height: V.TabIcon.libraryHeight, label: HomeStrings.tabLibrary)
        }
        .padding(.horizontal, T.sidePadding)
        .frame(width: T.width, height: T.height)
        .glassEffect(.regular, in: .rect(cornerRadius: T.cornerRadius))
        .scaleEffect(collapsed ? C.tabBarHiddenScale : 1)
        .opacity(collapsed ? 0 : 1)
        .allowsHitTesting(!collapsed)
        .accessibilityHidden(collapsed)
        .offset(x: T.x, y: T.y)
    }

    private func tabButton(_ value: AppTab, icon: String, width: CGFloat, height: CGFloat, label: String) -> some View {
        let selected = tab == value
        return Button { select(value) } label: {
            VStack(spacing: T.iconLabelGap) {
                IconImage(name: icon, width: width, height: height)
                Text(label)
                    .font(.system(size: T.labelSize, weight: T.labelWeight))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? AppAccent.color : V.Colours.tabUnselected)
            .frame(width: T.tabWidth, height: T.tabHeight)
            .background {
                if selected { Capsule().fill(V.Colours.tabSelectedFill) }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Collapsed circles

    private func circle(icon: String, width: CGFloat, height: CGFloat, colour: Color, label: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            IconImage(name: icon, width: width, height: height)
                .foregroundStyle(colour)
                .frame(width: C.circleSize, height: C.circleSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .scaleEffect(collapsed ? 1 : C.circleHiddenScale)
        .opacity(collapsed ? 1 : 0)
        .allowsHitTesting(collapsed)
        .accessibilityHidden(!collapsed)
        .accessibilityLabel(label)
    }
}

/// Title and artist of the expanded mini player, placed by their baselines (23 and 40 pt).
private struct ExpandedText: View {
    let title: String
    let artist: String

    private typealias M = HomeValues.MiniPlayer
    private static let titleAscender = UIFont.systemFont(ofSize: M.titleSize, weight: .medium).ascender
    private static let artistAscender = UIFont.systemFont(ofSize: M.artistSize, weight: .regular).ascender

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(title)
                .font(.system(size: M.titleSize, weight: M.titleWeight))
                .foregroundStyle(HomeValues.Colours.textMain)
                .lineLimit(1)
                .frame(width: M.textWidth, alignment: .leading)
                .offset(y: M.titleBaseline - Self.titleAscender)
            Text(artist)
                .font(.system(size: M.artistSize, weight: M.artistWeight))
                .foregroundStyle(HomeValues.Colours.textSecondary)
                .lineLimit(1)
                .frame(width: M.textWidth, alignment: .leading)
                .offset(y: M.artistBaseline - Self.artistAscender)
        }
        .frame(width: M.textWidth, alignment: .topLeading)
    }
}

/// Collapsed title: 155 pt box, last 18 pt fade out. A title that doesn't fit slides
/// left and right (HTML `mq`: per 5 s direction 1 s still, 3 s ease-in-out, 1 s still).
private struct MarqueeTitle: View {
    let text: String
    let active: Bool

    private typealias C = HomeValues.Collapsed
    private typealias Q = HomeValues.Marquee

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0

    var body: some View {
        let distance = max(0, textWidth - C.textWidth)
        let running = active && distance > 0 && !reduceMotion
        Text(text)
            .font(HomeValues.collapsedTitleFont)
            .foregroundStyle(HomeValues.Colours.textMain)
            .lineLimit(1)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
            .modifier(MarqueeMotion(distance: distance, running: running))
            .frame(width: C.textWidth, alignment: .leading)
            .clipped()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: (C.textWidth - C.titleFadeWidth) / C.textWidth),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .leading, endPoint: .trailing)
            }
    }
}

private struct MarqueeMotion: ViewModifier {
    let distance: CGFloat
    let running: Bool

    private typealias Q = HomeValues.Marquee

    func body(content: Content) -> some View {
        if running {
            let curve = UnitCurve.bezier(
                startControlPoint: UnitPoint(x: Q.easeInOut.x1, y: Q.easeInOut.y1),
                endControlPoint: UnitPoint(x: Q.easeInOut.x2, y: Q.easeInOut.y2))
            content
                .keyframeAnimator(initialValue: 0.0, repeating: true) { view, progress in
                    view.offset(x: -progress * distance)
                } keyframes: { _ in
                    KeyframeTrack(\.self) {
                        LinearKeyframe(0.0, duration: Q.holdAtEachEnd)
                        LinearKeyframe(1.0, duration: Q.slideDuration, timingCurve: curve)
                        LinearKeyframe(1.0, duration: 2 * Q.holdAtEachEnd)
                        LinearKeyframe(0.0, duration: Q.slideDuration, timingCurve: curve)
                        LinearKeyframe(0.0, duration: Q.holdAtEachEnd)
                    }
                }
                .id(distance) // restart from the left when the title changes
        } else {
            content
        }
    }
}

/// Play/pause: dock-play.svg (28 box) or dock-pause.svg (24 box), white, in a 44 x 44 touch area.
struct DockPlayPauseButton: View {
    let player: Player

    private typealias I = HomeValues.PlayPauseIcon

    /// Pause icon while playing or about to (same rule as Now Playing).
    private var showsPause: Bool { [.playing, .buffering, .resolving].contains(player.state) }

    var body: some View {
        Button { player.togglePause() } label: {
            Group {
                if showsPause {
                    IconImage(name: HomeValues.Icon.dockPause, width: I.pauseBox, height: I.pauseBox)
                } else {
                    IconImage(name: HomeValues.Icon.dockPlay, width: I.playBox, height: I.playBox)
                }
            }
            .foregroundStyle(HomeValues.Colours.playPause)
            .frame(width: HomeValues.MiniPlayer.buttonSize, height: HomeValues.MiniPlayer.buttonSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showsPause ? HomeStrings.pause : HomeStrings.play)
    }
}

/// 2 pt progress line along the bar's bottom edge: track white 18%, fill = song progress.
private struct MiniProgress: View {
    let player: Player
    let width: CGFloat
    /// No redraws while collapsed (the line is hidden then).
    let paused: Bool

    private typealias P = HomeValues.MiniProgress

    var body: some View {
        TimelineView(.animation(minimumInterval: P.refreshInterval, paused: paused || player.state != .playing)) { _ in
            let duration = player.currentDuration ?? 0
            let fraction = duration > 0 ? min(max(player.elapsedSeconds / duration, 0), 1) : 0
            ZStack(alignment: .leading) {
                P.track
                P.fill
                    .frame(width: width * fraction)
                    .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: P.fillEndRadius, topTrailingRadius: P.fillEndRadius))
            }
            .frame(width: width, height: P.height)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Native comparison: iOS 26 TabView bottom accessory

/// The mini player in the native tab bar's accessory (0.22.0, 2d, after Apple Music): square
/// cover, title and artist, play / pause and skip. Inline (bar minimised): smaller cover, title
/// only, play / pause only. Tapping it zooms Now Playing out of it.
struct NativeMiniPlayer: View {
    let player: Player
    let zoom: Namespace.ID
    let onOpenPlayer: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    private typealias M = HomeValues.MiniPlayer
    private typealias A = HomeValues.Accessory

    var body: some View {
        let inline = placement == .inline
        HStack(spacing: A.gap) {
            CoverArt(url: player.nowPlaying?.artworkURL, size: inline ? A.inlineCoverSize : A.coverSize)
                .clipShape(.rect(cornerRadius: A.coverRadius))
            VStack(alignment: .leading, spacing: 0) {
                Text(player.nowPlaying?.title ?? player.currentEntry?.title ?? "")
                    .font(.system(size: M.titleSize, weight: M.titleWeight))
                    .lineLimit(1)
                if !inline {
                    Text(player.nowPlaying?.artist ?? "")
                        .font(.system(size: M.artistSize, weight: M.artistWeight))
                        .foregroundStyle(HomeValues.Colours.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            DockPlayPauseButton(player: player)
            if !inline {
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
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
