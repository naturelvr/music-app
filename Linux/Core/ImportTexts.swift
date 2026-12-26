import Foundation

/// Import music's words, as on the iPhone (`Sources/UI/Import/ImportStrings.swift`) or as drawn.
enum ImportTexts {
    // MARK: Numbers

    /// "1,248"
    static func number(_ value: Int) -> String {
        var digits = String(value), result = ""
        while digits.count > 3 {
            result = "," + digits.suffix(3) + result
            digits.removeLast(3)
        }
        return digits + result
    }

    private static func count(_ value: Int, _ one: String, _ many: String) -> String { value == 1 ? "1 " + one : number(value) + " " + many }
    static func songs(_ value: Int) -> String { count(value, "song", "songs") }
    static func plays(_ value: Int) -> String { count(value, "play", "plays") }

    /// "412 of 1,739"
    static func progress(_ done: Int, of all: Int) -> String { number(done) + " of " + number(all) }

    /// "48,210 plays, 2019 to 2026"
    static func plays(_ value: Int, _ span: ClosedRange<Date>?) -> String {
        guard let span else { return plays(value) }
        let first = Calendar.current.component(.year, from: span.lowerBound), last = Calendar.current.component(.year, from: span.upperBound)
        return plays(value) + (first == last ? ", \(last)" : ", \(first) to \(last)")
    }

    /// "3:34", "1:02:03"
    static func clock(_ seconds: Double) -> String {
        let all = Int(seconds.rounded()), hours = all / 3600, minutes = all / 60 % 60, rest = all % 60
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(two(minutes)):\(two(rest))" : "\(minutes):\(two(rest))"
    }

    // MARK: What went wrong, and what helps

    static func problem(_ problem: ImportRequests.Problem) -> [String] {
        switch problem {
        case .notThere: ["This playlist can’t be opened.", "It’s private, or the link is old. Make it public for a moment, or use your file."]
        case .notAPlaylist: ["This isn’t a playlist’s link.", "Open the playlist in the other app and copy its link under Share."]
        case .offline: ["No internet.", "Try again when you’re back online."]
        case .noAnswer: ["The service didn’t answer.", "Try again in a moment, or use your file."]
        }
    }

    static func problem(_ problem: ImportFileProblem?) -> [String] {
        switch problem {
        case .unknown: ["There’s no music in this file.", "Choose the file the service sent you, just as it came."]
        case .severalServices: ["These files are from different services.", "Choose the files of one service at a time."]
        case .damaged: ["This file is damaged.", "Download it again from the service."]
        case .needsPassword: ["This file has a password.", "Unpack it first, then choose the files in it."]
        case .tooLarge: ["This file is too large.", "Ask the service for only the music part."]
        case nil: ["This file couldn’t be opened.", "Try again, or save it on your computer first."]
        }
    }

    // MARK: In your file

    static func playlists(_ lists: [ServicePlaylist]) -> String {
        count(lists.count, "playlist", "playlists") + ", " + songs(lists.reduce(0) { $0 + $1.songs.count })
    }

    static func unread(_ contents: ImportFileContents) -> String {
        var lines: [String] = []
        if contents.unreadPlays > 0 {
            lines.append("\(number(contents.unreadPlays)) of \(plays(contents.unreadPlays + contents.plays.count)) couldn’t be read and are left out.")
        }
        if contents.unreadSongs > 0 {
            let all = contents.playlists.reduce(contents.unreadSongs + (contents.liked?.songs.count ?? 0)) { $0 + $1.songs.count }
            lines.append("\(number(contents.unreadSongs)) of \(songs(all)) couldn’t be read and are left out.")
        }
        if contents.hasUnreadableHistory {
            lines.append("The listening history is a web page, which Vela can’t read. Ask Google again and choose JSON.")
        }
        if let file = contents.unreadFiles.first {
            let more = contents.unreadFiles.count - 1
            lines.append(more == 0 ? "“\(file)” is damaged and left out." : "“\(file)” and \(number(more)) more are damaged and left out.")
        }
        return lines.joined(separator: " ")
    }

    // MARK: Finding the songs

