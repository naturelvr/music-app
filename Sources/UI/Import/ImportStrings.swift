import Foundation

/// Import music's text (0.49.0). English only.
enum ImportStrings {
    static let title = String(localized: "import.title", defaultValue: "Import music")
    static let settingsSub = String(localized: "import.settingsSub", defaultValue: "Spotify, Apple Music, YouTube Music")
    /// "Finding songs, 412 of 1,739"
    static func findingLine(done: Int, of all: Int) -> String {
        String(format: String(localized: "import.findingLine", defaultValue: "Finding songs, %@"), progress(done, of: all))
    }
    /// "412 of 1,739"
    static func progress(_ done: Int, of all: Int) -> String {
        String(format: String(localized: "import.progress", defaultValue: "%@ of %@"),
               SettingsStrings.number(done), SettingsStrings.number(all))
    }

    // MARK: Start page

    static let linkLabel = String(localized: "import.linkLabel", defaultValue: "Playlist by link")
    static let paste = String(localized: "import.paste", defaultValue: "Paste")
    static let linkHint = String(localized: "import.linkHint", defaultValue: "Paste a link")
    static let linkFoot = String(localized: "import.linkFoot",
                                 defaultValue: "From Spotify, Apple Music or YouTube Music. The playlist has to be public.")
    static let clearLink = String(localized: "import.clearLink", defaultValue: "Clear link")
    static let everythingLabel = String(localized: "import.everythingLabel", defaultValue: "Everything else")
    static let chooseFile = String(localized: "import.chooseFile", defaultValue: "Choose a file")
    static let chooseFoot = String(localized: "import.chooseFoot",
                                   defaultValue: "Liked songs, all your playlists and what you listened to, from the file the service sends you.")
    static let getLabel = String(localized: "import.getLabel", defaultValue: "Get your file")
    static let getFoot = String(localized: "import.getFoot", defaultValue: "You ask for it on their website. It can take a few days.")
    /// That service's file wasn't tested with a real one yet.
    static let beta = String(localized: "import.beta", defaultValue: "Beta")
    static let unfinishedLabel = String(localized: "import.unfinishedLabel", defaultValue: "Not finished")

    /// What went wrong, and what helps.
    static func linkProblem(_ problem: ImportRequests.Problem) -> (what: String, help: String) {
        switch problem {
        case .notThere:
            (String(localized: "import.link.notThere", defaultValue: "This playlist can’t be opened."),
             String(localized: "import.link.notThereHelp",
                    defaultValue: "It’s private, or the link is old. Make it public for a moment, or use your file."))
        case .notAPlaylist:
            (String(localized: "import.link.notAPlaylist", defaultValue: "This isn’t a playlist’s link."),
             String(localized: "import.link.notAPlaylistHelp", defaultValue: "Open the playlist in the other app, tap Share and copy the link."))
        case .offline:
            (String(localized: "import.link.offline", defaultValue: "No internet."),
             String(localized: "import.link.offlineHelp", defaultValue: "Try again when you’re back online."))
        case .noAnswer:
            (String(localized: "import.link.noAnswer", defaultValue: "The service didn’t answer."),
             String(localized: "import.link.noAnswerHelp", defaultValue: "Try again in a moment, or use your file."))
        }
    }

    static func pasteProblem(_ problem: PasteLinkButton.Problem) -> (what: String, help: String) {
        switch problem {
        case .nothing:
            (String(localized: "import.paste.nothing", defaultValue: "Nothing to paste."),
             String(localized: "import.paste.nothingHelp", defaultValue: "Copy the playlist’s link in the other app first."))
        case .notAllowed:
            (String(localized: "import.paste.notAllowed", defaultValue: "iOS didn’t let Vela paste."),
             String(localized: "import.paste.notAllowedHelp", defaultValue: "Hold the field and choose Paste."))
        }
    }

