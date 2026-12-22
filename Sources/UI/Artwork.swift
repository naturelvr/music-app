import ImageIO
import SwiftUI
import UIKit

/// Loads cover art at the size it is shown: requests that size from the
/// server, decodes it at that size off the main thread, and keeps decoded
/// images in a bounded memory cache. The URL cache keeps the bytes on disk.
final class ArtworkLoader: @unchecked Sendable {
    // @unchecked: NSCache and URLSession are thread-safe; nothing else is stored.
    static let shared = ArtworkLoader()

    private let images = NSCache<NSString, UIImage>()
    private let session: URLSession
    /// The covers on disk (Settings > Storage, 0.23.0).
    private let diskCache = URLCache(memoryCapacity: 0, diskCapacity: 50 * 1024 * 1024)

    private init() {
        images.totalCostLimit = 16 * 1024 * 1024 // decoded bytes
        let config = URLSessionConfiguration.default
        config.urlCache = diskCache
        config.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: config)
    }

    /// Bytes of covers on disk.
    var diskBytes: Int { diskCache.currentDiskUsage }

    /// Settings > Storage > Clear cache: covers on disk and decoded in memory.
    func clear() {
        diskCache.removeAllCachedResponses()
        images.removeAllObjects()
    }

    func image(for url: URL, pixels: Int) async -> UIImage? {
        let sized = Self.resized(url, pixels: pixels)
        let key = sized.absoluteString as NSString
        if let cached = images.object(forKey: key) { return cached }

        guard let (data, _) = try? await session.data(from: sized),
              !Task.isCancelled,
              let image = Self.decode(data, maxPixels: pixels) else { return nil }
        images.setObject(image, forKey: key, cost: pixels * pixels * 4)
        return image
    }

    /// Fetches a cover's file only, into the disk cache; nothing is decoded or kept in memory (0.37.1).
    func prefetch(_ url: URL, pixels: Int) async {
        let sized = Self.resized(url, pixels: pixels)
        guard images.object(forKey: sized.absoluteString as NSString) == nil else { return }
        _ = try? await session.data(from: sized)
    }

    /// 0.18.0: a non-square size (artist photos). With the URL's `-p` flag the image server
    /// returns a centre crop at exactly this size (checked 20 Dec on a 12:5 artist photo).
    func image(for url: URL, width: Int, height: Int) async -> UIImage? {
        let string = url.absoluteString.replacing(/=w\d+-h\d+/, with: "=w\(width)-h\(height)")
        let sized = URL(string: string) ?? url
        let key = sized.absoluteString as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard let (data, _) = try? await session.data(from: sized),
              !Task.isCancelled,
              let image = Self.decode(data, maxPixels: max(width, height)) else { return nil }
        images.setObject(image, forKey: key, cost: width * height * 4)
        return image
    }

    /// YouTube image URLs carry their size, e.g. `=w120-h120-l90-rj`.
    private static func resized(_ url: URL, pixels: Int) -> URL {
        let string = url.absoluteString
        let replaced = string.replacing(/=w\d+-h\d+/, with: "=w\(pixels)-h\(pixels)")
        return URL(string: replaced) ?? url
    }

    private static func decode(_ data: Data, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

struct ArtworkView: View {
    let url: URL?
    let size: CGFloat

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 4))
        .task(id: url) {
            image = nil
            guard let url else { return }
            image = await ArtworkLoader.shared.image(for: url, pixels: Int((size * displayScale).rounded()))
        }
    }
}

/// 0.18.0: an image filling `width` x `height` (artist photos are cropped by the image server
/// to this size; others are scaled to fill and clipped).
struct WideArtwork: View {
    let url: URL?
    let width: CGFloat
    let height: CGFloat

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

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
            image = nil
            guard let url else { return }
            image = await ArtworkLoader.shared.image(for: url, width: Int((width * displayScale).rounded()),
                                                     height: Int((height * displayScale).rounded()))
        }
    }
}
