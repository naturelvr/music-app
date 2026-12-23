import CoreGraphics
import ImageIO
import SwiftUI
import Synchronization
import UIKit

/// Loads cover art at the size it is shown: requests that size from the
/// server, decodes it at that size off the main thread, and keeps decoded
/// images in a bounded memory cache. The URL cache keeps the bytes on disk.
/// Videos (0.39.0): the largest still there is, without the film's black bars.
final class ArtworkLoader: @unchecked Sendable {
    // @unchecked: NSCache, URLSession and Mutex are thread-safe; nothing else is stored.
    static let shared = ArtworkLoader()

    enum Answer {
        case image(UIImage)
        /// The server has no such picture: asking again doesn't help.
        case missing
        /// No connection or a passing error.
        case failed
    }

    private let images = NSCache<NSString, UIImage>()
    /// The pictures of lists, one per cover: there at once while a larger one loads (0.39.0).
    private let early = NSCache<NSString, UIImage>()
    /// Decoded bytes of the largest picture kept in `early`, so a few big ones don't push out the rest.
    private static let earlyLimit = 1024 * 1024
    /// The current song's picture from the lock screen, kept until the next song: opening the player always
    /// finds it (0.39.0).
    private let current = Mutex<(url: URL, image: UIImage)?>(nil)
    private let session: URLSession
    /// The covers on disk (Settings > Storage, 0.23.0): room for those of 5 GB of saved songs (0.42.0).
    private let diskCache = ArtworkLoader.openDiskCache()