    static func fileProblem(_ error: any Error) -> (what: String, help: String) {
        switch error as? ImportFileProblem {
        case .unknown:
            (String(localized: "import.file.unknown", defaultValue: "There’s no music in this file."),
             String(localized: "import.file.unknownHelp", defaultValue: "Choose the file the service sent you, just as it came."))
        case .severalServices:
            (String(localized: "import.file.several", defaultValue: "These files are from different services."),
             String(localized: "import.file.severalHelp", defaultValue: "Choose the files of one service at a time."))
        case .damaged:
            (String(localized: "import.file.damaged", defaultValue: "This file is damaged."),
             String(localized: "import.file.damagedHelp", defaultValue: "Download it again from the service."))
        case .needsPassword:
            (String(localized: "import.file.password", defaultValue: "This file has a password."),
             String(localized: "import.file.passwordHelp", defaultValue: "Open it in Files first, then choose the folder."))
        case .tooLarge:
            (String(localized: "import.file.tooLarge", defaultValue: "This file is too large."),
             String(localized: "import.file.tooLargeHelp", defaultValue: "Ask the service for only the music part."))
        case nil:
            (String(localized: "import.file.unreadable", defaultValue: "This file couldn’t be opened."),
             String(localized: "import.file.unreadableHelp", defaultValue: "Try again, or save it on your iPhone first."))
        }
    }

    // MARK: Imported history

    static let historyLabel = String(localized: "import.historyLabel", defaultValue: "Imported history")
    static let remove = String(localized: "import.remove", defaultValue: "Remove")
    static func removeTitle(_ service: ImportService) -> String {
        String(format: String(localized: "import.removeTitle", defaultValue: "Remove your %@ history?"), service.name)
    }
    static let removeMessage = String(localized: "import.removeMessage",
                                      defaultValue: "Only the imported plays go. Playlists, liked songs and what you played in Vela stay.")

    /// "48,210 plays, 2019 to 2026"
    static func plays(_ count: Int, _ span: ClosedRange<Date>?) -> String {
        let plays = SettingsStrings.plays(count)
        guard let span else { return plays }
        let first = String(Calendar.current.component(.year, from: span.lowerBound))
        let last = String(Calendar.current.component(.year, from: span.upperBound))
        return first == last
            ? String(format: String(localized: "import.plays.year", defaultValue: "%@, %@"), plays, last)
            : String(format: String(localized: "import.plays.years", defaultValue: "%@, %@ to %@"), plays, first, last)
    }

    // MARK: Getting the file

    struct Guide {
        /// With **bold** words.
        let steps: [String]
        let button: String
        let address: String
        let note: String
        let privacy: String
    }

