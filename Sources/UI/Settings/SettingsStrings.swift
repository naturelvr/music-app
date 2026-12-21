import Foundation

/// Settings text (0.23.0). English; Macedonian later.
enum SettingsStrings {
    static let title = String(localized: "settings.title", defaultValue: "Settings")
    static let onThisPhone = String(localized: "settings.onThisPhone", defaultValue: "On this iPhone")

    static let cardLabel = String(localized: "settings.card.label", defaultValue: "Your listening")
    static let cardEmptyName = String(localized: "settings.card.emptyName", defaultValue: "Nothing yet")
    static let cardEmptyLine = String(localized: "settings.card.emptyLine", defaultValue: "Play something to see your stats")
    /// "Top artist · 1,248 plays · 312 songs"
    static func cardLine(plays: Int, songs: Int) -> String {
        String(format: String(localized: "settings.card.line", defaultValue: "Top artist · %@ · %@"),
               self.plays(plays), self.songs(songs))
    }

    static let playback = String(localized: "settings.playback", defaultValue: "Playback")
    static let appearance = String(localized: "settings.appearance", defaultValue: "Appearance")
    static let storage = String(localized: "settings.storage", defaultValue: "Storage")
    static let autoplayOn = String(localized: "settings.autoplayOn", defaultValue: "Autoplay on")
    static let autoplayOff = String(localized: "settings.autoplayOff", defaultValue: "Autoplay off")
    static let accentColour = String(localized: "settings.accentColour", defaultValue: "Accent colour")
    /// "Cache 84 MB"
    static func cacheLine(_ size: String) -> String {
        String(format: String(localized: "settings.cacheLine", defaultValue: "Cache %@"), size)
    }
    /// "Version 0.23.0 (64)"
    static func version(_ version: String, _ build: String) -> String {
        String(format: String(localized: "settings.version", defaultValue: "Version %@ (%@)"), version, build)
    }

    static let listening = String(localized: "settings.listening", defaultValue: "Your listening")
    static let playsLabel = String(localized: "settings.playsLabel", defaultValue: "plays")
    static let songsLabel = String(localized: "settings.songsLabel", defaultValue: "songs")
    static let recentlyPlayed = String(localized: "settings.recentlyPlayed", defaultValue: "Recently played")
    static let showAll = String(localized: "settings.showAll", defaultValue: "Show all")
    static let mostPlayed = String(localized: "settings.mostPlayed", defaultValue: "Most played")
    static let topArtists = String(localized: "settings.topArtists", defaultValue: "Top artists")
    static let listeningEmpty = String(localized: "settings.listeningEmpty",
                                       defaultValue: "Songs you play show up here.")

    static let autoplay = String(localized: "settings.autoplay", defaultValue: "Autoplay")
    static let autoplaySub = String(localized: "settings.autoplaySub", defaultValue: "Similar songs after a single song")
    static let autoplayFoot = String(localized: "settings.autoplayFoot",
                                     defaultValue: "When you play a single song from Search or Home, similar songs follow it.")

    static let accentFoot = String(localized: "settings.accentFoot",
                                   defaultValue: "Selected tab, shuffle and repeat, checks, the playing song.")
    static let customColour = String(localized: "settings.customColour", defaultValue: "Custom colour")

    static let cache = String(localized: "settings.cache", defaultValue: "Cache")
    static let clearCache = String(localized: "settings.clearCache", defaultValue: "Clear cache")
    static let clearTitle = String(localized: "settings.clearTitle", defaultValue: "Clear cache?")
    static let clearMessage = String(localized: "settings.clearMessage",
                                     defaultValue: "Covers, Home and lyrics are fetched again. Your playlists, likes and history stay.")
    static let clear = String(localized: "settings.clear", defaultValue: "Clear")
    static let cancel = String(localized: "settings.cancel", defaultValue: "Cancel")
    static let cleared = String(localized: "settings.cleared", defaultValue: "Cache cleared")
    static let storageFoot = String(localized: "settings.storageFoot",
                                    defaultValue: "Covers, Home and lyrics. Playlists, likes and history are never cleared.")

    /// "1 play", "1,248 plays"
    static func plays(_ count: Int) -> String {
        count == 1
            ? String(localized: "settings.play.one", defaultValue: "1 play")
            : String(format: String(localized: "settings.play.other", defaultValue: "%@ plays"), number(count))
    }

    /// "1 song", "312 songs"
    static func songs(_ count: Int) -> String {
        count == 1
            ? String(localized: "settings.song.one", defaultValue: "1 song")
            : String(format: String(localized: "settings.song.other", defaultValue: "%@ songs"), number(count))
    }

    /// "1,248"
    static func number(_ value: Int) -> String {
        value.formatted(.number)
    }
}
