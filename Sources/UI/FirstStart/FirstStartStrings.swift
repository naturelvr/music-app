import Foundation

/// The first start (0.53.0, `build/mock53`). English only.
enum FirstStartStrings {
    static let slogan = String(localized: "first.slogan", defaultValue: "Your music, and nothing in the way.")
    static let getStarted = String(localized: "first.getStarted", defaultValue: "Get started")
    static let skip = String(localized: "first.skip", defaultValue: "Skip")

    static let nameTitle = String(localized: "first.nameTitle", defaultValue: "What’s your name?")
    static let nameHint = String(localized: "first.nameHint",
                                 defaultValue: "It’s shown on your playlists. You can change\nyour name and photo later in Settings.")
    static let next = String(localized: "first.next", defaultValue: "Continue")

    static let musicTitle = String(localized: "first.musicTitle", defaultValue: "Bring your music")
    static let musicLine = String(localized: "first.musicLine", defaultValue: "You can also do this later.")
    static let importTitle = String(localized: "first.importTitle", defaultValue: "Import music")
    static let importLine = String(localized: "first.importLine", defaultValue: "From Spotify, Apple Music\nor YouTube Music")
    static let artistsTitle = String(localized: "first.artistsTitle", defaultValue: "Pick a few artists")
    static let artistsLine = String(localized: "first.artistsLine", defaultValue: "Home starts with their mixes")
    static let backupTitle = String(localized: "first.backupTitle", defaultValue: "Open a backup")
    static let backupLine = String(localized: "first.backupLine", defaultValue: "If you used Vela before")
    static let empty = String(localized: "first.empty", defaultValue: "Start with an empty library")
    /// Instead of the line above, once something is there.
    static let added = String(localized: "first.added", defaultValue: "Added to your Library")
    static let done = String(localized: "first.done", defaultValue: "Done")

    static func picked(_ count: Int) -> String {
        count == 1
            ? String(localized: "first.picked.one", defaultValue: "1 artist picked")
            : String(format: String(localized: "first.picked.other", defaultValue: "%@ artists picked"), SettingsStrings.number(count))
    }

    // MARK: Pick a few artists

    static let popular = String(localized: "first.popular", defaultValue: "Popular where you are. Tap one to see similar ones.")
    static let searchArtists = String(localized: "first.searchArtists", defaultValue: "Search artists")
    static let noArtists = String(localized: "first.noArtists", defaultValue: "No artists found")
    static let artistsFailed = String(localized: "first.artistsFailed", defaultValue: "Couldn’t load artists")

    /// "Continue with 3"
    static func next(with count: Int) -> String {
        guard count > 0 else { return next }
        return String(format: String(localized: "first.nextWith", defaultValue: "Continue with %@"), SettingsStrings.number(count))
    }
}
