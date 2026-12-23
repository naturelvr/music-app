import SwiftUI

/// Drawings of my playlists' pages from the boards' SVG, so strokes are exact and no asset
/// carries a colour.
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
