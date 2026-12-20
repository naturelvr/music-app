import SwiftUI

/// Line icons of the song menu and the Now Playing "..." popover (boards SongMenu,
/// NowPlayingMenu), drawn in a 24 grid; stroke them with round caps and joins.
enum MenuIcon {
    case share, addToPlaylist, exclude, remove, addToQueue, goToQueue, radio
    /// 0.18.0: Go to album (a record) and Go to artist (a person).
    case album, artist
    /// 0.20.0: page menus (demo EditMenusDemo).
    case sort, download, edit, pencil, coverArt, video, hide, globe, trash, follow, following

    var shape: MenuIconShape { MenuIconShape(icon: self) }
}

/// A menu row's icon: a line icon, the accent "saved" check, or the Liked Songs tile.
enum MenuGlyph: Equatable {
    case line(MenuIcon)
    case saved
    case liked
}

struct MenuGlyphView: View {
    let glyph: MenuGlyph
    var size: CGFloat = 24
    var stroke: CGFloat = 1.8

    var body: some View {
        switch glyph {
        case let .line(icon):
            icon.shape
                .stroke(Color.white.opacity(0.96), style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
        case .saved:
            AccentCheckCircle(size: size, radius: 10.5, stroke: 2)
        case .liked:
            ZStack {
                RoundedRectangle(cornerRadius: 3 * size / 24)
                    .fill(LinearGradient(stops: LibraryValues.Cover.likedStops, startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                    .frame(width: 22 * size / 24, height: 22 * size / 24)
                Image(LibraryValues.Icon.heart)
                    .renderingMode(.template)
                    .resizable()
                    .foregroundStyle(.white)
                    .frame(width: 10 * size / 24, height: 10 * size / 24)
            }
            .frame(width: size, height: size)
        }
    }
}

struct MenuIconShape: Shape {
    let icon: MenuIcon

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var p = Path()
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            p.move(to: pt(x1, y1)); p.addLine(to: pt(x2, y2))
        }
        func circle(_ r: CGFloat) {
            p.addEllipse(in: CGRect(x: rect.minX + (12 - r) * s, y: rect.minY + (12 - r) * s,
                                    width: 2 * r * s, height: 2 * r * s))
        }
        /// Arc around (12, 12) from `from` to `to` degrees (y down, 0 = right), in small steps.
        func arc(_ r: CGFloat, _ from: Double, _ to: Double) {
            let steps = 24
            for i in 0...steps {
                let a = (from + (to - from) * Double(i) / Double(steps)) * .pi / 180
                let point = pt(12 + r * CGFloat(cos(a)), 12 + r * CGFloat(sin(a)))
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
        }
        switch icon {
        case .share:
            // M12 15V3 M8 7l4-4 4 4 M5 11v9h14v-9
            line(12, 15, 12, 3)
            p.move(to: pt(8, 7)); p.addLine(to: pt(12, 3)); p.addLine(to: pt(16, 7))
            p.move(to: pt(5, 11)); p.addLine(to: pt(5, 20)); p.addLine(to: pt(19, 20)); p.addLine(to: pt(19, 11))
        case .addToPlaylist:
            circle(9.5); line(12, 7.5, 12, 16.5); line(7.5, 12, 16.5, 12)
        case .exclude:
            circle(9.5); line(8.5, 8.5, 15.5, 15.5); line(15.5, 8.5, 8.5, 15.5)
        case .remove:
            circle(9.5); line(7.5, 12, 16.5, 12)
        case .addToQueue:
            // M3 6h10 M3 12h18 M3 18h18 M17 3v6 M14 6h6
            line(3, 6, 13, 6); line(3, 12, 21, 12); line(3, 18, 21, 18); line(17, 3, 17, 9); line(14, 6, 20, 6)
        case .goToQueue:
            line(4, 6, 20, 6); line(4, 12, 20, 12); line(4, 18, 20, 18)
        case .album:
            circle(9.5); circle(3)
            p.addEllipse(in: CGRect(x: rect.minX + 11.4 * s, y: rect.minY + 11.4 * s, width: 1.2 * s, height: 1.2 * s))
        case .artist:
            p.addEllipse(in: CGRect(x: rect.minX + 8 * s, y: rect.minY + 3.5 * s, width: 8 * s, height: 8 * s))
            p.move(to: pt(4.5, 20.5))
            p.addCurve(to: pt(19.5, 20.5), control1: pt(5.5, 13.5), control2: pt(18.5, 13.5))
        case .sort:
            // M7 20V4 M3.5 7.5 7 4l3.5 3.5 M17 4v16 M13.5 16.5 17 20l3.5-3.5
            line(7, 20, 7, 4); p.move(to: pt(3.5, 7.5)); p.addLine(to: pt(7, 4)); p.addLine(to: pt(10.5, 7.5))
            line(17, 4, 17, 20); p.move(to: pt(13.5, 16.5)); p.addLine(to: pt(17, 20)); p.addLine(to: pt(20.5, 16.5))
        case .download:
            circle(9.5); line(12, 7, 12, 16.5)
            p.move(to: pt(8, 12.5)); p.addLine(to: pt(12, 16.5)); p.addLine(to: pt(16, 12.5))
        case .edit:
            line(4, 7, 20, 7); line(4, 12, 20, 12); line(4, 17, 20, 17)
        case .pencil:
            // M4 20l1-4.5L16 4.5a2.1 2.1 0 0 1 3 3L8 18.5z
            p.move(to: pt(4, 20)); p.addLine(to: pt(5, 15.5)); p.addLine(to: pt(16, 4.5))
            p.addQuadCurve(to: pt(19, 7.5), control: pt(19.6, 3.9)); p.addLine(to: pt(8, 18.5)); p.closeSubpath()
        case .coverArt:
            p.addRoundedRect(in: CGRect(x: rect.minX + 3.5 * s, y: rect.minY + 3.5 * s, width: 17 * s, height: 17 * s),
                             cornerSize: CGSize(width: 2 * s, height: 2 * s))
            line(8, 16, 16.5, 7.5); line(14, 6.5, 15, 7.5)
            p.move(to: pt(7, 9.5)); p.addLine(to: pt(7.8, 7.7)); p.addLine(to: pt(9.6, 7)); p.addLine(to: pt(7.8, 6.2))
            p.addLine(to: pt(7, 4.5))
        case .video:
            p.addRoundedRect(in: CGRect(x: rect.minX + 3 * s, y: rect.minY + 5 * s, width: 18 * s, height: 14 * s),
                             cornerSize: CGSize(width: 2 * s, height: 2 * s))
            p.move(to: pt(10, 9.5)); p.addLine(to: pt(10, 14.5)); p.addLine(to: pt(14.5, 12)); p.closeSubpath()
        case .hide:
            line(5, 5, 19, 19); line(19, 5, 5, 19)
        case .globe:
            circle(9.5); line(2.5, 12, 21.5, 12)
            p.move(to: pt(12, 2.5)); p.addCurve(to: pt(12, 21.5), control1: pt(17.2, 7.5), control2: pt(17.2, 16.5))
            p.move(to: pt(12, 2.5)); p.addCurve(to: pt(12, 21.5), control1: pt(6.8, 7.5), control2: pt(6.8, 16.5))
        case .trash:
            line(4, 6.5, 20, 6.5)
            p.move(to: pt(9.5, 6.5)); p.addLine(to: pt(9.5, 4)); p.addLine(to: pt(14.5, 4)); p.addLine(to: pt(14.5, 6.5))
            p.move(to: pt(6, 6.5)); p.addLine(to: pt(7, 20.5)); p.addLine(to: pt(17, 20.5)); p.addLine(to: pt(18, 6.5))
        case .follow, .following:
            p.addEllipse(in: CGRect(x: rect.minX + 7 * s, y: rect.minY + 4 * s, width: 8 * s, height: 8 * s))
            p.move(to: pt(4, 20)); p.addCurve(to: pt(18, 20), control1: pt(4.8, 16.5), control2: pt(17.2, 16.5))
            if icon == .follow {
                line(4, 3, 4, 8); line(1.5, 5.5, 6.5, 5.5)
            } else {
                p.move(to: pt(16, 5.5)); p.addLine(to: pt(18, 7.5)); p.addLine(to: pt(22, 3.5))
            }
        case .radio:
            // Dot r 2 and two pairs of arcs (through (7.8, 7.8)-(7.8, 16.2) and (5, 5)-(5, 19)).
            circle(2)
            arc(5.94, 225, 135); arc(5.94, -45, 45)
            arc(9.9, 225, 135); arc(9.9, -45, 45)
        }
        return p
    }
}
