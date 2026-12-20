import Foundation

/// UI strings of the artist, Releases, About and album pages (0.18.0), English as in the demo;
/// Macedonian in `Resources/Localizable.xcstrings`.
enum ArtistStrings {
    static func monthlyListeners(_ count: String) -> String {
        String(localized: "artist.monthlyListeners", defaultValue: "\(count) monthly listeners")
    }
    static let monthlyListenersLabel = String(localized: "artist.monthlyListenersLabel", defaultValue: "monthly listeners")
    static let follow = String(localized: "artist.follow", defaultValue: "Follow")
    static let following = String(localized: "artist.following", defaultValue: "Following")
    static func followed(_ name: String) -> String {
        String(localized: "artist.followed", defaultValue: "Following \(name): added to your Library")
    }
    static let removedFromLibrary = String(localized: "artist.removed", defaultValue: "Removed from your Library")
    static let addedToLibrary = String(localized: "artist.added", defaultValue: "Added to your Library")
    static let addToLibrary = String(localized: "artist.addToLibrary", defaultValue: "Add to your Library")
    static func shuffling(_ name: String) -> String {
        String(localized: "artist.shuffling", defaultValue: "Shuffling \(name)")
    }

    static let youLiked = String(localized: "artist.youLiked", defaultValue: "You liked")
    static func likedCount(_ count: Int, _ name: String) -> String {
        count == 1
            ? String(localized: "artist.likedOne", defaultValue: "1 song · \(name)")
            : String(localized: "artist.likedMany", defaultValue: "\(count) songs · \(name)")
    }
    static let likedSongs = String(localized: "artist.likedSongs", defaultValue: "Liked songs")

    static let popular = String(localized: "artist.popular", defaultValue: "Popular")
    static let showMore = String(localized: "artist.showMore", defaultValue: "Show more")
    static let showLess = String(localized: "artist.showLess", defaultValue: "Show less")
    static let popularReleases = String(localized: "artist.popularReleases", defaultValue: "Popular releases")
    static let latestRelease = String(localized: "artist.latestRelease", defaultValue: "Latest release")
    static let showAll = String(localized: "artist.showAll", defaultValue: "Show all")
    static let seeDiscography = String(localized: "artist.seeDiscography", defaultValue: "See discography")
    static let featuredOn = String(localized: "artist.featuredOn", defaultValue: "Featured on")
    static func playlistsBy(_ name: String) -> String {
        String(localized: "artist.playlistsBy", defaultValue: "Playlists by \(name)")
    }
    static let fansAlsoLike = String(localized: "artist.fansAlsoLike", defaultValue: "Fans also like")
    static let artist = String(localized: "artist.kindArtist", defaultValue: "Artist")
    static let about = String(localized: "artist.about", defaultValue: "About")

    static let releases = String(localized: "artist.releases", defaultValue: "Releases")
    static let albums = String(localized: "artist.albums", defaultValue: "Albums")
    static let singlesAndEPs = String(localized: "artist.singlesAndEPs", defaultValue: "Singles and EPs")

    static let kindAlbum = String(localized: "artist.kindAlbum", defaultValue: "Album")
    static let kindSingle = String(localized: "artist.kindSingle", defaultValue: "Single")
    static let kindEP = String(localized: "artist.kindEP", defaultValue: "EP")
    static func kind(_ kind: ReleaseKind) -> String {
        switch kind {
        case .album: kindAlbum
        case .single: kindSingle
        case .ep: kindEP
        }
    }
    /// "Album · 2022" (or the kind alone without a year).
    static func kindYear(_ kind: ReleaseKind, _ year: Int?) -> String {
        guard let year else { return Self.kind(kind) }
        return Self.kind(kind) + " · " + String(year)
    }

    /// 0.19.0 pages: "Album • 2022" (the demo's dot).
    static func kindYearDot(_ kind: ReleaseKind, _ year: Int?) -> String {
        guard let year else { return Self.kind(kind) }
        return Self.kind(kind) + " • " + String(year)
    }

    /// "1 song" / "28 songs".
    static func songCount(_ count: Int) -> String {
        count == 1
            ? String(localized: "artist.oneSong", defaultValue: "1 song")
            : String(localized: "artist.songs", defaultValue: "\(count) songs")
    }

    /// 0.19.0 pages' footer: "10 songs • 37 min".
    static func songsAndLengthDot(_ count: Int, seconds: Int) -> String {
        guard seconds > 0 else { return songCount(count) }
        return songCount(count) + " • " + MyPlaylistStrings.duration(seconds: seconds)
    }

    static func songsAndLength(_ count: Int, seconds: Int) -> String {
        let songs = count == 1
            ? String(localized: "artist.oneSong", defaultValue: "1 song")
            : String(localized: "artist.songs", defaultValue: "\(count) songs")
        guard seconds > 0 else { return songs }
        return songs + " · " + MyPlaylistStrings.duration(seconds: seconds)
    }

    static let loadFailed = String(localized: "artist.loadFailed", defaultValue: "Couldn't load this page.")
    static let offline = String(localized: "artist.offline", defaultValue: "No internet connection.")
    static let tryAgain = String(localized: "artist.tryAgain", defaultValue: "Try again")
    static let noAlbum = String(localized: "artist.noAlbum", defaultValue: "This song has no album on YouTube Music.")
    static let noArtist = String(localized: "artist.noArtist", defaultValue: "This song has no artist page on YouTube Music.")

    static let goToAlbum = String(localized: "songMenu.goToAlbum", defaultValue: "Go to album")
    static let goToArtist = String(localized: "songMenu.goToArtist", defaultValue: "Go to artist")
}
