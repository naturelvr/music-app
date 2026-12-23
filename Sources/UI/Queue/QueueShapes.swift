import SwiftUI
import UIKit

// Small drawings from the queue boards that have no icon in design/icons (drawn as shapes, the
// same way as the repeat "1"). Each is drawn in its board's grid and scaled to the frame.

/// Drag handle: three lines across the box, the stroke inside it.
struct DragHandleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let inset = QueueValues.Rows.handleStroke / 2
        var p = Path()
        for y in [rect.minY + inset, rect.midY, rect.maxY - inset] {
            p.move(to: CGPoint(x: rect.minX + inset, y: y))
            p.addLine(to: CGPoint(x: rect.maxX - inset, y: y))
        }
        return p
    }
}

/// Crossfade (0.38.0): the old song's line falls, the new one's rises over it.
struct CrossfadeIcon: View {
    private typealias B = QueueValues.Buttons

    var body: some View {
        let style = StrokeStyle(lineWidth: B.crossfadeStroke, lineCap: .round, lineJoin: .round)
        ZStack {
            CrossfadeLine(rises: false).stroke(style: style).opacity(B.crossfadeFalling)
            CrossfadeLine(rises: true).stroke(style: style)
        }
        .frame(width: B.crossfadeWidth, height: B.crossfadeHeight)
        .accessibilityHidden(true)
    }
}

/// One of the two lines, in the drawing's 19.6 x 14.6 box.
private struct CrossfadeLine: Shape {
    let rises: Bool

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 19.6
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + (rises ? 14.6 - y : y) * s)
        }
        var p = Path()
        p.move(to: pt(1.03, 1.03))
        p.addLine(to: pt(2.5, 1.03))
        p.addCurve(to: pt(17.1, 13.57), control1: pt(7.7, 1.03), control2: pt(11.9, 13.57))
        p.addLine(to: pt(18.57, 13.57))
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
    /// The player's highlight colour.
    let colour: Color

    var body: some View {
        typealias B = SearchValues.ExplicitBadge
        typealias R = QueueValues.Rows
        let ink = colour.opacity(R.artistOpacity)
        return HStack(spacing: 0) {
            if song?.isExplicit == true {
                Text(SearchStrings.explicitLetter)
                    .font(.system(size: B.letterSize, weight: B.letterWeight))
                    .foregroundStyle(HomeValues.Colours.screenBase)
                    .frame(width: B.size, height: B.size)
                    .background(ink, in: .rect(cornerRadius: B.radius))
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
            Text(song?.artist ?? "")
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.system(size: R.artistSize))
        .foregroundStyle(ink)
        .lineLimit(1)
    }
}
