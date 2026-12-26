import SwiftUI
import UIKit

/// Apple's own icons (SF Symbols) that Vela uses in fixed sizes (0.35.0). Every name here is
/// checked on the Mac runner (`scripts/check-symbols.swift`): a wrong one would show nothing.
enum AppSymbol {
    static let previous = "backward.fill"
    static let play = "play.fill"
    static let pause = "pause.fill"
    static let next = "forward.fill"
    static let lyrics = "quote.bubble"
    static let device = "airplayaudio"
    static let queue = "list.bullet"
    static let shuffle = "shuffle"
    static let repeating = "repeat"
    static let repeatOne = "repeat.1"
    static let autoplay = "infinity"
    static let sleepTimer = "timer"
    static let star = "star"
    static let starFilled = "star.fill"
    static let more = "ellipsis"
    // On the pages (0.40.0).
    static let back = "chevron.left"
    static let open = "chevron.right"
    static let search = "magnifyingglass"
    static let close = "xmark"
    static let plus = "plus"
    static let addSong = "plus.circle"
    // One by one (0.41.0).
    static let minus = "minus"
    static let camera = "camera.fill"
    static let options = "line.3.horizontal.decrease"
    static let check = "checkmark"
    static let saved = "checkmark.circle.fill"
    static let clear = "xmark.circle.fill"
    static let edit = "pencil"
    static let details = "info.circle"
    static let removeSaved = "minus.circle"
    static let brush = "paintbrush.fill"
    static let disk = "internaldrive.fill"
    // Import music (0.49.0).
    static let incoming = "square.and.arrow.down"
    static let note = "music.note"
    static let calendar = "calendar"
    // The own profile and the first start (0.53.0).
    static let person = "person.fill"
    static let backup = "clock.arrow.circlepath"
    // The account (0.54.0).
    static let show = "eye"
    static let hide = "eye.slash"
    // The devices (0.59.0).
    static let phone = "iphone"
    static let laptop = "laptopcomputer"
}

/// A system icon whose DRAWN part is exactly `width` wide and sits in the middle of the view
/// (a symbol's own box has uneven empty space around the drawing).
struct SymbolIcon: View {
    let name: String
    let width: CGFloat
    var weight: UIImage.SymbolWeight = .medium

    var body: some View {
        Image(uiImage: SymbolDrawing.image(name, width: width, weight: weight))
            .renderingMode(.template)
            .accessibilityHidden(true)
    }
}

/// Draws a symbol cropped to its ink, once per name, width and weight.
@MainActor
private enum SymbolDrawing {
    private struct Key: Hashable {
        let name: String
        let width: CGFloat
        let weight: Int
    }

    private static var images: [Key: UIImage] = [:]
    private static let measureSize: CGFloat = 100
    private static let padding: CGFloat = 1

    static func image(_ name: String, width: CGFloat, weight: UIImage.SymbolWeight) -> UIImage {
        let key = Key(name: name, width: width, weight: weight.rawValue)
        if let known = images[key] { return known }
        let drawn = draw(name, width: width, weight: weight) ?? UIImage()
        images[key] = drawn
        return drawn
    }

    private static func draw(_ name: String, width: CGFloat, weight: UIImage.SymbolWeight) -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: measureSize, weight: weight)
        guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?
            .withTintColor(.black, renderingMode: .alwaysOriginal),
              let ink = inkBounds(symbol), ink.width > 0 else { return nil }
        let k = width / ink.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let size = CGSize(width: width + 2 * padding, height: ink.height * k + 2 * padding)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            symbol.draw(in: CGRect(x: padding - ink.minX * k, y: padding - ink.minY * k,
                                   width: symbol.size.width * k, height: symbol.size.height * k))
        }
    }

    /// The drawn part of the symbol, in its own points.
    private static func inkBounds(_ symbol: UIImage) -> CGRect? {
        let scale: CGFloat = 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let rendered = UIGraphicsImageRenderer(size: symbol.size, format: format).image { _ in symbol.draw(at: .zero) }
        guard let image = rendered.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where data[(y * w + x) * 4 + 3] > 127 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= minX else { return nil }
        return CGRect(x: CGFloat(minX) / scale, y: CGFloat(minY) / scale,
                      width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
    }
}

/// Apple's play triangle in the place of the old drawing: same box, same drawn width.
struct PlayGlyph: View {
    let box: CGFloat

    var body: some View {
        SymbolIcon(name: AppSymbol.play, width: box * 0.66)
            .frame(width: box, height: box)
    }
}

/// The like star (0.35.0): outline, or filled when liked. Pops when it changes.
struct LikeStar: View {
    let liked: Bool
    let width: CGFloat
    let colour: Color
    let likedColour: Color

    var body: some View {
        ZStack {
            SymbolIcon(name: AppSymbol.star, width: width)
                .foregroundStyle(colour)
                .swapped(in: !liked)
            SymbolIcon(name: AppSymbol.starFilled, width: width)
                .foregroundStyle(likedColour)
                .swapped(in: liked)
        }
    }
}

extension View {
    /// Two icons in one place (play / pause, star / filled star), as in Apple Music: the old one
    /// shrinks and fades fast, the new one springs up.
    func swapped(in shown: Bool) -> some View {
        modifier(IconSwap(shown: shown))
    }
}

private struct IconSwap: ViewModifier {
    let shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = NowPlayingValues.Motion

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduceMotion ? 1 : M.swapScale)
            .opacity(shown ? 1 : 0)
            .animation(shown && !reduceMotion ? .spring(response: M.swapResponse, dampingFraction: M.swapDamping)
                                              : .easeOut(duration: M.swapOut), value: shown)
    }
}
