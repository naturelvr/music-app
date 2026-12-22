import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import SwiftUI
import UIKit

/// An sRGB colour as plain numbers, so it can be mixed for the 1.2 s cross-fade.
struct RGB: Equatable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }

    static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        RGB(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t)
    }

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(hex: UInt32) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
    }

    /// Hue in degrees (0..<360), saturation and brightness in 0...1 (HSB, like UIColor).
    var hsb: (h: Double, s: Double, v: Double) {
        let maxC = max(r, g, b), minC = min(r, g, b), delta = maxC - minC
        var h = 0.0
        if delta > 0 {
            if maxC == r { h = 60 * ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxC == g { h = 60 * ((b - r) / delta + 2) }
            else { h = 60 * ((r - g) / delta + 4) }
        }
        if h < 0 { h += 360 }
        return (h, maxC == 0 ? 0 : delta / maxC, maxC)
    }

    init(h: Double, s: Double, v: Double) {
        let c = v * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let (r1, g1, b1): (Double, Double, Double) = switch h {
        case ..<60: (c, x, 0)
        case ..<120: (x, c, 0)
        case ..<180: (0, c, x)
        case ..<240: (0, x, c)
        case ..<300: (x, 0, c)
        default: (c, 0, x)
        }
        self.init(r: r1 + m, g: g1 + m, b: b1 + m)
    }
}

/// c1, c2, c3 for the background circles.
struct CoverPalette: Equatable, Sendable {
    var c1: RGB
    var c2: RGB
    var c3: RGB

    var all: [RGB] { [c1, c2, c3] }

    /// Neutral blue-grey (Nikola): only if extraction fails completely. Same as NowPlayingValues.CoverColours.fallbackC1-3.
    static let fallback = CoverPalette(c1: RGB(hex: 0x8A97A6), c2: RGB(hex: 0x5F6F85), c3: RGB(hex: 0x4D5D70))

    static func mix(_ a: CoverPalette, _ b: CoverPalette, _ t: Double) -> CoverPalette {
        CoverPalette(c1: .mix(a.c1, b.c1, t), c2: .mix(a.c2, b.c2, t), c3: .mix(a.c3, b.c3, t))
    }
}

/// The player's highlight and the dark colour for icons on it (`HighlightColour`, 0.35.0).
struct CoverHighlight: Equatable, Sendable {
    let bright: RGB
    let ink: RGB
}

extension CoverPalette {
    var highlight: CoverHighlight {
        let main = c1.hsb
        let bright = HighlightColour.bright(hue: main.h, saturation: main.s)
        let ink = HighlightColour.ink(hue: main.h, saturation: main.s)
        return CoverHighlight(bright: RGB(h: bright.h, s: bright.s, v: bright.v), ink: RGB(h: ink.h, s: ink.s, v: ink.v))
    }
}

/// The cover behind open lyrics, blurred once per song in a small picture (0.35.0). Edges are
/// continued outwards, so the blur doesn't fade out at the sides.
enum CoverSoftener {
    private static let side: CGFloat = 108

    static func soften(_ image: UIImage, blurShare: CGFloat) -> UIImage? {
        guard let full = image.cgImage else { return nil }
        let scale = side / CGFloat(min(full.width, full.height))
        let small = CIImage(cgImage: full).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let area = small.extent.integral
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: Double(side * blurShare)).cropped(to: area)
        guard let result = CIContext().createCGImage(blurred, from: area) else { return nil }
        return UIImage(cgImage: result)
    }
}

/// What the extraction found, for the debug log.
struct CoverAnalysis: Sendable {
    var palette: CoverPalette
    /// Why the fallback colours were used, if they were.
    var fallbackReason: String?
    /// Grey or very low-colour art: colours kept desaturated.
    var lowColour: Bool
    /// Share of opaque pixels with saturation >= 0.15, not near-black or near-white (0...1).
    var colourShare: Double = 0
    /// How many distinct colours the art had (1-3); missing ones repeat the last found.
    var distinctFound: Int
    /// Rows at the top and bottom that are nearly black across the whole width (in a 64 px sample).
    var darkRowsTop: Int
    var darkRowsBottom: Int
}

enum CoverColourExtractor {
    private typealias V = NowPlayingValues.CoverColours
    private static let sample = 64
    /// Below this HSB saturation a colour has no meaningful hue ("near-grey").
    private static let greyLimit = 0.15
    /// A bucket must cover this share of the pixels to count as a colour of the art.
    private static let minShare = 0.01

