import SwiftUI

/// Icons of my playlists' pages, drawn from the boards' SVG (all in a 24 x 24 grid unless noted),
/// so strokes are exact and no asset carries a colour.
enum MyPlaylistShapes {
    /// Back: polyline 5,9 12,16 19,9 turned 90 degrees (pointing left) -> 15,5 8,12 15,19.
    struct Back: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(15, 5)); p.addLine(to: pt(8, 12)); p.addLine(to: pt(15, 19))
            }
        }
    }

    /// PlaylistEmpty shuffle (stroke 2).
    struct Shuffle: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(3, 7)); p.addLine(to: pt(6.5, 7))
                p.addCurve(to: pt(10.8, 9.6), control1: pt(8.5, 7), control2: pt(9.7, 8))
                p.addLine(to: pt(13.2, 13.4))
                p.addCurve(to: pt(17.5, 16), control1: pt(14.3, 15), control2: pt(15.5, 16))
                p.addLine(to: pt(21, 16))
                p.move(to: pt(3, 17)); p.addLine(to: pt(6.5, 17))
                p.addCurve(to: pt(10.8, 14.4), control1: pt(8.5, 17), control2: pt(9.7, 16))
                p.move(to: pt(13.2, 8.6))
                p.addCurve(to: pt(17.5, 7), control1: pt(14.3, 7.6), control2: pt(15.5, 7))
                p.addLine(to: pt(21, 7))
                p.move(to: pt(18.5, 4.5)); p.addLine(to: pt(21, 7)); p.addLine(to: pt(18.5, 9.5))
                p.move(to: pt(18.5, 14.5)); p.addLine(to: pt(21, 17)); p.addLine(to: pt(18.5, 19.5))
            }
        }
    }

    /// PlaylistEmpty play triangle: polygon 6,4.2 19.5,12 6,19.8 (filled and stroked).
    struct PlayTriangle: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(6, 4.2)); p.addLine(to: pt(19.5, 12)); p.addLine(to: pt(6, 19.8)); p.closeSubpath()
            }
        }
    }

    /// PlaylistEmpty download: M12 4.5v12 M7 11.5l5 5 5-5.
    struct DownloadPlain: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(12, 4.5)); p.addLine(to: pt(12, 16.5))
                p.move(to: pt(7, 11.5)); p.addLine(to: pt(12, 16.5)); p.addLine(to: pt(17, 11.5))
            }
        }
    }

    /// PlaylistChill download: line 12,4-12,19; head 6,13 -> 12,19 -> 18,13.
    struct DownloadArrow: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(12, 4)); p.addLine(to: pt(12, 19))
                p.move(to: pt(6, 13)); p.addLine(to: pt(12, 19)); p.addLine(to: pt(18, 13))
            }
        }
    }

    /// "+ Add to this playlist" plus, 14 grid: M7 1.5v11 M1.5 7h11.
    struct SmallPlus: Shape {
        func path(in rect: CGRect) -> Path {
            let s = rect.width / 14
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
            var p = Path()
            p.move(to: pt(7, 1.5)); p.addLine(to: pt(7, 12.5))
            p.move(to: pt(1.5, 7)); p.addLine(to: pt(12.5, 7))
            return p
        }
    }

    /// Circled "+" of the recommendation rows, 22 grid: circle r 9.9 at 11,11; arms 6.5...15.5.
    struct CircledPlus: Shape {
        func path(in rect: CGRect) -> Path {
            typealias R = MyPlaylistValues.Row
            let s = rect.width / R.plusGrid
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
            var p = Path()
            p.addEllipse(in: CGRect(x: rect.minX + (11 - R.plusRingRadius) * s, y: rect.minY + (11 - R.plusRingRadius) * s,
                                    width: R.plusRingRadius * 2 * s, height: R.plusRingRadius * 2 * s))
            p.move(to: pt(11, R.plusArmFrom)); p.addLine(to: pt(11, R.plusArmTo))
            p.move(to: pt(R.plusArmFrom, 11)); p.addLine(to: pt(R.plusArmTo, 11))
            return p
        }
    }

    // Chip icons (PlaylistChill).

    struct ChipAdd: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(12, 3)); p.addLine(to: pt(12, 21))
                p.move(to: pt(3, 12)); p.addLine(to: pt(21, 12))
            }
        }
    }

    /// Video frame (stroked); its triangle is `ChipVideoPlay` (filled).
    struct ChipVideo: Shape {
        func path(in rect: CGRect) -> Path {
            let s = rect.width / 24
            return Path(roundedRect: CGRect(x: rect.minX + 3 * s, y: rect.minY + 4 * s, width: 18 * s, height: 16 * s),
                        cornerRadius: 2.5 * s)
        }
    }

    struct ChipVideoPlay: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(10, 9)); p.addLine(to: pt(10, 15)); p.addLine(to: pt(15, 12)); p.closeSubpath()
            }
        }
    }

    struct ChipEdit: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                for y in [6.0, 12.0, 18.0] { p.move(to: pt(3, y)); p.addLine(to: pt(21, y)) }
            }
        }
    }

    struct ChipSort: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(7, 8)); p.addLine(to: pt(12, 3)); p.addLine(to: pt(17, 8))
                p.move(to: pt(7, 16)); p.addLine(to: pt(12, 21)); p.addLine(to: pt(17, 16))
                p.move(to: pt(4, 12)); p.addLine(to: pt(20, 12))
            }
        }
    }

    /// Pencil: M4 20l1-4L17 4l3 3L8 19z.
    struct ChipDetails: Shape {
        func path(in rect: CGRect) -> Path {
            grid(rect) { p, pt in
                p.move(to: pt(4, 20)); p.addLine(to: pt(5, 16)); p.addLine(to: pt(17, 4))
                p.addLine(to: pt(20, 7)); p.addLine(to: pt(8, 19)); p.closeSubpath()
            }
        }
    }

    /// "...": three dots of radius 1.7 at x 2, 8.15, 14.3 in a 16.3 x 4 box.
    struct Dots: Shape {
        func path(in rect: CGRect) -> Path {
            typealias G = MyPlaylistValues.Glass
            let s = rect.width / G.dotsWidth
            var p = Path()
            for x in G.dotCentres {
                p.addEllipse(in: CGRect(x: rect.minX + (x - G.dotRadius) * s, y: rect.minY + (2 - G.dotRadius) * s,
                                        width: G.dotRadius * 2 * s, height: G.dotRadius * 2 * s))
            }
            return p
        }
    }
}

/// Draws in a 24 x 24 grid scaled to `rect`.
private func grid(_ rect: CGRect, _ draw: (inout Path, (CGFloat, CGFloat) -> CGPoint) -> Void) -> Path {
    let s = rect.width / 24
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
    var p = Path()
    draw(&p, pt)
    return p
}
