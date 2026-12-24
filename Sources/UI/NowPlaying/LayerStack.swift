import SwiftUI

/// Core Animation layers that fill the view (0.46.0).
struct LayerStack: UIViewRepresentable {
    let layers: [CALayer]

    func makeUIView(context: Context) -> LayerStackView {
        let view = LayerStackView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: LayerStackView, context: Context) {
        view.show(layers)
    }
}

final class LayerStackView: UIView {
    private var shown: [CALayer] = []

    func show(_ layers: [CALayer]) {
        guard !shown.elementsEqual(layers, by: ===) else { return }
        // One that stays isn't touched: its video would blink.
        for old in shown where old.superlayer === layer && !layers.contains(where: { $0 === old }) { old.removeFromSuperlayer() }
        for (place, new) in layers.enumerated() where new.superlayer !== layer {
            layer.insertSublayer(new, at: UInt32(place))
        }
        shown = layers
        fill()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fill()
    }

    /// At once: the view itself moves with SwiftUI's animation.
    private func fill() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shown.forEach { $0.frame = bounds }
        CATransaction.commit()
    }
}
