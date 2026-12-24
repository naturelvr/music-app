import UIKit

/// The blurred cover behind the whole screen (0.47.0; before, behind lyrics and queue only): small, blurred
/// once per song, and mirrored below the cover's lower edge. Made the same way as a moving cover's copies.
enum CoverSoftener {
    static func soften(_ image: UIImage, style: MovingCoverStyle) -> UIImage? {
        let size = MovingCoverMaker.size
        guard let full = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8,
                                      bytesPerRow: size.width * 4, space: space, bitmapInfo: info),
              let data = context.data else { return nil }
        // Cropped to fill, as the big cover is.
        let width = CGFloat(size.width), height = CGFloat(size.height)
        let scale = max(width / CGFloat(full.width), height / CGFloat(full.height))
        let drawn = CGSize(width: CGFloat(full.width) * scale, height: CGFloat(full.height) * scale)
        context.interpolationQuality = .high
        context.draw(full, in: CGRect(x: (width - drawn.width) / 2, y: (height - drawn.height) / 2,
                                      width: drawn.width, height: drawn.height))
        // `data` belongs to the context.
        let picture = withExtendedLifetime(context) {
            MovingFrames.shrunk(UnsafeRawBufferPointer(start: data, count: size.width * size.height * 4),
                                width: size.width, height: size.height, bytesPerRow: size.width * 4, to: size)
        }
        guard !picture.isEmpty else { return nil }
        let soft = MovingCoverMaker.levels(MovingCoverMaker.blurred(picture, style), style)
        let brightness = MovingFrames.mean(soft)
        let limit = LyricsValues.Backdrop.brightest
        let even = brightness > limit ? MovingFrames.levels(soft, scale: limit / brightness, lift: 0) : soft
        return MovingFrames.extended(MovingFrames.fourBytes(even), width: size.width, height: size.height, to: LyricsValues.Backdrop.rows)
            .flatMap { cgImage($0, width: size.width, height: LyricsValues.Backdrop.rows) }
            .map { UIImage(cgImage: $0) }
    }

    /// Four bytes a pixel, red first.
    static func cgImage(_ pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
