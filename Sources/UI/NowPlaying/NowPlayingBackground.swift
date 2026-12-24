import CoreGraphics
import SwiftUI

/// The animated background: three blurred circles in the cover colours, plus the scrim.
///
/// Cost: no blur filter runs per frame. Each circle is drawn once as a mask with the exact
/// profile of CSS `filter: blur(70px)` on a disc (a Gaussian with standard deviation 70 pt),
/// computed numerically, at half a pixel per point (the profile is smooth). Each frame only
/// moves, scales and tints those masks, at most 30 times a second, and only while `running`.
struct NowPlayingBackground: View {
    /// Drift runs: playing, screen visible, app active, not Low Power Mode, not Reduce Motion.
    let running: Bool
    let reduceMotion: Bool
    let palette: CoverPalette
    /// Seconds from one song's colours to the next in a mix (0.48.0); nil: as always.
    let blend: Double?

    private typealias B = NowPlayingValues.Background

    @State private var clock = DriftClock()
    @State private var fade = ColourFade(palette: .fallback)
    /// Bumped when the colours change, and again when the cross-fade is over,
    /// so the timeline is re-evaluated and can pause again.
    @State private var fadeChanges = 0
    @State private var fadeEnds = 0
    @State private var openedAt: Date?

    var body: some View {
        let _ = fadeEnds // read, so the end of a cross-fade re-evaluates `paused`
        let fading = fade.isFading(at: Date())
        let masks = B.circles.map { BlurredDisc.mask(diameter: $0.size) } // drawn once, cached
        let _ = { DriftDiagnostics.shared.running = running; DriftDiagnostics.shared.timelinePaused = !(running || fading) }()
        TimelineView(.animation(minimumInterval: 1 / B.maxFramesPerSecond, paused: !(running || fading))) { context in
            let date = context.date
            let t = reduceMotion ? nil : clock.time(at: date)
            let _ = DriftDiagnostics.shared.frameDrawn( // debug readout only
                drift: t, circle1: t.map { DriftCurve.transform(B.circle1, at: $0) } ?? DriftCurve.identity)
            Canvas { g, size in
                let colours = fade.palette(at: date).all
                for (index, circle) in B.circles.enumerated() {
                    let mask = masks[index]
                    let drift = t.map { DriftCurve.transform(circle, at: $0) } ?? DriftCurve.identity
                    var layer = g
                    layer.opacity = circle.opacity
                    layer.translateBy(x: circle.x + circle.size / 2 + drift.dx, y: circle.y + circle.size / 2 + drift.dy)
                    layer.scaleBy(x: drift.scale, y: drift.scale)
                    var image = layer.resolve(Image(decorative: mask.image, scale: BlurredDisc.pixelsPerPoint).renderingMode(.template))
                    image.shading = .color(colours[index].color)
                    layer.draw(image, in: CGRect(x: -mask.side / 2, y: -mask.side / 2, width: mask.side, height: mask.side))
                }
                g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(NowPlayingValues.Colours.backgroundScrim))
            }
        }
        .onAppear {
            fade = ColourFade(palette: palette)
            openedAt = Date()
            clock.setRunning(running && !reduceMotion, at: Date())
        }
        .onChange(of: running) { _, on in clock.setRunning(on && !reduceMotion, at: Date()) }
        .onChange(of: palette) { _, new in
            // Colours that are known when the player opens are there at once (0.39.0).
            let opening = openedAt.map { -$0.timeIntervalSinceNow < 0.1 } ?? true
            fade.change(to: new, at: Date(), over: blend ?? B.colourCrossFade, instant: reduceMotion || opening)
            fadeChanges += 1
        }
        .task(id: fadeChanges) {
            guard fadeChanges > 0 else { return }
            try? await Task.sleep(for: .seconds(fade.duration + 0.1))
            fadeEnds += 1
        }
        .accessibilityHidden(true)
    }
}

/// Seconds of drift so far. Paused drift keeps its position (CSS `animation-play-state: paused`).
struct DriftClock {
    private var accumulated: Double = 0
    private var runningSince: Date?

