import CVela
import Foundation

/// The window's side of the bridge.
struct Host: @unchecked Sendable {
    let host: VelaHost

    func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        String(decoding: data, as: UTF8.self).withCString { host.message(host.context, $0) }
    }

    func keep(_ data: Data, as name: String) -> Bool {
        data.withUnsafeBytes { bytes in
            guard let start = bytes.bindMemory(to: UInt8.self).baseAddress else { return false }
            return host.keepPicture(host.context, name, start, Int64(bytes.count)) == 1
        }
    }

    func keep(_ pixels: [UInt8], width: Int, height: Int, as name: String) {
        host.keepPixels(host.context, name, pixels, Int32(width), Int32(height))
    }

    func sample(_ name: String, width: Int, height: Int, crops: Bool) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: width * height * 4)
        return host.sample(host.context, name, Int32(width), Int32(height), crops ? 1 : 0, &out) == 1 ? out : nil
    }
}

/// What the player takes from a cover, by the iPhone app's rules.
enum CoverLook {
    // MARK: The blurred copy, as `CoverSoftener` with Glass

    private static let size = (width: 60, height: 80)
    private static let blur: Double = 60 * 60 / 402
    private static let brightness: Double = 0.6
    private static let brightest: Double = 95.0 / 255
    private static let rows = 130

    static func soften(_ name: String, as soft: String, _ host: Host) {
        guard let pixels = host.sample(name, width: size.width, height: size.height, crops: true) else { return }
        let small = pixels.withUnsafeBytes {
            MovingFrames.shrunk($0, width: size.width, height: size.height, bytesPerRow: size.width * 4, to: size)
        }
        let dark = MovingFrames.levels(MovingFrames.blurred(small, width: size.width, height: size.height, sigma: blur),
                                       scale: brightness, lift: 0)
        let mean = MovingFrames.mean(dark)
        let even = mean > brightest ? MovingFrames.levels(dark, scale: brightest / mean, lift: 0) : dark
        guard let long = MovingFrames.extended(MovingFrames.fourBytes(even), width: size.width, height: size.height, to: rows) else { return }
        host.keep(long, width: size.width, height: rows, as: soft)
    }

    // MARK: The highlight, as `CoverColourExtractor` and `CoverHighlight`

    private static let side = 64
    private static let greyLimit = 0.15
    private static let minShare = 0.01
    private static let lowColourShare = 0.1

    /// Bright, with the hue of the colour that covers most of the art. Hue in degrees.
    static func highlight(_ name: String, _ host: Host) -> HighlightColour.HSB? {
        guard let pixels = host.sample(name, width: side, height: side, crops: false) else { return nil }
        var count = [Int](repeating: 0, count: 512)
        var sum = [SIMD3<Double>](repeating: .zero, count: 512)
        var colourful = 0
        for i in 0..<(side * side) {
            let b = Int(pixels[i * 4]), g = Int(pixels[i * 4 + 1]), r = Int(pixels[i * 4 + 2])
            let key = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5)
            let colour = SIMD3(Double(r), Double(g), Double(b)) / 255
            count[key] += 1
            sum[key] += colour
            let look = hsb(colour)
            if look.v >= 0.15, look.v <= 0.95, look.s >= greyLimit { colourful += 1 }
        }
        let total = side * side
        let buckets = count.indices.filter { Double(count[$0]) / Double(total) >= minShare }
            .sorted { count[$0] > count[$1] }
            .map { hsb(sum[$0] / Double(count[$0])) }
        guard let main = buckets.first else { return nil }
        // Grey art keeps its own colour. In colourful art a grey main colour borrows the hue of the most saturated one.
        if Double(colourful) / Double(total) < lowColourShare { return HighlightColour.bright(hue: main.h, saturation: main.s) }
        let source = main.s < greyLimit ? buckets.filter { $0.s >= greyLimit }.max { $0.s < $1.s } : nil
        return HighlightColour.bright(hue: (source ?? main).h, saturation: max(main.s, 0.5))
    }

    private static func hsb(_ c: SIMD3<Double>) -> HighlightColour.HSB {
        let high = c.max(), low = c.min(), delta = high - low
        var h = 0.0
        if delta > 0 {
            if high == c.x { h = 60 * ((c.y - c.z) / delta).truncatingRemainder(dividingBy: 6) }
            else if high == c.y { h = 60 * ((c.z - c.x) / delta + 2) }
            else { h = 60 * ((c.x - c.y) / delta + 4) }
        }
        return HighlightColour.HSB(h: h < 0 ? h + 360 : h, s: high == 0 ? 0 : delta / high, v: high)
    }
}
