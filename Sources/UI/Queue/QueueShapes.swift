import SwiftUI
import UIKit

// Small drawings from the queue boards that have no icon in design/icons (drawn as shapes, the
// same way as the repeat "1"). Each is drawn in its board's grid and scaled to the frame.

/// Drag handle: three lines across a 14 x 14 box at y 2, 7 and 12.
struct DragHandleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.height / 14
        var p = Path()
        for y in [2.0, 7.0, 12.0] {
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + y * s))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + y * s))
        }
        return p
    }
}

/// Stopwatch (Timer button), 24 grid: circle (12, 13.5) r 8, hand to (12, 9.5), crown.
struct StopwatchShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var p = Path()
        p.addEllipse(in: CGRect(x: rect.minX + 4 * s, y: rect.minY + 5.5 * s, width: 16 * s, height: 16 * s))
        p.move(to: pt(12, 13.5)); p.addLine(to: pt(12, 9.5))
        p.move(to: pt(9.5, 2.5)); p.addLine(to: pt(14.5, 2.5))
        p.move(to: pt(12, 2.5)); p.addLine(to: pt(12, 5.5))
        return p
    }
}

/// A check mark as a polyline in a 24 grid (selection: 4 12.5, 10 18.5, 20 6.5; sleep timer: 3 13, 9 19, 21 6).
struct CheckShape: Shape {
    var points: [CGPoint]

    static let selection = CheckShape(points: [CGPoint(x: 4, y: 12.5), CGPoint(x: 10, y: 18.5), CGPoint(x: 20, y: 6.5)])
    static let sleepTimer = CheckShape(points: [CGPoint(x: 3, y: 13), CGPoint(x: 9, y: 19), CGPoint(x: 21, y: 6)])

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        p.addLines(points.map { CGPoint(x: rect.minX + $0.x * s, y: rect.minY + $0.y * s) })
        return p
    }
}

/// X in an 18 grid: (2, 2)-(16, 16) and (16, 2)-(2, 16).
struct CrossShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 18
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var p = Path()
        p.move(to: pt(2, 2)); p.addLine(to: pt(16, 16))
        p.move(to: pt(16, 2)); p.addLine(to: pt(2, 16))
        return p
    }
}

/// Video badge frame, 24 grid: rect (3, 4, 18 x 16) radius 2.5 (stroked 2.2).
struct VideoFrameShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        return Path(roundedRect: CGRect(x: rect.minX + 3 * s, y: rect.minY + 4 * s, width: 18 * s, height: 16 * s),
                    cornerRadius: 2.5 * s)
    }
}

/// Video badge triangle, 24 grid: 10 9, 16 12, 10 15 (filled).
struct VideoPlayShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        p.addLines([CGPoint(x: 10, y: 9), CGPoint(x: 16, y: 12), CGPoint(x: 10, y: 15)]
            .map { CGPoint(x: rect.minX + $0.x * s, y: rect.minY + $0.y * s) })
        p.closeSubpath()
        return p
    }
}

/// Subtitle of a queue row: E badge, "Video •" for music videos, then the artist.
struct QueueSubtitle: View {
    let song: Song?
    let fallback: String

    var body: some View {
        typealias B = SearchValues.ExplicitBadge
        typealias R = QueueValues.Rows // 0.14.1: badge 11.2, letter and corner scaled
        let ink = HomeValues.Colours.textMain.opacity(R.subtitleOpacity)
        return HStack(spacing: 0) {
            if song?.isExplicit == true {
                Text(SearchStrings.explicitLetter)
                    .font(.system(size: R.badgeLetterSize, weight: B.letterWeight))
                    .foregroundStyle(HomeValues.Colours.screenBase)
                    .frame(width: R.badgeSize, height: R.badgeSize)
                    .background(ink, in: .rect(cornerRadius: R.badgeRadius))
                    .offset(y: -B.raise)
                    .padding(.trailing, B.marginRight)
                    .accessibilityLabel(SearchStrings.explicitLabel)
            }
            if song?.isVideo == true {
                ZStack {
                    VideoFrameShape().stroke(ink, lineWidth: 2.2 * R.videoIconSize / 24)
                    VideoPlayShape().fill(ink)
                }
                .frame(width: R.videoIconSize, height: R.videoIconSize)
                .padding(.trailing, R.videoIconGap)
                .accessibilityHidden(true)
                Text(QueueStrings.video)
                Text("•").padding(.horizontal, R.dotSpacing).accessibilityHidden(true)
            }
            Text(song?.artist ?? fallback)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.system(size: R.subtitleSize))
        .foregroundStyle(ink)
        .lineLimit(1)
    }
}

/// Text placement after the 0.14.1 size change.
enum QueueText {
    /// SwiftUI centres a line in its frame; a smaller font in the same frame would move its cap top
    /// down. This shift (add to the y offset) puts the cap top back where it was at `old` size, so the
    /// board positions (title, subtitle and label tops) do not move.
    static func capShift(old: CGFloat, new: CGFloat, frame: CGFloat, weight: UIFont.Weight = .regular) -> CGFloat {
        func capTop(_ size: CGFloat) -> CGFloat {
            let font = UIFont.systemFont(ofSize: size, weight: weight)
            return (frame - font.lineHeight) / 2 + font.ascender - font.capHeight
        }
        return capTop(old) - capTop(new)
    }

    typealias R = QueueValues.Rows
    typealias Hd = QueueValues.Header
    static let title = capShift(old: Hd.titleSizeOld, new: Hd.titleSize, frame: Hd.titleLineHeight, weight: .bold)
    static let playing = capShift(old: Hd.playingSizeOld, new: Hd.playingSize, frame: Hd.playingLineHeight)
    static let label = capShift(old: QueueValues.List.labelSizeOld, new: QueueValues.List.labelSize,
                                frame: QueueValues.List.labelLineHeight)
    static let rowTitle = capShift(old: R.titleSizeOld, new: R.titleSize, frame: R.titleLineHeight)
    static let rowSubtitle = capShift(old: R.subtitleSizeOld, new: R.subtitleSize, frame: R.subtitleLineHeight)
    /// Bottom button labels: line-box top so the cap top lands at `labelCapTop`, with the label's
    /// frame exactly one line high (font line height).
    static let buttonLabelFrame: CGFloat = UIFont.systemFont(ofSize: QueueValues.Buttons.labelSize).lineHeight
    static let buttonLabelTop: CGFloat = {
        let font = UIFont.systemFont(ofSize: QueueValues.Buttons.labelSize)
        return QueueValues.Buttons.labelCapTop - (font.ascender - font.capHeight)
    }()
}
