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

extension Host {
    /// A picked photo as the iPhone keeps it (`SquarePhoto`): the middle as a square, a JPEG. Nil if it isn't a picture.
    func square(_ data: Data, side: Int) -> Data? {
        var out: UnsafeMutablePointer<UInt8>?
        let size = data.withUnsafeBytes { host.squarePicture($0.bindMemory(to: UInt8.self).baseAddress, Int64(data.count), Int32(side), &out) }
        guard size > 0, let out else { return nil }
        return Data(bytesNoCopy: out, count: Int(size), deallocator: .free)
    }
}

/// What the player takes from a cover.
enum CoverLook {
    // MARK: The colours of the big player

    /// 64 x 64, strongly blurred, the cover's own colours. The shader `flow` moves and darkens them.
    private static let softSide = 64
    private static let sigma = 5.0

    static func soften(_ name: String, as soft: String, _ host: Host) {
        let n = softSide
        guard let pixels = host.sample(name, width: n, height: n, crops: true) else { return }
        // Blue comes first; the kept picture has red first.
        let start = (0..<(n * n)).map { SIMD3(Double(pixels[$0 * 4 + 2]), Double(pixels[$0 * 4 + 1]), Double(pixels[$0 * 4])) }
        let reach = Int((3 * sigma).rounded(.up))
        let raw = (-reach...reach).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let weights = raw.map { $0 / raw.reduce(0, +) }
        // Past the edge the cover goes on mirrored.
        func inside(_ i: Int) -> Int { i < 0 ? -1 - i : i >= n ? 2 * n - 1 - i : i }
        func blurred(_ from: [SIMD3<Double>], step: Int, across: Int) -> [SIMD3<Double>] {
            var out = from
            for line in 0..<n {
                for i in 0..<n {
                    var sum = SIMD3<Double>.zero
                    for k in -reach...reach { sum += from[line * across + inside(i + k) * step] * weights[k + reach] }
                    out[line * across + i * step] = sum
                }
            }
            return out
        }
        let smooth = blurred(blurred(start, step: 1, across: n), step: n, across: 1)
        var bytes = [UInt8](repeating: 255, count: n * n * 4)
        for (i, colour) in smooth.enumerated() {
            for k in 0..<3 { bytes[i * 4 + k] = UInt8(min(max(colour[k], 0), 255).rounded()) }
        }
        host.keep(bytes, width: n, height: n, as: soft)
    }

    /// The colour of Play and of lit buttons, and the dark one for the icons on it.
    struct Highlight: Sendable {
        let bright: HighlightColour.HSB
        let ink: HighlightColour.HSB

        init(hue: Double, saturation: Double) {
            bright = HighlightColour.bright(hue: hue, saturation: saturation)
            ink = HighlightColour.ink(hue: hue, saturation: saturation)
        }
    }

    // MARK: The highlight, as `CoverColourExtractor` and `CoverHighlight`

    private static let side = 64
    private static let greyLimit = 0.15
    private static let minShare = 0.01
    private static let lowColourShare = 0.1

    /// Bright, with the hue of the colour that covers most of the art.
    static func highlight(_ name: String, _ host: Host) -> Highlight? {
        main(name, host).map { Highlight(hue: $0.h, saturation: $0.s) }
    }

    /// The colour at the top of an album's page, red, green and blue: the cover's own, as strong as drawn.
    static func wash(_ name: String, _ host: Host) -> SIMD3<Double>? {
        guard let colour = main(name, host) else { return nil }
        let paper = SIMD3(18.0, 20, 22) / 255, share = 0.72
        return paper + (rgb(h: colour.h, s: colour.s, v: min(max(colour.v, 0.45), 0.9)) * 0.62 - paper) * share
    }

    private static func rgb(h: Double, s: Double, v: Double) -> SIMD3<Double> {
        func part(_ n: Double) -> Double {
            let k = (n + h / 60).truncatingRemainder(dividingBy: 6)
            return v - v * s * max(0, min(k, 4 - k, 1))
        }
        return SIMD3(part(5), part(3), part(1))
    }

    /// The colour that covers most of the art. Hue in degrees.
    private static func main(_ name: String, _ host: Host) -> HighlightColour.HSB? {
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
        if Double(colourful) / Double(total) < lowColourShare { return main }
        let source = main.s < greyLimit ? buckets.filter { $0.s >= greyLimit }.max { $0.s < $1.s } : nil
        return HighlightColour.HSB(h: (source ?? main).h, s: max(main.s, 0.5), v: (source ?? main).v)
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