    private init() {
        images.totalCostLimit = 16 * 1024 * 1024 // decoded bytes
        early.totalCostLimit = 6 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.urlCache = diskCache
        config.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: config)
    }

    /// A folder of its own (0.42.0): the usual one belongs to `URLCache.shared` too, which has a smaller limit.
    private static func openDiskCache() -> URLCache {
        let folder = URL.cachesDirectory.appending(path: "Covers")
        if !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
            // The covers from before 0.42.0 are in the usual folder; they are loaded once more.
            Task.detached(priority: .utility) { URLCache.shared.removeAllCachedResponses() }
        }
        return URLCache(memoryCapacity: 0, diskCapacity: 500 * 1024 * 1024, directory: folder)
    }

    /// Bytes of covers on disk.
    var diskBytes: Int { diskCache.currentDiskUsage }

    /// Settings > Storage > Clear cache: covers on disk and decoded in memory.
    func clear() {
        diskCache.removeAllCachedResponses()
        images.removeAllObjects()
        early.removeAllObjects()
    }

    func keepCurrent(_ image: UIImage, of url: URL) {
        current.withLock { $0 = (url, image) }
    }

    // MARK: Pictures

    /// 0.18.0: also a non-square size (artist photos). With the address's `-p` flag the image server
    /// returns a centre crop at exactly this size (checked 20 Dec on a 12:5 artist photo).
    func load(_ url: URL, width: Int, height: Int) async -> Answer {
        let key = Self.key(url, width, height)
        if let known = images.object(forKey: key) { return .image(known) }
        switch await file(CoverAddress.candidates(url.absoluteString, width: width, height: height)) {
        case let .found(data, address, isBest):
            guard !Task.isCancelled else { return .failed }
            let isStill = CoverAddress.stillID(address) != nil
            guard let image = Self.decode(data, pixels: max(width, height), isStill: isStill) else { return .missing }
            keep(image, key: isBest ? key : nil, of: url)
            return .image(image)
        case .missing: return .missing
        case .failed: return .failed
        }
    }

    /// One try.
    func image(for url: URL, pixels: Int) async -> UIImage? {
        guard case let .image(image) = await load(url, width: pixels, height: pixels) else { return nil }
        return image
    }

    /// Tries again after a failed load, until the task is cancelled (0.39.0). Nil: cancelled, or no such picture.
    func persistentImage(for url: URL, width: Int, height: Int) async -> UIImage? {
        var attempt = 0
        while !Task.isCancelled {
            switch await load(url, width: width, height: height) {
            case let .image(image): return image
            case .missing: return nil
            case .failed: try? await Task.sleep(for: Self.retryDelay(attempt))
            }
            attempt += 1
        }
        return nil
    }

    /// After 2, 5 and 15 s, then every 30 s.
    static func retryDelay(_ attempt: Int) -> Duration {
        let delays: [Duration] = [.seconds(2), .seconds(5), .seconds(15)]
        return attempt < delays.count ? delays[attempt] : .seconds(30)
    }

    /// What is in memory already: this size, or the one another place has shown (0.39.0).
    func ready(_ url: URL, width: Int, height: Int) -> UIImage? {
        if let exact = images.object(forKey: Self.key(url, width, height)) { return exact }
        if let kept = current.withLock({ $0 }), kept.url == url { return kept.image }
        return early.object(forKey: url.absoluteString as NSString)
    }

    /// Fetches a cover's file only, into the disk cache; nothing is decoded or kept in memory (0.37.1).
    func prefetch(_ url: URL, pixels: Int) async {
        guard images.object(forKey: Self.key(url, pixels, pixels)) == nil else { return }
        _ = await file(CoverAddress.candidates(url.absoluteString, width: pixels, height: pixels))
    }

    private static func key(_ url: URL, _ width: Int, _ height: Int) -> NSString {
        "\(width)x\(height) \(url.absoluteString)" as NSString
    }

    /// - Parameter key: nil for a picture that a better one should replace next time.
    private func keep(_ image: UIImage, key: NSString?, of url: URL) {
        let bytes = image.cgImage.map { $0.width * $0.height * 4 } ?? 0
        if let key { images.setObject(image, forKey: key, cost: bytes) }
        let name = url.absoluteString as NSString
        let known = early.object(forKey: name)?.size.width ?? 0
        if bytes <= Self.earlyLimit, image.size.width > known { early.setObject(image, forKey: name, cost: bytes) }
    }

    // MARK: Files

    private enum File {
        /// Not the best: what is on disk while the better ones can't be reached.
        case found(Data, address: String, isBest: Bool)
        case missing
        case failed
    }

    /// The first address that has a picture.
    private func file(_ addresses: [String]) async -> File {
        // On disk already: the better ones before it don't exist, so nothing is asked, also without a network.
        for address in addresses.dropLast() {
            if let data = saved(address) { return .found(data, address: address, isBest: true) }
        }
        for address in addresses {
            guard let url = URL(string: address) else { continue }
            guard let (data, response) = try? await session.data(from: url) else { return lastSaved(addresses) }
            // A still that doesn't exist comes as a grey picture with a 404.
            switch Self.status(response) {
            case 200:
                return .found(data, address: address, isBest: true)
            case 408, 429, 500...:
                diskCache.removeCachedResponse(for: URLRequest(url: url))
                return lastSaved(addresses)
            default:
                continue
            }
        }
        return .missing
    }

    private func lastSaved(_ addresses: [String]) -> File {
        guard let address = addresses.last, let data = saved(address) else { return .failed }
        return .found(data, address: address, isBest: false)
    }

    private func saved(_ address: String) -> Data? {
        guard let url = URL(string: address), let known = diskCache.cachedResponse(for: URLRequest(url: url)),
              Self.status(known.response) == 200 else { return nil }
        return known.data
    }

    private static func status(_ response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 200
    }

    // MARK: Decoding

    /// - Parameter pixels: the longer side of the place it is shown in.
    private static func decode(_ data: Data, pixels: Int, isStill: Bool) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        // A still is wide and its middle is shown, at most a film's 2.4:1: that long for enough height.
        let longest = isStill ? Int((Double(pixels) * 2.4).rounded(.up)) : pixels
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: longest,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: isStill ? withoutFilmBars(image) : image)
    }

    private static func withoutFilmBars(_ image: CGImage) -> CGImage {
        let cut = FilmBars.cut(rows: brightestPerRow(image))
        guard cut > 0 else { return image }
        return image.cropping(to: CGRect(x: 0, y: cut, width: image.width, height: image.height - 2 * cut)) ?? image
    }

    /// Only the middle half of the width: a logo often sits in the corner of the lower bar.
    private static func brightestPerRow(_ image: CGImage) -> [UInt8] {
        let columns = 64, rows = image.height
        var pixels = [UInt8](repeating: 0, count: columns * rows)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: columns, height: rows, bitsPerComponent: 8,
                                          bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: -columns / 2, y: 0, width: columns * 2, height: rows))
            return true
        }
        guard drawn else { return [] }
        return (0..<rows).map { row in pixels[(row * columns)..<((row + 1) * columns)].max() ?? 0 }
    }
}

/// 0.18.0: an image filling `width` x `height` (artist photos are cropped by the image server
/// to this size; others are scaled to fill and clipped).
/// 0.39.0: what is in memory shows at once, a failed load is tried again, and a picture stays until the
/// address changes.
struct WideArtwork: View {
    let url: URL?
    let width: CGFloat
    let height: CGFloat

    @Environment(\.displayScale) private var displayScale
    @State private var loaded: (url: URL, image: UIImage)?

    private var pixels: (width: Int, height: Int) {
        (Int((width * displayScale).rounded()), Int((height * displayScale).rounded()))
    }

    private var image: UIImage? {
        guard let url else { return nil }
        if let loaded, loaded.url == url { return loaded.image }
        return ArtworkLoader.shared.ready(url, width: pixels.width, height: pixels.height)
    }

    var body: some View {
        ZStack {
            HomeValues.Colours.coverPlaceholder
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .task(id: url) {
            guard let url, loaded?.url != url,
                  let image = await ArtworkLoader.shared.persistentImage(for: url, width: pixels.width, height: pixels.height),
                  !Task.isCancelled else { return }
            loaded = (url, image)
        }
    }
}
