import Foundation

/// The backup (0.27.0): one JSON file with everything Nikola made or chose in the app. Songs are a
/// list, no audio. Covers of songs, Home and lyrics are fetched again, so they are not in it.
struct BackupFile: Codable, Sendable {
    static let formatName = "music-app-backup"
    static let currentVersion = 1

    var format = BackupFile.formatName
    var version = BackupFile.currentVersion
    var createdAt = Date()
    var playlists: [Playlist]
    /// Picked playlist photos (JPEG) by playlist id.
    var covers: [String: Data]
    var liked: [LikedSongs.Entry]
    var artists: [SavedArtist]
    var albums: [SavedAlbum]
    var savedPlaylists: [SavedPlaylist]
    var history: [PlayHistory.Entry]
    /// `play-log.jsonl` as it is.
    var playLog: String
    /// 0.49.0: what was played on other services.
    var imported: ImportedHistory?
    /// 0.53.0.
    var profile: BackupProfile?
    var settings: BackupSettings

    /// Read first, so a file from a newer app says so instead of "not a backup".
    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    enum ReadError: Error { case notABackup, newerVersion }

    static func decode(_ data: Data) throws -> BackupFile {
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == formatName else {
            throw ReadError.notABackup
        }
        guard header.version <= currentVersion else { throw ReadError.newerVersion }
        guard let file = try? JSONDecoder().decode(BackupFile.self, from: data) else { throw ReadError.notABackup }
        return file
    }
}

/// The own name and photo (JPEG).
struct BackupProfile: Codable, Sendable {
    var name: String?
    var photo: Data?
}

/// The settings a person chose; nil or missing: still the default.
struct BackupSettings: Codable, Sendable {
    var autoplay: Bool?
    /// 0.38.0.
    var crossfade: Bool?
    var crossfadeLength: Int?
    /// 0.44.0.
    var evenVolume: Bool?
    /// 0.46.0.
    var movingCovers: Bool?
    var movingCoverStyle: String?
    /// 0.47.0.
    var dj: Bool?
    var playerLook: String?
    /// Accent colour, Library's list or grid, and the sort of each list, by UserDefaults key.
    var values: [String: String]

    @MainActor
    private static func isKnown(_ key: String) -> Bool {
        key == AppAccent.defaultsKey || key == LibraryValues.layoutKey || key.hasPrefix(PlaylistSort.storageKey(""))
    }

    @MainActor
    static func current() -> BackupSettings {
        let stored = UserDefaults.standard.dictionaryRepresentation()
        return BackupSettings(autoplay: stored[PlaybackSettings.autoplayKey] as? Bool,
                              crossfade: stored[PlaybackSettings.crossfadeKey] as? Bool,
                              crossfadeLength: stored[PlaybackSettings.crossfadeLengthKey] as? Int,
                              evenVolume: stored[PlaybackSettings.evenVolumeKey] as? Bool,
                              movingCovers: stored[MovingCoverSettings.isOnKey] as? Bool,
                              movingCoverStyle: stored[MovingCoverSettings.styleKey] as? String,
                              dj: stored[PlaybackSettings.djKey] as? Bool,
                              playerLook: stored[PlayerLook.key] as? String,
                              values: stored.filter { isKnown($0.key) }.compactMapValues { $0 as? String })
    }

    /// Signed out (0.54.0): as on a new phone.
    @MainActor
    static func removeAll() {
        let defaults = UserDefaults.standard
        let known = [PlaybackSettings.autoplayKey, PlaybackSettings.crossfadeKey, PlaybackSettings.crossfadeLengthKey,
                     PlaybackSettings.evenVolumeKey, PlaybackSettings.djKey, MovingCoverSettings.isOnKey,
                     MovingCoverSettings.styleKey, PlayerLook.key]
        for key in known + defaults.dictionaryRepresentation().keys.filter(isKnown) { defaults.removeObject(forKey: key) }
        AppAccent.shared.reset()
    }

    /// From another device (0.58.0): all of them as they are now; nil or missing: the default again.
    @MainActor
    func replace() {
        let defaults = UserDefaults.standard
        func put(_ value: Any?, _ key: String) {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        put(autoplay, PlaybackSettings.autoplayKey)
        put(crossfade, PlaybackSettings.crossfadeKey)
        put(crossfadeLength.map { Int(CrossfadeRules.length(stored: $0)) }, PlaybackSettings.crossfadeLengthKey)
        put(evenVolume, PlaybackSettings.evenVolumeKey)
        put(movingCovers, MovingCoverSettings.isOnKey)
        put(dj, PlaybackSettings.djKey)
        // A choice only a newer Vela knows: the one here stays.
        if movingCoverStyle == nil || movingCoverStyle.flatMap(MovingCoverStyle.init) != nil { put(movingCoverStyle, MovingCoverSettings.styleKey) }
        if playerLook == nil || playerLook.flatMap(PlayerLook.init) != nil { put(playerLook, PlayerLook.key) }
        for key in defaults.dictionaryRepresentation().keys where Self.isKnown(key) && key != AppAccent.defaultsKey && values[key] == nil {
            defaults.removeObject(forKey: key)
        }
        for (key, value) in values where Self.isKnown(key) && key != AppAccent.defaultsKey { defaults.set(value, forKey: key) }
        if let accent = values[AppAccent.defaultsKey] {
            AppAccent.shared.set(hex: accent)
        } else if defaults.object(forKey: AppAccent.defaultsKey) != nil {
            AppAccent.shared.reset()
        }
    }

    /// Only settings that were never changed on this phone.
    @MainActor
    func addMissing() {
        let defaults = UserDefaults.standard
        if let autoplay, defaults.object(forKey: PlaybackSettings.autoplayKey) == nil {
            defaults.set(autoplay, forKey: PlaybackSettings.autoplayKey)
        }
        if let crossfade, defaults.object(forKey: PlaybackSettings.crossfadeKey) == nil {
            defaults.set(crossfade, forKey: PlaybackSettings.crossfadeKey)
        }
        if let crossfadeLength, defaults.object(forKey: PlaybackSettings.crossfadeLengthKey) == nil {
            defaults.set(Int(CrossfadeRules.length(stored: crossfadeLength)), forKey: PlaybackSettings.crossfadeLengthKey)
        }
        if let evenVolume, defaults.object(forKey: PlaybackSettings.evenVolumeKey) == nil {
            defaults.set(evenVolume, forKey: PlaybackSettings.evenVolumeKey)
        }
        if let movingCovers, defaults.object(forKey: MovingCoverSettings.isOnKey) == nil {
            defaults.set(movingCovers, forKey: MovingCoverSettings.isOnKey)
        }
        if let style = movingCoverStyle.flatMap(MovingCoverStyle.init), defaults.object(forKey: MovingCoverSettings.styleKey) == nil {
            defaults.set(style.rawValue, forKey: MovingCoverSettings.styleKey)
        }
        if let dj, defaults.object(forKey: PlaybackSettings.djKey) == nil {
            defaults.set(dj, forKey: PlaybackSettings.djKey)
        }
        if let look = playerLook.flatMap(PlayerLook.init), defaults.object(forKey: PlayerLook.key) == nil {
            defaults.set(look.rawValue, forKey: PlayerLook.key)
        }
        for (key, value) in values where Self.isKnown(key) && defaults.object(forKey: key) == nil {
            if key == AppAccent.defaultsKey {
                AppAccent.shared.set(hex: value)
            } else {
                defaults.set(value, forKey: key)
            }
        }
    }
}
