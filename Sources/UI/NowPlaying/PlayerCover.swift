import SwiftUI

/// The player's picture (0.39.0): the big cover, the square in the header over lyrics and queue, and every
/// step between them. The picture always fills its frame, cropped. Behind it lies the blurred cover, over the
/// whole screen (0.47.0): always, or in Colour only with lyrics or queue.
/// A moving cover (0.46.0) lies over both; the square in the header stays still.
struct PlayerCover: View, Animatable {
    let cover: UIImage?
    let softCover: UIImage?
    let blends: Bool
    /// Seconds from one song's cover to the next.
    let blend: Double
    let stage: MovingCoverStage
    let look: PlayerLook
    /// Vivid behind the queue.
    let isShaded: Bool
    /// 0 = big, 1 = square.
    var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private typealias C = NowPlayingValues.Cover
    private typealias T = LyricsValues.Thumbnail
    private typealias M = LyricsValues.CoverMove

    var body: some View {
        // The spring runs a hair past its ends; only place and size follow it there.
        let share = min(max(progress, 0), 1)
        let solid = min(share / M.solidAt, 1)
        let behind = min(share / M.blurredAt, 1)
        ZStack(alignment: .topLeading) {
            Backdrop(image: softCover, blends: blends, blend: blend, stage: stage, isShaded: isShaded)
                .opacity(look == .colour ? behind : 1)

            BlendingCover(image: cover, blends: blends, duration: blend)
                .frame(width: between(C.width, T.size), height: between(C.height, T.size))
                // A song without a cover: a dark square in the header, nothing on the player.
                .background(NowPlayingValues.Colours.screenBase.opacity(share))
                .overlay { if !stage.isFull { MovingPicture(stage: stage, isFull: false).opacity(1 - behind) } }
                .clipShape(.rect(cornerRadius: T.cornerRadius * min(share / M.roundAt, 1)))
                .mask { CoverFade(look: look, solid: solid) }
                .modifier(CoverBelowFull(isHidden: stage.isFull && stage.showsCover, share: behind))
                .offset(x: between(C.x, T.x), y: between(C.y, T.y))

            if stage.isFull {
                MovingPicture(stage: stage, isFull: true)
                    .frame(width: between(C.width, T.size), height: between(NowPlayingValues.canvasHeight, T.size))
                    .clipped()
                    .mask { LinearGradient.fade(from: C.fullFadeStart, to: C.fullFadeEnd) }
                    .opacity(1 - behind)
                    .offset(x: between(C.x, T.x), y: between(C.y, T.y))
            }
        }
    }

    private func between(_ big: CGFloat, _ square: CGFloat) -> CGFloat { big + (square - big) * progress }
}

/// The cover's lower edge: gone in the player, solid in the header's square.
private struct CoverFade: View {
    let look: PlayerLook
    var solid: CGFloat = 0

    private typealias C = NowPlayingValues.Cover

    var body: some View {
        let start = look == .colour ? C.fadeStart : C.glassFadeStart
        LinearGradient(stops: [.init(color: .black, location: start + (C.fadeEnd - start) * solid),
                               .init(color: .black.opacity(solid), location: C.fadeEnd)],
                       startPoint: .top, endPoint: .bottom)
    }
}

private extension LinearGradient {
    static func fade(from start: CGFloat, to end: CGFloat) -> LinearGradient {
        LinearGradient(stops: [.init(color: .black, location: start), .init(color: .clear, location: end)],
                       startPoint: .top, endPoint: .bottom)
    }
}

/// Full screen: the still cover has another crop than the moving one over it, so it goes once that one is
/// there, and comes back for the way to the header.
private struct CoverBelowFull: ViewModifier {
    let isHidden: Bool
    let share: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(max(isHidden ? 0 : 1, share))
            .animation(isHidden ? .easeInOut(duration: 0.2).delay(NowPlayingValues.Motion.coverBlend) : nil, value: isHidden)
    }
}

/// The blurred cover (`CoverSoftener`) and the moving one over it, behind the whole screen.
private struct Backdrop: View {
    let image: UIImage?
    let blends: Bool
    let blend: Double
    var stage: MovingCoverStage?
    let isShaded: Bool

    private typealias M = LyricsValues.MovingCover

    var body: some View {
        BlendingCover(image: image, blends: blends, duration: blend, interpolation: .high)
            .frame(width: NowPlayingValues.canvasWidth, height: NowPlayingValues.canvasHeight)
            .clipped()
            .overlay { if let stage { MovingBlur(stage: stage) } }
            .overlay {
                Color.black
                    .opacity(isShaded ? M.queueShade : 0)
                    .animation(.easeInOut(duration: M.shadeFade), value: isShaded)
            }
    }
}

private struct MovingPicture: View {
    let stage: MovingCoverStage
    /// Which of the two places this is. A layer can only be in one view, so the other one never asks for it.
    let isFull: Bool

    var body: some View {
        LayerStack(layers: stage.isFull == isFull ? stage.coverLayers : [])
            .opacity(stage.showsCover ? 1 : 0)
            .animation(.easeInOut(duration: stage.coverFade), value: stage.showsCover)
            .modifier(CutShort(stage: stage))
    }
}

private struct MovingBlur: View {
    let stage: MovingCoverStage

    var body: some View {
        LayerStack(layers: stage.blurLayers)
            .opacity(stage.showsBlur ? 1 : 0)
            .animation(.easeInOut(duration: stage.blurFade), value: stage.showsBlur)
            .modifier(CutShort(stage: stage))
    }
}

/// Next in the middle of a mix: the rest of the long way out goes quickly.
private struct CutShort: ViewModifier {
    let stage: MovingCoverStage

    func body(content: Content) -> some View {
        content
            .opacity(stage.isCut ? 0 : 1)
            .animation(stage.isCut ? .easeInOut(duration: NowPlayingValues.Motion.coverBlend) : nil, value: stage.isCut)
    }
}

/// Reduce Motion: nothing moves. The blurred cover and the small one fade in, in place (as in 0.35.0).
struct FadingPlayerCover: View {
    let cover: UIImage?
    let softCover: UIImage?
    let blends: Bool
    /// Seconds from one song's cover to the next.
    let blend: Double
    let look: PlayerLook
    let isShaded: Bool
    let open: Bool

    private typealias C = NowPlayingValues.Cover
    private typealias T = LyricsValues.Thumbnail
    private typealias M = LyricsValues.Motion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if look != .colour { Backdrop(image: softCover, blends: blends, blend: blend, isShaded: false) }

            BlendingCover(image: cover, blends: blends, duration: blend)
                .frame(width: C.width, height: C.height)
                .clipped()
                .mask { CoverFade(look: look) }

            Backdrop(image: softCover, blends: blends, blend: blend, isShaded: isShaded)
                .opacity(open ? 1 : 0)
                .animation(open ? .linear(duration: M.blurIn) : .easeInOut(duration: M.blurOut), value: open)

            BlendingCover(image: cover, blends: blends, duration: blend)
                .frame(width: T.size, height: T.size)
                .background(NowPlayingValues.Colours.screenBase)
                .clipShape(.rect(cornerRadius: T.cornerRadius))
                .opacity(open ? 1 : 0)
                .animation(.easeInOut(duration: M.thumbnailFade), value: open)
                .offset(x: T.x, y: T.y)
        }
    }
}
