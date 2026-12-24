import Foundation

/// Settings text (0.23.0). English only.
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

    static let appearance = String(localized: "settings.appearance", defaultValue: "Appearance")
    static let storage = String(localized: "settings.storage", defaultValue: "Storage")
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
    static func period(_ period: ListeningPeriod) -> String {
        switch period {
        case .month: String(localized: "settings.period.month", defaultValue: "Last 30 days")
        case .allTime: String(localized: "settings.period.allTime", defaultValue: "All time")
        }
    }
    /// Plays from before 0.23.0 have a count, but no date and no minutes.
    static func countedSince(_ day: Date, _ period: ListeningPeriod) -> String {
        let format = switch period {
        case .month: String(localized: "settings.countedSince", defaultValue: "Counted since %@.")
        case .allTime: String(localized: "settings.minutesSince", defaultValue: "Minutes are counted since %@.")
        }
        return String(format: format, day.formatted(date: .abbreviated, time: .omitted))
    }
    static let minutesLabel = String(localized: "settings.minutesLabel", defaultValue: "minutes")
    static let playsLabel = String(localized: "settings.playsLabel", defaultValue: "plays")
    static let songsLabel = String(localized: "settings.songsLabel", defaultValue: "songs")
    static let recentlyPlayed = String(localized: "settings.recentlyPlayed", defaultValue: "Recently played")
    static let showAll = String(localized: "settings.showAll", defaultValue: "Show all")
    static let mostPlayed = String(localized: "settings.mostPlayed", defaultValue: "Most played")
    static let topArtists = String(localized: "settings.topArtists", defaultValue: "Top artists")
    static let listeningEmpty = String(localized: "settings.listeningEmpty",
                                       defaultValue: "Songs you play show up here.")

    static let playback = String(localized: "settings.playback", defaultValue: "Playback")
    static let playbackSub = String(localized: "settings.playbackSub", defaultValue: "Autoplay, crossfade, volume")
    static let autoplay = String(localized: "settings.autoplay", defaultValue: "Autoplay")
    static let autoplayFoot = String(localized: "settings.autoplayFoot", defaultValue: "Similar songs when your music ends.")
    static let crossfade = String(localized: "settings.crossfade", defaultValue: "Crossfade")
    static let crossfadeFoot = String(localized: "settings.crossfadeFoot",
                                      defaultValue: "Songs fade into each other. Not over AirPlay.")
    static let evenVolume = String(localized: "settings.evenVolume", defaultValue: "Even volume")
    static let evenVolumeFoot = String(localized: "settings.evenVolumeFoot",
                                       defaultValue: "Turns loud songs down to match the rest.")
    static let crossfadeLength = String(localized: "settings.crossfadeLength", defaultValue: "Length")
    static let dj = String(localized: "settings.dj", defaultValue: "DJ")
    static let djFoot = String(localized: "settings.djFoot",
                                defaultValue: "Mixes songs on the beat when they fit together. Others just fade. Not over AirPlay.")
    /// "6 s"
    static func seconds(_ count: Int) -> String {
        String(localized: "settings.seconds", defaultValue: "\(count) s")
    }
    /// VoiceOver: "6 seconds"
    static func secondsSpoken(_ count: Int) -> String {
        count == 1
            ? String(localized: "settings.secondsSpoken.one", defaultValue: "1 second")
            : String(localized: "settings.secondsSpoken.other", defaultValue: "\(count) seconds")
    }

    static let accentFoot = String(localized: "settings.accentFoot",
                                   defaultValue: "Selected tab, shuffle and repeat, checks, the playing song.")
    static let appearanceSub = String(localized: "settings.appearanceSub", defaultValue: "Accent colour, app icon, covers")
    static let appIcon = String(localized: "settings.appIcon", defaultValue: "App icon")
    static let appIconBlue = String(localized: "settings.appIcon.blue", defaultValue: "Blue Ribbon")
    static let appIconAudio = String(localized: "settings.appIcon.audio", defaultValue: "Audio Ribbon")
    static let customColour = String(localized: "settings.customColour", defaultValue: "Custom colour")

    static let movingCovers = String(localized: "settings.movingCovers", defaultValue: "Moving covers")
    static let movingCoversFoot = String(localized: "settings.movingCoversFoot",
                                         defaultValue: "Some album covers move while the song plays.")
    static let look = String(localized: "settings.look", defaultValue: "Player")
    static let lookColour = String(localized: "settings.lookColour", defaultValue: "Colour")
    static let lookColourSub = String(localized: "settings.lookColourSub", defaultValue: "The cover fades into its colours")
    static let lookGlass = String(localized: "settings.lookGlass", defaultValue: "Glass")
    static let lookGlassSub = String(localized: "settings.lookGlassSub", defaultValue: "The cover goes on under the buttons, blurred")
    static let lookFull = String(localized: "settings.lookFull", defaultValue: "Full screen")
    static let lookFullSub = String(localized: "settings.lookFullSub", defaultValue: "Moving covers fill the screen, others use Glass")
    static let movingBehind = String(localized: "settings.movingBehind", defaultValue: "Behind lyrics and queue")
    static let movingSoft = String(localized: "settings.movingSoft", defaultValue: "Soft")
    static let movingSoftSub = String(localized: "settings.movingSoftSub", defaultValue: "Blurred and calm, flashes are softened")
    static let movingVivid = String(localized: "settings.movingVivid", defaultValue: "Vivid")
    static let movingVividSub = String(localized: "settings.movingVividSub", defaultValue: "Less blur, keeps every flash and cut")
    static let movingStill = String(localized: "settings.movingStill", defaultValue: "Still")
    static let movingStillSub = String(localized: "settings.movingStillSub", defaultValue: "The normal blurred cover")

    static let cache = String(localized: "settings.cache", defaultValue: "Cache")
    static let clearCache = String(localized: "settings.clearCache", defaultValue: "Clear cache")
    static let clearTitle = String(localized: "settings.clearTitle", defaultValue: "Clear cache?")
    static let clearMessage = String(localized: "settings.clearMessage",
                                     defaultValue: "Saved songs, covers, Home and lyrics are removed and fetched again when needed. Your playlists, likes and history stay.")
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