    static func guide(_ service: ImportService) -> Guide {
        switch service {
        case .spotify:
            Guide(steps: [
                String(localized: "import.guide.spotify.1", defaultValue: "Sign in on Spotify’s privacy page."),
                String(localized: "import.guide.spotify.2",
                       defaultValue: "Under Download your data, tick **Account data** and **Extended streaming history**."),
                String(localized: "import.guide.spotify.3", defaultValue: "Spotify emails you. Confirm it there."),
                String(localized: "import.guide.spotify.4",
                       defaultValue: "Later it emails you a link for each file. Save the files on your iPhone."),
                String(localized: "import.guide.spotify.5", defaultValue: "Choose each one under Import music."),
            ], button: String(localized: "import.guide.spotify.button", defaultValue: "Open Spotify’s page"),
               address: "https://www.spotify.com/account/privacy/",
               note: String(localized: "import.guide.spotify.note",
                            defaultValue: "Account data has your playlists, liked songs and the last year of listening. Extended streaming history has all of it since you joined. They come as two files."),
               privacy: privacy("Spotify"))
        case .apple:
            Guide(steps: [
                String(localized: "import.guide.apple.1", defaultValue: "Sign in at privacy.apple.com."),
                String(localized: "import.guide.apple.2", defaultValue: "Tap **Request a copy of your data**."),
                String(localized: "import.guide.apple.3", defaultValue: "Tick **Apple Media Services information**, then Continue."),
                String(localized: "import.guide.apple.4", defaultValue: "Apple tells you when it’s ready. Download it within 14 days."),
                String(localized: "import.guide.apple.5", defaultValue: "Choose the file under Import music."),
            ], button: String(localized: "import.guide.apple.button", defaultValue: "Open Apple’s page"),
               address: "https://privacy.apple.com",
               note: String(localized: "import.guide.apple.note",
                            defaultValue: "The file has your library, your playlists and what you listened to."),
               privacy: privacy("Apple"))
        case .youtube:
            Guide(steps: [
                String(localized: "import.guide.youtube.1", defaultValue: "Sign in at takeout.google.com."),
                String(localized: "import.guide.youtube.2", defaultValue: "Deselect all, then tick only **YouTube and YouTube Music**."),
                String(localized: "import.guide.youtube.3", defaultValue: "Under **Multiple formats**, set history to **JSON**."),
                String(localized: "import.guide.youtube.4",
                       defaultValue: "Create the export. Google emails you a link that works for about 7 days."),
                String(localized: "import.guide.youtube.5", defaultValue: "Choose the file under Import music."),
            ], button: String(localized: "import.guide.youtube.button", defaultValue: "Open Google’s page"),
               address: "https://takeout.google.com",
               note: String(localized: "import.guide.youtube.note",
                            defaultValue: "The file has your playlists, your library and what you listened to. Google doesn’t say how long you listened, so these plays have no minutes."),
               privacy: privacy("Google"))
        }
    }

    private static func privacy(_ name: String) -> String {
        String(format: String(localized: "import.guide.privacy",
                              defaultValue: "You sign in with %@, in Safari. Vela never sees your password."), name)
    }

    // MARK: In your file

