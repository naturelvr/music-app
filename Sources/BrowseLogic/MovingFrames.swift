import Foundation

/// The blurred copy of a moving cover (0.46.0): a few very small pictures, already blurred, shown large
/// behind lyrics and queue. Far less work for the phone than blurring the video while it plays.
/// Pure; tested on Ubuntu.
struct MovingFrames: Sendable {
    /// Three bytes a pixel, rows from the top.
    typealias Picture = [UInt8]

    let width: Int
    let height: Int
    let count: Int
    /// Seconds of the whole loop.
    let duration: Double
    private let bytes: [UInt8]
    /// Each picture's brightness, 0 to 1.
    private let means: [Double]

    private var length: Int { width * height * 3 }

    /// Nil if the data isn't whole.
    init?(data: Data, width: Int, height: Int, count: Int, duration: Double) {
        let length = width * height * 3
        guard length > 0, count > 0, duration > 0, data.count == length * count else { return nil }
        self.width = width
        self.height = height
        self.count = count
        self.duration = duration
        let bytes = [UInt8](data)
        self.bytes = bytes
        means = (0..<count).map { Self.mean(bytes[($0 * length)..<(($0 + 1) * length)]) }
    }

    /// The picture at `position` seconds, four bytes a pixel, between the two nearest ones. In the last
    /// `overlap` seconds the start of the loop already blends in, as in the cover. Never brighter than `limit`.
    func picture(at position: Double, overlap: Double, limit: Double) -> [UInt8] {
        var parts = neighbours(position)
        let ahead = position - (duration - overlap)
        if overlap > 0, ahead > 0 {
            let share = MovingLoop.blend(ahead, overlap: overlap)
            parts = parts.map { ($0.index, $0.weight * (1 - share)) }
                + neighbours(ahead).map { ($0.index, $0.weight * share) }
        }
        let brightness = parts.reduce(0) { $0 + means[$1.index] * $1.weight }
        let gain = brightness > limit ? limit / brightness : 1
        var sums = [Float](repeating: 0.5, count: length)
        bytes.withUnsafeBufferPointer { source in
            for part in parts where part.weight > 0 {
                let weight = Float(part.weight * gain)
                let start = part.index * length
                for i in 0..<length { sums[i] += Float(source[start + i]) * weight }
            }
        }
        var out = [UInt8](repeating: 255, count: width * height * 4)
        for pixel in 0..<(width * height) {
            for channel in 0..<3 { out[pixel * 4 + channel] = UInt8(min(255, sums[pixel * 3 + channel])) }
        }
        return out
    }

    private func neighbours(_ position: Double) -> [(index: Int, weight: Double)] {
        let place = max(0, position) / duration * Double(count)
        let whole = place.rounded(.down)
        let index = Int(whole) % count
        return [(index, 1 - (place - whole)), ((index + 1) % count, place - whole)]
    }

    // MARK: Making them

    /// The picture at a small size: each pixel is the average of all it stands for. `source`: four bytes a
    /// pixel, blue first, as the video decoder gives them. Empty if it doesn't fit.
    static func shrunk(_ source: UnsafeRawBufferPointer, width: Int, height: Int, bytesPerRow: Int,
                       to small: (width: Int, height: Int)) -> Picture {
        guard small.width > 0, small.height > 0, width >= small.width, height >= small.height,
              bytesPerRow >= width * 4, source.count >= bytesPerRow * (height - 1) + width * 4 else { return [] }
        let columns = (0...small.width).map { $0 * width / small.width }
        let rows = (0...small.height).map { $0 * height / small.height }
        var out = Picture()
        out.reserveCapacity(small.width * small.height * 3)
        for row in 0..<small.height {
            var sums = [Int](repeating: 0, count: small.width * 3)
            for y in rows[row]..<rows[row + 1] {
                for column in 0..<small.width {
                    var red = 0, green = 0, blue = 0
                    for x in columns[column]..<columns[column + 1] {
                        let at = y * bytesPerRow + x * 4
                        blue += Int(source[at])
                        green += Int(source[at + 1])
                        red += Int(source[at + 2])
                    }
                    sums[column * 3] += red
                    sums[column * 3 + 1] += green
                    sums[column * 3 + 2] += blue
                }
            }
            for i in sums.indices {
                let pixels = (rows[row + 1] - rows[row]) * (columns[i / 3 + 1] - columns[i / 3])
                out.append(UInt8((sums[i] + pixels / 2) / pixels))
            }
        }
        return out
    }