    /// Nikola's rule: the three most dominant, distinct colours, c1 = largest area;
    /// saturation raised to at least 0.5, brightness kept in 0.45...0.85. Grey or very
    /// low-colour art keeps its desaturated colours (no boost). Fallback only on complete failure.
    static func analyse(_ image: UIImage) -> CoverAnalysis {
        guard let cg = image.cgImage, let pixels = downsample(cg) else {
            return CoverAnalysis(palette: .fallback, fallbackReason: "could not read the image", lowColour: false, distinctFound: 0, darkRowsTop: 0, darkRowsBottom: 0)
        }
        let n = sample
        let (top, bottom) = darkRows(pixels, n: n)

        // Buckets of 3 bits per channel (512), averaged.
        var count = [Int](repeating: 0, count: 512)
        var sum = [(Double, Double, Double)](repeating: (0, 0, 0), count: 512)
        var total = 0
        var colourful = 0
        for i in 0..<(n * n) {
            let a = pixels[i * 4 + 3]
            guard a >= 128 else { continue } // transparent pixels don't count
            let r = Int(pixels[i * 4]), g = Int(pixels[i * 4 + 1]), b = Int(pixels[i * 4 + 2])
            let key = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5)
            count[key] += 1
            sum[key].0 += Double(r) / 255
            sum[key].1 += Double(g) / 255
            sum[key].2 += Double(b) / 255
            total += 1
            // Colour share, per pixel. Near-black and near-white pixels never count as
            // colourful (Nikola): their saturation is unreliable.
            let hsb = RGB(r: Double(r) / 255, g: Double(g) / 255, b: Double(b) / 255).hsb
            if hsb.v >= V.ignoreBelowBrightness, hsb.v <= V.ignoreAboveBrightness, hsb.s >= V.lowColourSaturation {
                colourful += 1
            }
        }
        guard total > 0 else {
            return CoverAnalysis(palette: .fallback, fallbackReason: "no opaque pixels", lowColour: false, distinctFound: 0, darkRowsTop: top, darkRowsBottom: bottom)
        }
        func bucketColour(_ k: Int) -> RGB {
            RGB(r: sum[k].0 / Double(count[k]), g: sum[k].1 / Double(count[k]), b: sum[k].2 / Double(count[k]))
        }
        let buckets = count.indices
            .filter { Double(count[$0]) / Double(total) >= minShare }
            .sorted { count[$0] > count[$1] }
            .map { bucketColour($0) }

        // Grey or very low-colour art (Nikola): its own dominant colours, kept desaturated,
        // brightness range applied, no saturation boost.
        // Share = colourful pixels / all opaque pixels.
        let colourShare = Double(colourful) / Double(total)
        let lowColour = colourShare < V.lowColourShare

        // Colourful art: near-grey colours have no hue of their own; they borrow the hue of
        // the art's most saturated colour (then get the 0.5 minimum like the others).
        let hueSource = buckets.map(\.hsb).filter { $0.s >= greyLimit }.max { $0.s < $1.s }

        var chosen: [(h: Double, s: Double, v: Double, grey: Bool)] = []
        for colour in buckets {
            let c = colour.hsb
            let grey = c.s < greyLimit
            let hue = (grey && !lowColour) ? (hueSource?.h ?? c.h) : c.h
            let candidate = (h: hue, s: c.s, v: c.v, grey: grey || lowColour)
            let isDistinct = chosen.allSatisfy { other in
                if candidate.grey || other.grey {
                    return abs(candidate.v - other.v) >= V.minimumBrightnessDistance
                }
                let d = abs(candidate.h - other.h)
                return min(d, 360 - d) >= V.minimumHueDistance
            }
            if isDistinct { chosen.append(candidate) }
            if chosen.count == 3 { break }
        }
        guard !chosen.isEmpty else {
            return CoverAnalysis(palette: .fallback, fallbackReason: "no colour covers 1% of the art", lowColour: lowColour,
                                 colourShare: colourShare, distinctFound: 0, darkRowsTop: top, darkRowsBottom: bottom)
        }
        let found = chosen.count
        while chosen.count < 3, let last = chosen.last { chosen.append(last) }

        let adjusted = chosen.map { c in
            RGB(h: c.h,
                s: lowColour ? c.s : max(c.s, V.minimumSaturation),
                v: min(max(c.v, V.brightnessRange.lowerBound), V.brightnessRange.upperBound))
        }
        return CoverAnalysis(palette: CoverPalette(c1: adjusted[0], c2: adjusted[1], c3: adjusted[2]),
                             fallbackReason: nil, lowColour: lowColour, colourShare: colourShare, distinctFound: found,
                             darkRowsTop: top, darkRowsBottom: bottom)
    }

    /// The whole image squeezed into 64 x 64 sRGB pixels (RGBA, not premultiplied by much: art is opaque).
    private static func downsample(_ image: CGImage) -> [UInt8]? {
        let n = sample
        var data = [UInt8](repeating: 0, count: n * n * 4)
        let ok = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                      bytesPerRow: n * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        return ok ? data : nil
    }

    /// Letterbox check: full-width rows darker than 6% brightness, counted from each edge.
    private static func darkRows(_ p: [UInt8], n: Int) -> (top: Int, bottom: Int) {
        func isDark(_ row: Int) -> Bool {
            (0..<n).allSatisfy { x in
                let i = (row * n + x) * 4
                return max(p[i], p[i + 1], p[i + 2]) < 16
            }
        }
        var top = 0
        while top < n / 2, isDark(top) { top += 1 }
        var bottom = 0
        while bottom < n / 2, isDark(n - 1 - bottom) { bottom += 1 }
        return (top, bottom)
    }
}

/// Debug only (cover test), REMOVE after the cover test (Nikola): the art's original pixel size, read from the image header.
/// YouTube Music art URLs (lh3.googleusercontent.com) carry their size, e.g. `=w120-h120-l90-rj`;
/// `=s0` asks for the original. The server may upscale on request, so the size of the
/// 1620 px request alone does not say how sharp the art really is.
enum CoverArtProbe {
    static func originalSize(of url: URL) async -> (width: Int, height: Int)? {
        let string = url.absoluteString
        guard url.host?.contains("googleusercontent") == true,
              let range = string.range(of: "=w", options: .backwards),
              let original = URL(string: String(string[..<range.lowerBound]) + "=s0") else { return nil }
        guard let (data, _) = try? await URLSession.shared.data(from: original),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }
}
