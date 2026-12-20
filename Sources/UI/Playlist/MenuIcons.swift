import SwiftUI

/// Line icons of the song menu and the Now Playing "..." popover (boards SongMenu,
/// NowPlayingMenu), drawn in a 24 grid; stroke them with round caps and joins.
enum MenuIcon {
    case share, addToPlaylist, exclude, remove, addToQueue, goToQueue, radio
    /// 0.18.0: Go to album (a record) and Go to artist (a person).
    case album, artist

    var shape: MenuIconShape { MenuIconShape(icon: self) }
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
        case .radio:
            // Dot r 2 and two pairs of arcs (through (7.8, 7.8)-(7.8, 16.2) and (5, 5)-(5, 19)).
            circle(2)
            arc(5.94, 225, 135); arc(5.94, -45, 45)
            arc(9.9, 225, 135); arc(9.9, -45, 45)
        }
        return p
    }
}