    /// Gaussian blur; `sigma` in pixels. Past its edges the picture goes on mirrored.
    static func blurred(_ picture: Picture, width: Int, height: Int, sigma: Double) -> Picture {
        guard sigma > 0, width > 0, height > 0, picture.count == width * height * 3 else { return picture }
        let reach = Int((sigma * 3).rounded(.up))
        let raw = (-reach...reach).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let total = raw.reduce(0, +)
        let weights = raw.map { Float($0 / total) }
        let across = smoothed(picture.map { Float($0) }, count: width, step: 3, lines: height, lineStep: width * 3,
                              weights: weights)
        return smoothed(across, count: height, step: width * 3, lines: width, lineStep: 3, weights: weights)
            .map { UInt8(min(255, max(0, $0.rounded()))) }
    }

    /// One direction of the blur, line by line.
    private static func smoothed(_ values: [Float], count: Int, step: Int, lines: Int, lineStep: Int,
                                 weights: [Float]) -> [Float] {
        let reach = weights.count / 2
        let sources = (0..<count).map { place in weights.indices.map { mirrored(place + $0 - reach, count) * step } }
        var out = [Float](repeating: 0, count: values.count)
        for place in 0..<count {
            let from = sources[place]
            for line in 0..<lines {
                for channel in 0..<3 {
                    let base = line * lineStep + channel
                    var sum: Float = 0
                    for i in weights.indices { sum += values[base + from[i]] * weights[i] }
                    out[base + place * step] = sum
                }
            }
        }
        return out
    }

    private static func mirrored(_ index: Int, _ count: Int) -> Int {
        var index = index
        while index < 0 || index >= count { index = index < 0 ? -index - 1 : 2 * count - 1 - index }
        return index
    }

    /// Flashes and hard cuts evened out: each picture becomes the average of `window` pictures around it.
    /// The loop has no end, so the first one also looks back at the last ones.
    static func evened(_ pictures: [Picture], window: Int) -> [Picture] {
        let count = pictures.count
        guard count > 1, window > 1, let length = pictures.first?.count else { return pictures }
        let window = min(window, count)
        func picture(_ index: Int) -> Picture { pictures[((index % count) + count) % count] }
        var sums = [Int](repeating: 0, count: length)
        for index in (-window / 2)..<(window - window / 2) {
            let next = picture(index)
            for i in 0..<length { sums[i] += Int(next[i]) }
        }
        var out: [Picture] = []
        out.reserveCapacity(count)
        for index in 0..<count {
            out.append(sums.map { UInt8(($0 + window / 2) / window) })
            let old = picture(index - window / 2), new = picture(index + window - window / 2)
            for i in 0..<length { sums[i] += Int(new[i]) - Int(old[i]) }
        }
        return out
    }

    /// Every value times `scale`, plus `lift` (of 255).
    static func levels(_ picture: Picture, scale: Double, lift: Double) -> Picture {
        let table = (0...255).map { UInt8(min(255, max(0, (Double($0) * scale + lift).rounded()))) }
        return picture.map { table[Int($0)] }
    }

    /// `wanted` of the pictures, evenly spaced.
    static func thinned(_ pictures: [Picture], to wanted: Int) -> [Picture] {
        guard wanted > 0, wanted < pictures.count else { return pictures }
        return (0..<wanted).map { pictures[$0 * pictures.count / wanted] }
    }

