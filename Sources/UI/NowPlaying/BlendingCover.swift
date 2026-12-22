import SwiftUI

/// A cover that blends into the next one (0.37.1): the new picture fades in over the old one, which
/// stays solid below it, so the middle isn't darker.
struct BlendingCover: View {
    let image: UIImage?
    /// Off while nobody looks (screen locked, player closed): the picture is simply replaced.
    let blends: Bool
    var interpolation: Image.Interpolation = .medium

    private struct Layer: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    /// The last one is on top.
    @State private var layers: [Layer] = []

    /// Big covers take 10 MB each: quick skipping never keeps more than this.
    private static let maxLayers = 3

    var body: some View {
        ZStack {
            ForEach(layers) { layer in
                Image(uiImage: layer.image)
                    .resizable()
                    .interpolation(interpolation)
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
        .onChange(of: image, initial: true) { _, new in show(new) }
    }

    private func show(_ new: UIImage?) {
        let fade = Animation.easeInOut(duration: NowPlayingValues.Motion.coverBlend)
        guard let new else {
            withAnimation(blends ? fade : nil) { layers = [] }
            return
        }
        guard new !== layers.last?.image else { return }
        let layer = Layer(image: new)
        guard blends, !layers.isEmpty else {
            layers = [layer]
            return
        }
        withAnimation(fade) {
            layers.append(layer)
        } completion: {
            // Covered now: everything below goes, without a fade.
            guard let index = layers.firstIndex(where: { $0.id == layer.id }) else { return }
            layers.removeFirst(index)
        }
        if layers.count > Self.maxLayers { layers.removeFirst(layers.count - Self.maxLayers) }
    }
}
