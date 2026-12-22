import SwiftUI
import UIKit

extension View {
    /// The page draws its own blur at the top (`TopBlur`). iOS's reaches about 40 pt below the clock,
    /// over the big titles, and has no height to set (0.34.4, Nikola).
    func hidesSystemTopBlur() -> some View {
        scrollEdgeEffectHidden(true, for: .top)
    }
}

/// What scrolls under the clock melts into a blur, with nothing dark on it. `reach` 0: it ends right
/// under the status bar, above the big titles; 1: it covers the small title and the glass buttons.
struct TopBlur: View {
    var reach: Double = 0
    /// The page's colour, only for the plain fade used if iOS no longer has the blur.
    var fallback: Color = HomeValues.Colours.appBackground

    private static let clock: CGFloat = 62
    private static let header: CGFloat = 118

    var body: some View {
        EdgeBlur(fallback: UIColor(fallback))
            .frame(width: HomeValues.canvasWidth, height: Self.clock + (Self.header - Self.clock) * CGFloat(min(max(reach, 0), 1)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The scrolled header of the pages with glass buttons: the blur, and the small title on it.
struct ScrolledHeader: View {
    let title: String
    /// How far the blur reaches (see `TopBlur`).
    let reach: Double
    var titleOpacity: Double = 1
    var weight: Font.Weight = PlaylistValues.Header.titleWeight
    /// Space left of and right of the title (the glass buttons).
    var inset: CGFloat = 70
    var fallback: Color = HomeValues.Colours.appBackground

    var body: some View {
        typealias Hd = PlaylistValues.Header
        return ZStack(alignment: .topLeading) {
            TopBlur(reach: reach, fallback: fallback)
            Text(title)
                .font(.system(size: Hd.titleSize, weight: weight))
                .foregroundStyle(ArtistValues.Colours.text)
                .lineLimit(1)
                .padding(.horizontal, inset)
                .frame(width: HomeValues.canvasWidth, height: Hd.titleLineHeight)
                .offset(y: Hd.titleTop)
                .opacity(titleOpacity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHidden(titleOpacity < 0.5)
        }
        .frame(width: HomeValues.canvasWidth, height: Hd.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

private struct EdgeBlur: UIViewRepresentable {
    let fallback: UIColor

    func makeUIView(context: Context) -> EdgeBlurView { EdgeBlurView() }

    func updateUIView(_ view: EdgeBlurView, context: Context) { view.fallback = fallback }
}

/// Full blur at the top, none at the bottom edge. iOS has this blur (`variableBlur`) but doesn't offer
/// it to apps; without it this is a plain fade in the page's colour. Never put `.opacity` on it or
/// around it: iOS then stops blurring.
private final class EdgeBlurView: UIVisualEffectView {
    private static let radius: CGFloat = 14
    /// Fully blurred down to here, then easing out to the bottom edge.
    private static let solidTo: Double = 0.55

    var fallback: UIColor = .black {
        didSet { fade.colors = Self.stops.map { fallback.withAlphaComponent($0.alpha).cgColor } }
    }

    private let fade = CAGradientLayer()
    private var isBlurring = false

    init() {
        super.init(effect: UIBlurEffect(style: .regular))
        isUserInteractionEnabled = false
        fade.locations = Self.stops.map { NSNumber(value: $0.location) }
        fade.colors = Self.stops.map { fallback.withAlphaComponent($0.alpha).cgColor }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: EdgeBlurView, _: UITraitCollection) in
            view.apply()
        }
        apply()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        apply()
        // Full resolution: iOS samples a normal blur coarsely, which shows where this one ends.
        if isBlurring { subviews.first?.layer.setValue(traitCollection.displayScale, forKey: "scale") }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        CATransaction.commit()
    }

    private func apply() {
        guard let backdrop = subviews.first, let blur = Self.variableBlur() else {
            isBlurring = false
            effect = nil
            if fade.superlayer == nil { contentView.layer.addSublayer(fade) }
            return
        }
        isBlurring = true
        backdrop.layer.filters = [blur]
        // The material's tint: it is what glowed grey on black.
        for view in subviews.dropFirst() where view !== contentView { view.alpha = 0 }
    }

    private static func variableBlur() -> NSObject? {
        let make = NSSelectorFromString("filterWithType:")
        guard let image = maskImage, let type = NSClassFromString("CAFilter") as? NSObject.Type, type.responds(to: make),
              let filter = type.perform(make, with: "variableBlur")?.takeUnretainedValue() as? NSObject
        else { return nil }
        filter.setValue(radius, forKey: "inputRadius")
        filter.setValue(image, forKey: "inputMaskImage")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        return filter
    }

    /// Smoothstep from `solidTo` to the bottom edge.
    private static let stops: [(location: Double, alpha: CGFloat)] = {
        var list: [(location: Double, alpha: CGFloat)] = [(location: 0, alpha: 1)]
        for step in 0...8 {
            let t = Double(step) / 8
            let eased = t * t * (3 - 2 * t)
            list.append((location: solidTo + (1 - solidTo) * t, alpha: CGFloat(1 - eased)))
        }
        return list
    }()

    /// Where it is opaque, the blur is full. Stretched over the view.
    private static let maskImage: CGImage? = {
        let size = CGSize(width: 8, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colours = stops.map { UIColor.black.withAlphaComponent($0.alpha).cgColor } as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours,
                                            locations: stops.map { CGFloat($0.location) }) else { return }
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }.cgImage
    }()
}
