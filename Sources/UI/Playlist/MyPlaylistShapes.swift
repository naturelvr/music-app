import SwiftUI

/// Icons of my playlists' pages, drawn from the boards' SVG (all in a 24 x 24 grid unless noted),
/// so strokes are exact and no asset carries a colour.
enum MyPlaylistShapes {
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
}

/// Draws in a 24 x 24 grid scaled to `rect`.
private func grid(_ rect: CGRect, _ draw: (inout Path, (CGFloat, CGFloat) -> CGPoint) -> Void) -> Path {
    let s = rect.width / 24
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
    var p = Path()
    draw(&p, pt)
    return p
}

/// Apple's circled plus on a song that can be added (0.40.0).
struct AddSongIcon: View {
    private typealias R = MyPlaylistValues.Row

    var body: some View {
        SymbolIcon(name: AppSymbol.addSong, width: R.plusWidth)
            .foregroundStyle(MyPlaylistValues.Colours.ring)
            .frame(width: R.plusSize, height: R.plusSize)
    }
}
