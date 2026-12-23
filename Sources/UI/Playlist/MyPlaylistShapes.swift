import SwiftUI

/// Apple's circled plus on a song that can be added (0.40.0).
struct AddSongIcon: View {
    private typealias R = MyPlaylistValues.Row

    var body: some View {
        SymbolIcon(name: AppSymbol.addSong, width: R.plusWidth)
            .foregroundStyle(MyPlaylistValues.Colours.ring)
            .frame(width: R.plusSize, height: R.plusSize)
    }
}