    func time(at date: Date) -> Double {
        accumulated + (runningSince.map { max(date.timeIntervalSince($0), 0) } ?? 0)
    }

    mutating func setRunning(_ on: Bool, at date: Date) {
        if on, runningSince == nil {
            runningSince = date
        } else if !on, let since = runningSince {
            accumulated += max(date.timeIntervalSince(since), 0)
            runningSince = nil
        }
    }
}

/// The 1.2 s colour cross-fade (CSS `transition: background 1.2s ease`).
struct ColourFade {
    private var from: CoverPalette
    private var to: CoverPalette
    private var start: Date = .distantPast
    private(set) var duration = NowPlayingValues.Background.colourCrossFade

    init(palette: CoverPalette) {
        from = palette
        to = palette
    }

    func isFading(at date: Date) -> Bool {
        date.timeIntervalSince(start) < duration
    }

    func palette(at date: Date) -> CoverPalette {
        let p = date.timeIntervalSince(start) / duration
        guard p < 1 else { return to }
        // CSS `ease` = cubic-bezier(0.25, 0.1, 0.25, 1).
        return .mix(from, to, CubicBezier.value(max(p, 0), x1: 0.25, y1: 0.1, x2: 0.25, y2: 1))
    }

    mutating func change(to new: CoverPalette, at date: Date, over seconds: Double, instant: Bool) {
        from = instant ? new : palette(at: date)
        to = new
        duration = seconds
        start = instant ? .distantPast : date
    }
}

/// The CSS keyframes dcA/dcB/dcC: 0%, 50%, 100%, `ease-in-out` per segment, `alternate`, infinite.
enum DriftCurve {
    struct Transform {
        var dx: CGFloat
        var dy: CGFloat
        var scale: CGFloat
    }

    /// Reduce Motion: CSS `animation: none` -> no transform at all.
    static let identity = Transform(dx: 0, dy: 0, scale: 1)

    static func transform(_ circle: NowPlayingValues.Background.DriftCircle, at time: Double) -> Transform {
        let cycles = time / circle.duration
        let iteration = Int(cycles.rounded(.down))
        var progress = cycles - Double(iteration)
        if iteration % 2 == 1 { progress = 1 - progress } // alternate
        let k = circle.keyframes
        let segment = progress < 0.5 ? 0 : 1
        let local = (progress - Double(segment) * 0.5) / 0.5
        let e = NowPlayingValues.Background.easeInOut
        let eased = CGFloat(CubicBezier.value(local, x1: e.x1, y1: e.y1, x2: e.x2, y2: e.y2))
        let a = k[segment], b = k[segment + 1]
        return Transform(dx: a.x + (b.x - a.x) * eased,
                         dy: a.y + (b.y - a.y) * eased,
                         scale: a.scale + (b.scale - a.scale) * eased)
    }
}

/// CSS `cubic-bezier(x1, y1, x2, y2)`: y for a given x in 0...1.
enum CubicBezier {
    static func value(_ x: Double, x1: Double, y1: Double, x2: Double, y2: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        func bez(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
        }
        func slope(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * p1 + 6 * u * t * (p2 - p1) + 3 * t * t * (1 - p2)
        }
        // Newton, then bisection if the slope is too flat.
        var t = x
        for _ in 0..<8 {
            let err = bez(t, x1, x2) - x
            if abs(err) < 1e-6 { return bez(t, y1, y2) }
            let d = slope(t, x1, x2)
            if abs(d) < 1e-6 { break }
            t -= err / d
        }
        var lo = 0.0, hi = 1.0
        t = x
        for _ in 0..<30 {
            let v = bez(t, x1, x2)
            if abs(v - x) < 1e-6 { break }
            if v < x { lo = t } else { hi = t }
            t = (lo + hi) / 2
        }
        return bez(t, y1, y2)
    }
}

/// A white disc blurred like CSS `filter: blur(70px)`, as an alpha mask (template image).
@MainActor
enum BlurredDisc {
    struct Mask {
        let image: CGImage
        /// Side of the mask in points, centred on the circle.
        let side: CGFloat
    }