    static let inFileLabel = String(localized: "import.inFileLabel", defaultValue: "In your file")
    static let playlists = String(localized: "import.playlists", defaultValue: "Playlists")
    static let allPlaylists = String(localized: "import.allPlaylists", defaultValue: "All playlists")
    static let all = String(localized: "import.all", defaultValue: "All")
    static let none = String(localized: "import.none", defaultValue: "None")
    /// "14 playlists, 1,204 songs"
    static func playlists(_ count: Int, songs: Int) -> String {
        let lists = count == 1
            ? String(localized: "import.playlist.one", defaultValue: "1 playlist")
            : String(format: String(localized: "import.playlist.other", defaultValue: "%@ playlists"), SettingsStrings.number(count))
        return String(format: String(localized: "import.playlistsAndSongs", defaultValue: "%@, %@"), lists, SettingsStrings.songs(songs))
    }
    static let likedSongs = String(localized: "import.likedSongs", defaultValue: "Liked Songs")
    static let librarySongs = String(localized: "import.librarySongs", defaultValue: "Songs in your library")
    /// Apple's and YouTube's library has no likes: "632 songs, for Liked Songs"
    static func libraryLine(_ songs: Int) -> String {
        String(format: String(localized: "import.libraryLine", defaultValue: "%@, for Liked Songs"), SettingsStrings.songs(songs))
    }
    static let listeningHistory = String(localized: "import.listeningHistory", defaultValue: "Listening history")
    static let onlyAdds = String(localized: "import.onlyAdds",
                                 defaultValue: "Only adds what’s missing. Nothing in Vela is changed or removed.")
    static let proceed = String(localized: "import.continue", defaultValue: "Continue")
    /// "12 of 48,222 plays couldn’t be read and are left out."
    static func unread(_ contents: ImportFileContents) -> String? {
        var lines: [String] = []
        if contents.unreadPlays > 0 {
            let all = SettingsStrings.plays(contents.unreadPlays + contents.plays.count)
            lines.append(String(format: String(localized: "import.unread", defaultValue: "%@ of %@ couldn’t be read and are left out."),
                                SettingsStrings.number(contents.unreadPlays), all))
        }
        if contents.unreadSongs > 0 {
            let all = contents.playlists.reduce(contents.unreadSongs + (contents.liked?.songs.count ?? 0)) { $0 + $1.songs.count }
            lines.append(String(format: String(localized: "import.unread", defaultValue: "%@ of %@ couldn’t be read and are left out."),
                                SettingsStrings.number(contents.unreadSongs), SettingsStrings.songs(all)))
        }
        if contents.hasUnreadableHistory {
            lines.append(String(localized: "import.unreadableHistory",
                                defaultValue: "The listening history is a web page, which Vela can’t read. Ask Google again and choose JSON."))
        }
        if let file = contents.unreadFiles.first {
            lines.append(contents.unreadFiles.count == 1
                ? String(format: String(localized: "import.unreadFile.one", defaultValue: "“%@” is damaged and left out."), file)
                : String(format: String(localized: "import.unreadFile.other", defaultValue: "“%@” and %@ more are damaged and left out."),
                         file, SettingsStrings.number(contents.unreadFiles.count - 1)))
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    // MARK: Finding the songs

    static let finding = String(localized: "import.finding", defaultValue: "Finding songs")
    static let canLeave = String(localized: "import.canLeave",
                                 defaultValue: "You can leave this page. If you close Vela, it goes on when you open it again.")
    static let offline = String(localized: "import.offline", defaultValue: "No internet. It goes on when you’re back online.")
    static let refused = String(localized: "import.refused", defaultValue: "YouTube isn’t answering right now. It tries again by itself.")
    static func minutesLeft(_ minutes: Int) -> String {
        minutes == 1
            ? String(localized: "import.minutesLeft.one", defaultValue: "About a minute left.")
            : String(format: String(localized: "import.minutesLeft.other", defaultValue: "About %@ minutes left."), SettingsStrings.number(minutes))
    }
    /// "81 of 86 found"
    static func foundOf(_ found: Int, _ all: Int) -> String {
        String(format: String(localized: "import.foundOf", defaultValue: "%@ found"), progress(found, of: all))
    }
    /// "Finding, 101 of 212"
    static func findingIn(_ done: Int, _ all: Int) -> String {
        String(format: String(localized: "import.findingIn", defaultValue: "Finding, %@"), progress(done, of: all))
    }
    static let next = String(localized: "import.next", defaultValue: "Next")

    // MARK: The list

    /// "Spotify • 86 songs"
    static func source(_ service: ImportService, songs: Int) -> String {
        service.name + " • " + SettingsStrings.songs(songs)
    }
    static let foundTile = String(localized: "import.foundTile", defaultValue: "found")
    static let addedTile = String(localized: "import.addedTile", defaultValue: "added")
    static let toCheckTile = String(localized: "import.toCheckTile", defaultValue: "to check")
    static let notFoundTile = String(localized: "import.notFoundTile", defaultValue: "not found")
    static let toCheck = String(localized: "import.toCheck", defaultValue: "To check")
    static let notFound = String(localized: "import.notFound", defaultValue: "Not found")
    /// A video of a file that YouTube no longer names.
    static let goneVideo = String(localized: "import.goneVideo", defaultValue: "Removed from YouTube")
    static let found = String(localized: "import.found", defaultValue: "Found")
    static let added = String(localized: "import.added", defaultValue: "Added")
    /// "Add 81 songs", "Add 48,210 plays"
    static func add(_ job: ImportJob) -> String {
        String(format: String(localized: "import.add", defaultValue: "Add %@"),
               job.songsToAdd > 0 ? SettingsStrings.songs(job.songsToAdd) : SettingsStrings.plays(job.plays))
    }
    static let openPlaylist = String(localized: "import.openPlaylist", defaultValue: "Open playlist")
    static let openLibrary = String(localized: "import.openLibrary", defaultValue: "Open library")
    /// Under the button, before adding.
    static func listFoot(_ job: ImportJob, toCheck: Int) -> String {
        var lines: [String] = []
        if job.plays > 0, job.songsToAdd > 0 {
            lines.append(String(format: String(localized: "import.andPlays", defaultValue: "And %@ to your history."), SettingsStrings.plays(job.plays)))
        }
        if toCheck == 1 {
            lines.append(String(localized: "import.leftOut.one", defaultValue: "The one to check is left out until you pick the right one."))
        } else if toCheck > 1 {
            let count = SettingsStrings.number(toCheck)
            lines.append(job.isFromFile
                ? String(format: String(localized: "import.leftOut.file", defaultValue: "The %@ to check are left out until you pick the right ones."), count)
                : String(format: String(localized: "import.leftOut.other", defaultValue: "The %@ to check are left out until you pick the right one."), count))
        }
        let twice = job.found.count - job.songsToAdd
        if twice == 1 {
            lines.append(String(localized: "import.twice.one", defaultValue: "One was found twice and is added once."))
        } else if twice > 1 {
            lines.append(String(format: String(localized: "import.twice.other", defaultValue: "%@ were found twice and are added once."), SettingsStrings.number(twice)))
        }
        if let gone = goneLine(job) { lines.append(gone) }
        return lines.joined(separator: " ")
    }
    static func addedFoot(_ job: ImportJob) -> String {
        if !job.isFromFile {
            return String(format: String(localized: "import.inLibrary", defaultValue: "“%@” is in your library."), job.name)
        }
        let songs = String(localized: "import.allInLibrary", defaultValue: "Everything is in your library.")
        guard job.plays > 0 else { return songs }
        let plays = String(format: String(localized: "import.playsKept", defaultValue: "%@ are in your history."), SettingsStrings.plays(job.plays))
        return job.songs.isEmpty ? plays : songs + " " + plays
    }
    private static func goneLine(_ job: ImportJob) -> String? {
        switch job.goneSongs {
        case ..<1: nil
        case 1: String(localized: "import.gone.one", defaultValue: "1 more song isn’t on YouTube any longer.")
        default: String(format: String(localized: "import.gone.other", defaultValue: "%@ more songs aren’t on YouTube any longer."),
                        SettingsStrings.number(job.goneSongs))
        }
    }

    /// "By link, Spotify shows only the first 100 songs. The other 114 are in the file it sends you."
    static func cut(_ job: ImportJob) -> String {
        let shown = String(format: String(localized: "import.cut", defaultValue: "By link, %@ shows only the first %@ songs."),
                           job.service.name, SettingsStrings.number(job.songs.count))
        let rest = if let total = job.total, total > job.songs.count {
            String(format: String(localized: "import.cut.rest", defaultValue: "The other %@ are in the file it sends you."),
                   SettingsStrings.number(total - job.songs.count))
        } else {
            String(localized: "import.cut.restUnknown", defaultValue: "The rest is in the file it sends you.")
        }
        return shown + " " + rest
    }
    static let getYourFile = String(localized: "import.getYourFile", defaultValue: "Get your file")

    static let cancelImport = String(localized: "import.cancel", defaultValue: "Cancel import")
    static let cancelTitle = String(localized: "import.cancelTitle", defaultValue: "Cancel this import?")
    static let cancelMessage = String(localized: "import.cancelMessage", defaultValue: "Nothing is added. You can choose the file again later.")
    static let keep = String(localized: "import.keep", defaultValue: "Keep going")
    static let leaveOut = String(localized: "import.leaveOut", defaultValue: "Leave out the rest")

    /// A row under "Not finished".
    static func status(_ job: ImportJob, isCurrent: Bool) -> String {
        switch job.stage {
        case .finding: isCurrent ? findingLine(done: job.done, of: job.songs.count) : next
        case .ready:
            String(format: String(localized: "import.status.ready", defaultValue: "%@ to add"),
                   job.songsToAdd > 0 || job.plays == 0 ? SettingsStrings.songs(job.songsToAdd) : SettingsStrings.plays(job.plays))
        case .added:
            String(format: String(localized: "import.status.toCheck", defaultValue: "%@ to check"), SettingsStrings.songs(job.toCheck.count))
        }
    }

    // MARK: Which one is it?

    static let which = String(localized: "import.which", defaultValue: "Which one is it?")
    /// "On Spotify: Zombie • The Cranberries • 5:06"
    static func onService(_ service: ImportService, _ song: ImportSong) -> String {
        let parts = [song.title, song.artist, song.seconds.map(clock)].compactMap { $0 }.filter { !$0.isEmpty }
        return String(format: String(localized: "import.onService", defaultValue: "On %@: %@"), service.name, parts.joined(separator: " • "))
    }
    static let pickHint = String(localized: "import.pickHint", defaultValue: "Tap a cover to listen, tap a song to pick it.")
    static let noneOfThese = String(localized: "import.noneOfThese", defaultValue: "None of these")
    static let listen = String(localized: "import.listen", defaultValue: "Listen")
    static let stopListening = String(localized: "import.stopListening", defaultValue: "Stop")

    /// "3:34", "1:02:03"
    static func clock(_ seconds: Double) -> String {
        let all = Int(seconds.rounded())
        let (hours, minutes, rest) = (all / 3600, all / 60 % 60, all % 60)
        let tail = rest < 10 ? "0\(rest)" : "\(rest)"
        guard hours > 0 else { return "\(minutes):\(tail)" }
        return "\(hours):" + (minutes < 10 ? "0" : "") + "\(minutes):\(tail)"
    }

    /// Why a song isn't sure: "Music video, 22 s longer", "By another artist".
    static func reason(_ doubt: ImportDoubt) -> String {
        if doubt.isOtherArtist { return String(localized: "import.reason.otherArtist", defaultValue: "By another artist") }
        let what: String? = if let version = doubt.version {
            versionName(version)
        } else if let missing = doubt.missingVersion {
            String(format: String(localized: "import.reason.notVersion", defaultValue: "Not the %@ version"), missing)
        } else if doubt.isOtherTitle {
            String(localized: "import.reason.otherTitle", defaultValue: "Another title")
        } else if doubt.maybeClean {
            String(localized: "import.reason.maybeClean", defaultValue: "Maybe the clean version")
        } else {
            switch doubt.video {
            case .official: String(localized: "import.reason.video", defaultValue: "Music video")
            case .upload: String(localized: "import.reason.upload", defaultValue: "Uploaded video")
            case nil: nil
            }
        }
        let length = doubt.secondsOff.map(lengthOff)
        if let what { return length.map { what + ", " + $0 } ?? what }
        if let length { return length.prefix(1).uppercased() + length.dropFirst() }
        return String(localized: "import.reason.several", defaultValue: "There are several versions")
    }

    /// "22 s longer", "2:05 shorter"
    private static func lengthOff(_ seconds: Int) -> String {
        let size = abs(seconds) < 100 ? SettingsStrings.seconds(abs(seconds)) : clock(Double(abs(seconds)))
        return seconds > 0
            ? String(format: String(localized: "import.reason.longer", defaultValue: "%@ longer"), size)
            : String(format: String(localized: "import.reason.shorter", defaultValue: "%@ shorter"), size)
    }

    private static func versionName(_ version: String) -> String {
        switch version {
        case "remix": String(localized: "import.version.remix", defaultValue: "Remix")
        case "demo": String(localized: "import.version.demo", defaultValue: "Demo")
        case "session": String(localized: "import.version.session", defaultValue: "Session")
        case "8d": String(localized: "import.version.8d", defaultValue: "8D version")
        default: String(format: String(localized: "import.version", defaultValue: "%@ version"),
                        version.prefix(1).uppercased() + version.dropFirst())
        }
    }
}