    static func finding(_ waiting: ImportDesk.Waiting?, minutesLeft: Int?) -> String {
        let canLeave = "You can leave this page. If you close Vela, it goes on when you open it again."
        return switch (waiting, minutesLeft) {
        case (.offline, _): "No internet. It goes on when you’re back online."
        case (.refused, _): "YouTube isn’t answering right now. It tries again by itself."
        case (nil, nil): canLeave
        case (nil, 1): "About a minute left. " + canLeave
        case let (nil, minutes?): "About \(number(minutes)) minutes left. " + canLeave
        }
    }

    /// A row under "Not finished".
    static func status(_ job: ImportJob, isCurrent: Bool) -> String {
        switch job.stage {
        case .finding: isCurrent ? "Finding songs, " + progress(job.done, of: job.songs.count) : "Next"
        case .ready: (job.songsToAdd > 0 || job.plays == 0 ? songs(job.songsToAdd) : plays(job.plays)) + " to add"
        case .added: songs(job.toCheck.count) + " to check"
        }
    }

    // MARK: The list

    static func add(_ job: ImportJob) -> String { "Add " + (job.songsToAdd > 0 ? songs(job.songsToAdd) : plays(job.plays)) }

    private static func toCheck(_ job: ImportJob) -> String? {
        switch job.toCheck.count {
        case 0: nil
        case 1: "The one to check is left out until you pick the right one."
        case let count: "The \(number(count)) to check are left out until you pick the right ones."
        }
    }

    /// Under the button, before adding.
    static func foot(_ job: ImportJob) -> String {
        var lines: [String] = []
        if job.plays > 0, job.songsToAdd > 0 { lines.append("And \(plays(job.plays)) to your history.") }
        if let line = toCheck(job) { lines.append(line) }
        switch job.found.count - job.songsToAdd {
        case ..<1: break
        case 1: lines.append("One was found twice and is added once.")
        case let twice: lines.append("\(number(twice)) were found twice and are added once.")
        }
        switch job.goneSongs {
        case ..<1: break
        case 1: lines.append("1 more song isn’t on YouTube any longer.")
        case let gone: lines.append("\(number(gone)) more songs aren’t on YouTube any longer.")
        }
        return lines.joined(separator: " ")
    }

    private static func inHistory(_ count: Int) -> String { plays(count) + (count == 1 ? " is" : " are") + " in your history." }

    static func addedLine(_ job: ImportJob) -> String {
        !job.isFromFile ? "“\(job.name)” is in your library." : job.songs.isEmpty ? inHistory(job.plays) : "Everything is in your library."
    }

    static func addedFoot(_ job: ImportJob) -> String {
        [job.plays > 0 && !job.songs.isEmpty ? inHistory(job.plays) : nil, toCheck(job)].compactMap { $0 }.joined(separator: " ")
    }

    /// "By link, Spotify shows only the first 100 songs. The other 114 are in the file it sends you."
    static func cut(_ job: ImportJob) -> String {
        let shown = "By link, \(job.service.name) shows only the first \(number(job.songs.count)) songs. "
        guard let total = job.total, total > job.songs.count else { return shown + "The rest is in the file it sends you." }
        return shown + "The other \(number(total - job.songs.count)) are in the file it sends you."
    }

    // MARK: Which one is it?

    /// "On Spotify: Zombie, The Cranberries, 5:06"
    static func asked(_ service: ImportService, _ song: ImportSong) -> String {
        "On \(service.name): " + [song.title, song.artist, song.seconds.map(clock) ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Why a song isn't sure: "Music video, 22 s longer", "By another artist".
    static func reason(_ doubt: ImportDoubt) -> String {
        if doubt.isOtherArtist { return "By another artist" }
        let what: String? = if let version = doubt.version {
            ["remix": "Remix", "demo": "Demo", "session": "Session", "8d": "8D version"][version] ?? capital(version) + " version"
        } else if let missing = doubt.missingVersion {
            "Not the \(missing) version"
        } else if doubt.isOtherTitle {
            "Another title"
        } else if doubt.maybeClean {
            "Maybe the clean version"
        } else {
            switch doubt.video {
            case .official: "Music video"
            case .upload: "Uploaded video"
            case nil: nil
            }
        }
        let length = doubt.secondsOff.map { off in
            (abs(off) < 100 ? "\(abs(off)) s" : clock(Double(abs(off)))) + (off > 0 ? " longer" : " shorter")
        }
        let parts = [what, length].compactMap { $0 }
        return parts.isEmpty ? "There are several versions" : capital(parts.joined(separator: ", "))
    }

    private static func capital(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
}
