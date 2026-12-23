import Foundation

/// Whether a video in Search is only the video of a song that is in the results too (0.43.0): those
/// are hidden. Live and other versions always stay, and so do covers by somebody else. Pure.
enum VideoRepeat {
    private static let versions: Set<String> = [
        "live", "acoustic", "unplugged", "remix", "mix", "cover", "karaoke", "instrumental", "demo", "concert",
        "session", "sessions", "slowed", "reverb", "sped", "nightcore", "mashup", "piano", "orchestra", "orchestral",
    ]
    /// Words that say nothing about the song: "(Official Music Video)", "[HD]", "Lyrics".
    private static let notes: Set<String> = [
        "official", "music", "video", "audio", "lyric", "lyrics", "visualizer", "visualiser", "videoclip", "clip",
        "hd", "hq", "uhd", "4k", "720p", "1080p", "remaster", "remastered",
    ]

    static func isRepeat(_ video: BrowseTrack, of songs: [BrowseTrack]) -> Bool {
        let readings = Self.readings(of: video.title)
        guard !readings.isEmpty else { return false }
        let channel = words(video.artist).joined()
        return songs.contains { song in
            let title = words(HomeLayout.shortTitle(song.title))
            guard !title.isEmpty, versions.isDisjoint(with: title) else { return false }
            return artists(song.artist).contains { artist in
                readings.contains(artist + title) || readings.contains(title + artist)
                    || (readings.contains(title) && channel.hasPrefix(artist.joined()))
            }
        }
    }

    /// The title's words without notes in brackets, then also without the notes at its end, one by one
    /// ("Music (Official Video)" is "music", not nothing). Empty for another version of a song.
    private static func readings(of title: String) -> [[String]] {
        guard versions.isDisjoint(with: words(title)) else { return [] }
        let text = HomeLayout.shortTitle(title).replacing(#/[(\[]([^()\[\]]*)[)\]]/#) { match -> String in
            let saysNothing = words(String(match.output.1)).allSatisfy { notes.contains($0) || Int($0) != nil }
            return saysNothing ? " " : String(match.output.0)
        }
        var left = words(text)
        guard !left.isEmpty else { return [] }
        var readings = [left]
        while left.count > 1, let last = left.last, notes.contains(last) {
            left.removeLast()
            readings.append(left)
        }
        return readings
    }

    /// The first artist and the whole artist text, each also without "The".
    private static func artists(_ artist: String) -> [[String]] {
        let lead = [", ", " & ", " • "].reduce(artist) { $0.components(separatedBy: $1)[0] }
        return [words(lead), words(artist)].flatMap { name in
            name.count > 1 && name[0] == "the" ? [name, Array(name.dropFirst())] : [name]
        }.filter { !$0.isEmpty }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
