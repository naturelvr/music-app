import SwiftUI

/// The page of a mix (0.45.0, mockup 3 "The page of a mix"): the YouTube playlist's page. It shows the
/// mix it was opened with, also when Home gets new ones meanwhile. "+" makes a playlist of it.
struct MixScreen: View {
    let mix: Mix
    let services: PageServices

    var body: some View {
        CollectionPage(
            title: mix.artist, line2: MixStrings.pageLine(mix), meta: meta, artworkURL: mix.covers.first, covers: mix.covers,
            songs: mix.songs, isPlaylist: true, isSaved: services.mixes.isKept(mix), savedLabel: MixStrings.kept,
            context: MixStrings.name(mix), services: services,
            onToggleSave: { services.keep(mix) },
            menu: PageMenu(subject: .mix(mix), services: services))
    }

    /// "30 songs • 1h 58m • New every day".
    private var meta: String {
        let seconds = ArtistLogic.totalSeconds(mix.songs.map(\.duration))
        return ArtistStrings.songsAndLengthDot(mix.songs.count, seconds: seconds) + " • " + MixStrings.newEveryDay
    }
}
