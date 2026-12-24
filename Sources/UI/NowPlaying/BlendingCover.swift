import SwiftUI

/// A cover that blends into the next one (0.37.1): the new picture fades in over the old one, which
/// stays solid below it, so the middle isn't darker.
struct BlendingCover: View {
    let image: UIImage?
    /// Off while nobody looks (screen locked, player closed): the picture is simply replaced.
    let blends: Bool
    /// Seconds for the whole way. Long in a mix (0.48.0); when it gets shorter on the way, the rest goes quickly.
    var duration = NowPlayingValues.Motion.coverBlend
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
        .onChange(of: duration) { old, new in
            // The same picture once more on top: a fade that runs can't be made faster.
            if new < old, layers.count > 1, let image, image === layers.last?.image { add(image) }
        }
    }

    private func show(_ new: UIImage?) {
        guard let new else {
            withAnimation(blends ? .easeInOut(duration: duration) : nil) { layers = [] }
            return
        }
        guard new !== layers.last?.image else { return }
        add(new)
    }

    private func add(_ new: UIImage) {
        let layer = Layer(image: new)
        guard blends, !layers.isEmpty else {
            layers = [layer]
            return
        }
        withAnimation(.easeInOut(duration: duration)) {
            layers.append(layer)
        } completion: {
            // Covered now: everything below goes, without a fade.
            guard let index = layers.firstIndex(where: { $0.id == layer.id }) else { return }
            layers.removeFirst(index)
        }
        if layers.count > Self.maxLayers { layers.removeFirst(layers.count - Self.maxLayers) }
    }
}
