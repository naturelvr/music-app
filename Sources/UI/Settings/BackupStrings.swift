import Foundation

/// Backup in Settings > Storage (0.27.0). English only.
enum BackupStrings {
    static let title = String(localized: "backup.title", defaultValue: "Backup")
    static let export = String(localized: "backup.export", defaultValue: "Export backup")
    static let importBackup = String(localized: "backup.import", defaultValue: "Import backup")
    static let foot = String(localized: "backup.foot",
                             defaultValue: "Playlists, Liked songs, saved albums, history and settings in one file. Importing only adds what's missing.")
    static let saved = String(localized: "backup.saved", defaultValue: "Backup saved")
    static let importTitle = String(localized: "backup.importTitle", defaultValue: "Import this backup?")
    static let importButton = String(localized: "backup.importButton", defaultValue: "Import")
    static let failedTitle = String(localized: "backup.failedTitle", defaultValue: "That didn't work")
    static let ok = String(localized: "backup.ok", defaultValue: "OK")
    static let exportFailed = String(localized: "backup.exportFailed", defaultValue: "The backup wasn't saved. Try again.")
    static let notABackup = String(localized: "backup.notABackup", defaultValue: "This file isn't a backup from this app.")
    static let newerVersion = String(localized: "backup.newerVersion",
                                     defaultValue: "This backup was made with a newer version of the app. Update the app first.")
    static let readFailed = String(localized: "backup.readFailed", defaultValue: "The file couldn't be opened. Try again.")

    /// "Music backup 2026-12-22"
    static func fileName(_ date: Date = Date()) -> String {
        String(format: String(localized: "backup.fileName", defaultValue: "Music backup %@"), isoDay(date))
    }

    /// "2026-12-22"
    static func isoDay(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    static let weekly = String(localized: "backup.weekly", defaultValue: "Weekly backup")
    static let folder = String(localized: "backup.folder", defaultValue: "Folder")
    static let folderGone = String(localized: "backup.folderGone", defaultValue: "Can’t be opened")
    /// Under Storage on the Settings page.
    static let weeklyStopped = String(localized: "backup.weeklyStopped", defaultValue: "Weekly backup stopped")

    @MainActor
    static func weeklyFoot(_ weekly: WeeklyBackup) -> String {
        switch weekly.problem {
        case .folder:
            String(localized: "backup.weeklyFoot.folder",
                   defaultValue: "The folder was moved or deleted. Pick it again and the backups go on.")
        case .saving:
            String(localized: "backup.weeklyFoot.saving",
                   defaultValue: "The last backup wasn’t saved. Vela tries again when you open it.")
        case nil:
            weekly.isOn
                ? String(localized: "backup.weeklyFoot.on",
                         defaultValue: "A backup every week in this folder. The newest four are kept.")
                : String(localized: "backup.weeklyFoot.off",
                         defaultValue: "A backup every week in a folder you pick. The newest four are kept.")
        }
    }

    /// "Last backup: never" / "today, 14:32" / "yesterday, 14:32" / "22 Dec 2026"
    static func last(_ date: Date?) -> String {
        guard let date else { return String(localized: "backup.never", defaultValue: "Last backup: never") }
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) {
            return String(format: String(localized: "backup.today", defaultValue: "Last backup: today, %@"), time)
        }
        if Calendar.current.isDateInYesterday(date) {
            return String(format: String(localized: "backup.yesterday", defaultValue: "Last backup: yesterday, %@"), time)
        }
        return String(format: String(localized: "backup.date", defaultValue: "Last backup: %@"), day(date))
    }

    /// "From 22 Dec 2026: 8 playlists, 214 liked songs, 12 saved albums and artists. Only what's missing is added."
    static func importMessage(_ file: BackupFile) -> String {
        var parts = Self.parts(playlists: file.playlists.count, liked: file.liked.count,
                          saved: file.artists.count + file.albums.count + file.savedPlaylists.count)
        if parts.isEmpty { parts = [String(localized: "backup.onlyHistory", defaultValue: "listening history and settings")] }
        return String(format: String(localized: "backup.importMessage", defaultValue: "From %@: %@. Only what's missing is added."),
                      day(file.createdAt), parts.joined(separator: ", "))
    }

    /// The toast after an import. One line, so more than two kinds are not listed.
    static func added(_ added: Backup.Added) -> String {
        var parts = Self.parts(playlists: added.playlists, liked: added.liked, saved: added.saved)
        if added.playlistSongs > 0 {
            parts.append(added.playlistSongs == 1
                ? String(localized: "backup.playlistSong.one", defaultValue: "1 playlist song")
                : String(format: String(localized: "backup.playlistSong.other", defaultValue: "%@ playlist songs"),
                         SettingsStrings.number(added.playlistSongs)))
        }
        switch parts.count {
        case 0 where added.played == 0:
            return String(localized: "backup.nothingMissing", defaultValue: "Nothing was missing")
        case 1:
            return String(format: String(localized: "backup.added.one", defaultValue: "Added %@"), parts[0])
        case 2:
            return String(format: String(localized: "backup.added.two", defaultValue: "Added %@ and %@"), parts[0], parts[1])
        default:
            return String(localized: "backup.added.all", defaultValue: "Added everything that was missing")
        }
    }

    private static func parts(playlists: Int, liked: Int, saved: Int) -> [String] {
        var parts: [String] = []
        if playlists > 0 {
            parts.append(playlists == 1
                ? String(localized: "backup.playlist.one", defaultValue: "1 playlist")
                : String(format: String(localized: "backup.playlist.other", defaultValue: "%@ playlists"),
                         SettingsStrings.number(playlists)))
        }
        if liked > 0 {
            parts.append(liked == 1
                ? String(localized: "backup.liked.one", defaultValue: "1 liked song")
                : String(format: String(localized: "backup.liked.other", defaultValue: "%@ liked songs"),
                         SettingsStrings.number(liked)))
        }
        if saved > 0 {
            parts.append(saved == 1
                ? String(localized: "backup.savedItem.one", defaultValue: "1 saved album or artist")
                : String(format: String(localized: "backup.savedItem.other", defaultValue: "%@ saved albums and artists"),
                         SettingsStrings.number(saved)))
        }
        return parts
    }

    private static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}
