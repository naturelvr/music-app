import Foundation
import Observation

/// The app's own play history, kept on the phone (`play-history.json` and its second copy in
/// Application Support, `SafeFile`).
/// A play counts when a song makes its first sound (failed songs don't count).
/// Shown on Home (Recently played, On repeat) and in Settings > Your listening.
@MainActor
@Observable
final class PlayHistory {
    struct Entry: Codable, Equatable {
        let videoID: String
        var title: String
        var artist: String
        var album: String?
        var duration: String?
        var artworkURL: URL?
        var playCount: Int
        var lastPlayed: Date

        var song: Song {
            Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration, artworkURL: artworkURL)
        }
    }

    /// Newest first.
    private(set) var entries: [Entry] = []

    @ObservationIgnored private let file = SafeFile<[Entry]>(folder: .applicationSupportDirectory, name: "play-history")
    /// Every play with the seconds heard (0.23.0). Written by `Player`.
    let log = PlayLog()
    /// Your listening's numbers (0.44.0).
    let listening = Listening()
    /// After every change: it is saved to the account (0.54.0).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    init() {
        load()
    }

    var loadNote: String { file.note }

    /// False while the file can't be opened yet (`SafeFile`).
    var isLoaded: Bool { !file.isWaiting }

    /// The app came to the front: once more if the file couldn't be opened at launch.
    func loadIfWaiting() {
        if file.isWaiting { load() }
    }

    private func load() {
        guard let saved = file.load() else { return }
        entries = saved.sorted { $0.lastPlayed > $1.lastPlayed }
    }

    func record(_ song: Song, at date: Date = Date()) {
        var entry: Entry
        if let index = entries.firstIndex(where: { $0.videoID == song.videoID }) {
            entry = entries.remove(at: index)
            entry.title = song.title
            entry.artist = song.artist
            entry.album = song.album ?? entry.album
            entry.duration = song.duration ?? entry.duration
            entry.artworkURL = song.artworkURL ?? entry.artworkURL
            entry.playCount += 1
            entry.lastPlayed = date
        } else {
            entry = Entry(videoID: song.videoID, title: song.title, artist: song.artist, album: song.album,
                          duration: song.duration, artworkURL: song.artworkURL, playCount: 1, lastPlayed: date)
        }
        entries.insert(entry, at: 0)
        if entries.count > HomeValues.History.maxStoredSongs {
            entries.removeLast(entries.count - HomeValues.History.maxStoredSongs)
        }
        save()
    }

    /// Backup import (0.27.0): missing songs, and the higher play count and later date for songs
    /// in both (so importing twice doesn't count plays twice). Returns how many songs were added.
    func addMissing(_ backup: [Entry]) -> Int {
        let result = BackupMerge.merged(entries, with: backup, key: \.videoID) { mine, other in
            var entry = mine
            entry.playCount = max(mine.playCount, other.playCount)
            entry.lastPlayed = max(mine.lastPlayed, other.lastPlayed)
            return entry
        }
        let list = Array(result.list.sorted { $0.lastPlayed > $1.lastPlayed }.prefix(HomeValues.History.maxStoredSongs))
        guard list != entries else { return 0 }
        let before = Set(entries.map(\.videoID))
        entries = list
        save()
        return list.filter { !before.contains($0.videoID) }.count
    }

    var isNew: Bool { file.isNew }
    func written() async { await file.written() }

    /// From another device (0.58.0): the list as it is now. The plays go into `log`.
    func replace(_ all: [Entry]) {
        entries = all
        save()
    }

    /// Signed out (0.54.0): also every play.
    func removeAll() async {
        entries = []
        await log.removeAll()
        listening.removeAll()
        save()
    }

    private func save() {
        file.save(entries)
        onChange?()
    }
}