    static let pixelsPerPoint: CGFloat = 0.5
    private struct Key: Hashable { let diameter: CGFloat; let sigma: CGFloat }
    private static var cache: [Key: Mask] = [:]

    /// Default sigma: Now Playing's blur(70px). Home's static blobs pass blur(80px).
    static func mask(diameter: CGFloat, sigma: CGFloat = NowPlayingValues.Background.circleBlur) -> Mask {
        let key = Key(diameter: diameter, sigma: sigma)
        if let mask = cache[key] { return mask }
        let mask = render(diameter: diameter, sigma: sigma)
        cache[key] = mask
        return mask
    }

    /// The blurred disc reaches 0.1% at about 3.1 sigma past the edge; 4 sigma of margin is drawn.
    private static func render(diameter: CGFloat, sigma: CGFloat) -> Mask {
        let radius = Double(diameter / 2), s = Double(sigma)
        let margin = 4 * s
        let side = diameter + CGFloat(2 * margin)
        let pixels = Int((side * pixelsPerPoint).rounded(.up))
        let reach = radius + margin * 1.5 // corner distance is covered by the table, rest is 0

        // Radial profile: value of the blurred disc at distance rho from its centre.
        let steps = 1024
        let table: [Double] = (0...steps).map { i in
            profile(rho: reach * Double(i) / Double(steps), radius: radius, sigma: s)
        }

        var data = [UInt8](repeating: 0, count: pixels * pixels * 4)
        let centre = Double(pixels) / 2
        for y in 0..<pixels {
            for x in 0..<pixels {
                let dx = (Double(x) + 0.5 - centre) / Double(pixelsPerPoint)
                let dy = (Double(y) + 0.5 - centre) / Double(pixelsPerPoint)
                let rho = (dx * dx + dy * dy).squareRoot()
                let f = rho / reach * Double(steps)
                var value = 0.0
                if f < Double(steps) {
                    let i = Int(f), frac = f - Double(i)
                    value = table[i] + (table[i + 1] - table[i]) * frac
                }
                let a = UInt8(max(0, min(255, (value * 255).rounded())))
                let o = (y * pixels + x) * 4
                data[o] = a; data[o + 1] = a; data[o + 2] = a; data[o + 3] = a // premultiplied white
            }
        }
        let provider = CGDataProvider(data: Data(data) as CFData)!
        let image = CGImage(width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return Mask(image: image, side: CGFloat(pixels) / pixelsPerPoint)
    }

    /// Gaussian (standard deviation sigma) blur of a uniform disc, at distance rho:
    /// (1/sigma^2) * integral 0..R of r * exp(-(r-rho)^2 / 2sigma^2) * I0e(r*rho/sigma^2) dr  (Simpson).
    private static func profile(rho: Double, radius: Double, sigma: Double) -> Double {
        let n = 400
        let h = radius / Double(n)
        let s2 = sigma * sigma
        func f(_ r: Double) -> Double {
            let d = r - rho
            return r * exp(-d * d / (2 * s2)) * besselI0Scaled(r * rho / s2)
        }
        var sum = f(0) + f(radius)
        for i in 1..<n { sum += f(Double(i) * h) * (i % 2 == 1 ? 4 : 2) }
        return min(max(sum * h / 3 / s2, 0), 1)
    }

    /// exp(-x) * I0(x), Abramowitz & Stegun 9.8.1 / 9.8.2.
    private static func besselI0Scaled(_ x: Double) -> Double {
        let ax = abs(x)
        if ax <= 3.75 {
            let t = (ax / 3.75) * (ax / 3.75)
            let i0 = 1 + t * (3.5156229 + t * (3.0899424 + t * (1.2067492 + t * (0.2659732 + t * (0.0360768 + t * 0.0045813)))))
            return i0 * exp(-ax)
        }
        let t = 3.75 / ax
        let p = 0.39894228 + t * (0.01328592 + t * (0.00225319 + t * (-0.00157565 + t * (0.00916281
            + t * (-0.02057706 + t * (0.02635537 + t * (-0.01647633 + t * 0.00392377)))))))
        return p / ax.squareRoot()
    }
}