    /// Three bytes a pixel become four, as `picture(at:)` gives them.
    static func fourBytes(_ picture: Picture) -> [UInt8] {
        var out = [UInt8](repeating: 255, count: picture.count / 3 * 4)
        for pixel in 0..<(picture.count / 3) {
            for channel in 0..<3 { out[pixel * 4 + channel] = picture[pixel * 3 + channel] }
        }
        return out
    }

    /// The picture goes on below its lower edge, mirrored, until it has `rows` rows (0.47.0). Four bytes a
    /// pixel. Nil if it doesn't fit.
    static func extended(_ pixels: [UInt8], width: Int, height: Int, to rows: Int) -> [UInt8]? {
        let line = width * 4
        guard width > 0, height > 0, rows >= height, rows <= height * 2, pixels.count == line * height else { return nil }
        var out = pixels
        out.reserveCapacity(line * rows)
        for row in 0..<(rows - height) {
            let start = (height - 1 - row) * line
            out.append(contentsOf: pixels[start..<start + line])
        }
        return out
    }

    static func mean(_ bytes: some Collection<UInt8>) -> Double {
        guard !bytes.isEmpty else { return 0 }
        return Double(bytes.reduce(0) { $0 + Int($1) }) / Double(bytes.count) / 255
    }
}

/// How a moving cover starts over (0.46.0): its start blends in over its end.
enum MovingLoop {
    /// The end doesn't meet the start.
    static let longOverlap: Double = 0.6
    /// It does: just enough to hide the moment the second player needs to start.
    static let shortOverlap: Double = 0.12

    static func overlap(jumps: Bool, duration: Double) -> Double {
        min(jumps ? longOverlap : shortOverlap, duration / 4)
    }

    /// How much of the start shows, `passed` seconds into the overlap.
    static func blend(_ passed: Double, overlap: Double) -> Double {
        guard overlap > 0 else { return 1 }
        let x = min(1, max(0, passed / overlap))
        return x * x * (3 - 2 * x)
    }

    /// `seconds` later in the loop. While the start blends in it already runs, so the next round begins there.
    static func advance(_ position: Double, by seconds: Double, duration: Double, overlap: Double) -> Double {
        let round = duration - overlap
        guard round > 0 else { return 0 }
        var next = position + seconds
        while next >= duration { next -= round }
        return next
    }

    /// The step from the last picture to the first is clearly larger than the usual one.
    static func jumps(_ pictures: [MovingFrames.Picture]) -> Bool {
        guard pictures.count > 2, let first = pictures.first, let last = pictures.last else { return false }
        let steps = zip(pictures, pictures.dropFirst()).map(difference).sorted()
        return difference(last, first) > max(2 * steps[steps.count / 2], smallestJump)
    }

    /// Of 255, on average over the picture.
    private static let smallestJump: Double = 2

    private static func difference(_ a: MovingFrames.Picture, _ b: MovingFrames.Picture) -> Double {
        Double(zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(max(1, a.count))
    }
}

/// Which moving covers stay on the phone (0.46.0): up to 500 MB, the longest unused go first.
enum MovingCoverRules {
    struct Saved: Equatable, Sendable {
        let albumID: Int
        let bytes: Int
        let lastUsed: Date
    }

    static let limit = 500_000_000
    /// "This album has none" is asked again after a week, as with lyrics.
    static let noneKeptFor: TimeInterval = 7 * 24 * 60 * 60

    static func toRemove(_ saved: [Saved], inUse: Int?, limit: Int = limit) -> [Int] {
        var total = saved.reduce(0) { $0 + $1.bytes }
        var removed: [Int] = []
        for cover in saved.sorted(by: { $0.lastUsed < $1.lastUsed }) where cover.albumID != inUse {
            guard total > limit else { break }
            removed.append(cover.albumID)
            total -= cover.bytes
        }
        return removed
    }
}
