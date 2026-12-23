import SwiftUI

/// The player's picture (0.39.0): the big cover, the square in the header over lyrics and queue, and every
/// step between them. The picture always fills its frame, cropped. Behind it lies the blurred cover.
struct PlayerCover: View, Animatable {
    let cover: UIImage?
    let softCover: UIImage?
    let blends: Bool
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
        ZStack(alignment: .topLeading) {
            BlurredCover(image: softCover, blends: blends)
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: C.fadeStart),
                                           .init(color: .clear, location: C.fadeEnd)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .opacity(min(share / M.blurredAt, 1))

            BlendingCover(image: cover, blends: blends)
                .frame(width: between(C.width, T.size), height: between(C.height, T.size))
                // A song without a cover: a dark square in the header, nothing on the player.
                .background(NowPlayingValues.Colours.screenBase.opacity(share))
                .clipShape(.rect(cornerRadius: T.cornerRadius * min(share / M.roundAt, 1)))
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: C.fadeStart + (C.fadeEnd - C.fadeStart) * solid),
                                           .init(color: .black.opacity(solid), location: C.fadeEnd)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .offset(x: between(C.x, T.x), y: between(C.y, T.y))
        }
    }

    private func between(_ big: CGFloat, _ square: CGFloat) -> CGFloat { big + (square - big) * progress }
}

/// Reduce Motion: nothing moves. The big cover blurs and the small one fades in, in place (as in 0.35.0).
struct FadingPlayerCover: View {
    let cover: UIImage?
    let softCover: UIImage?
    let blends: Bool
    let open: Bool

    private typealias C = NowPlayingValues.Cover
    private typealias T = LyricsValues.Thumbnail
    private typealias M = LyricsValues.Motion

    var body: some View {
        ZStack(alignment: .topLeading) {
            BlendingCover(image: cover, blends: blends)
                .frame(width: C.width, height: C.height)
                .overlay {
                    BlurredCover(image: softCover, blends: blends)
                        .opacity(open ? 1 : 0)
                        .animation(open ? .linear(duration: M.blurIn) : .easeInOut(duration: M.blurOut), value: open)
                }
                .clipped()
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: C.fadeStart),
                                           .init(color: .clear, location: C.fadeEnd)],
                                   startPoint: .top, endPoint: .bottom)
                }

            BlendingCover(image: cover, blends: blends)
                .frame(width: T.size, height: T.size)
                .background(NowPlayingValues.Colours.screenBase)
                .clipShape(.rect(cornerRadius: T.cornerRadius))
                .opacity(open ? 1 : 0)
                .animation(.easeInOut(duration: M.thumbnailFade), value: open)
                .offset(x: T.x, y: T.y)
        }
    }
}

/// The cover behind lyrics and queue, blurred once per song (`CoverSoftener`) and darkened.
private struct BlurredCover: View {
    let image: UIImage?
    let blends: Bool

    var body: some View {
        BlendingCover(image: image, blends: blends, interpolation: .high)
            .colorMultiply(Color(white: LyricsValues.Cover.brightness))
            .frame(width: NowPlayingValues.Cover.width, height: NowPlayingValues.Cover.height)
            .clipped()
    }
}
