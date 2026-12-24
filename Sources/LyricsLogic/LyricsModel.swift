import Foundation

/// Lyrics for one song (0.17.0, Phase 5 build 1). Pure: parsed, timed and laid out here, tested on
/// Ubuntu (`Tests/LyricsLogicTests`); the app compiles this folder into its target.
/// Times are seconds from the start of the song.

struct LyricWord: Equatable, Sendable, Codable {
    /// As shown (no surrounding spaces). In LRCLIB's Lyricsfile a piece can be a syllable.
    let text: String
    let start: Double
    /// The piece ends a word (Lyricsfile: its text ends with a space). Pieces without it join
    /// the next piece into one word on screen.
    var spaceAfter: Bool = true
}

struct LyricLine: Equatable, Sendable, Codable {
    let text: String
    let start: Double
    /// When the line is over. Lyricsfile `end_ms`, or the time of an empty LRC line that follows
    /// it; otherwise the next line's start (the last line: start + `LyricsTiming.lastLineLength`).
    let end: Double
    /// Word timings (word-synced lyrics only), in order.
    let words: [LyricWord]
    /// Background vocals (0.17.0 v2): shown small under the main line before it, without
    /// brackets. LRCLIB writes them as their own timed lines in brackets.
    var isBackground: Bool = false
}

/// How the lyrics are timed, best first.
enum LyricsSync: String, Equatable, Sendable, Codable {
    /// Every word has a start time.
    case word
    /// Every line has a start time (LRC).
    case line
    /// Text only (YouTube Music, LRCLIB `plainLyrics`): a still page.
    case plain
}

/// Where the lyrics came from: the debug screen, and "Lyrics from …" below the last line (0.48.0).
enum LyricsSource: String, Equatable, Sendable, Codable, CaseIterable {
    case betterWord = "Better Lyrics word sync"
    case betterLine = "Better Lyrics line sync"
    case lrclibWord = "LRCLIB word sync"
    case lrclibLine = "LRCLIB line sync"
    case lastwaveWord = "Lastwave word sync"
    case lastwaveLine = "Lastwave line sync"
    case youtube = "YouTube Music"
    case lrclibPlain = "LRCLIB plain"

    /// The name to show and the page it leads to. Lastwave asks for exactly this, Better Lyrics would like it.
    var credit: (name: String, address: String) {
        switch self {
        case .betterWord, .betterLine: ("Better Lyrics", "https://better-lyrics.boidu.dev")
        case .lrclibWord, .lrclibLine, .lrclibPlain: ("LRCLIB", "https://lrclib.net")
        case .lastwaveWord, .lastwaveLine: ("Lastwave Lyrics", "https://clashgram.org")
        case .youtube: ("YouTube Music", "https://music.youtube.com")
        }
    }
}

struct Lyrics: Equatable, Sendable, Codable {
    let sync: LyricsSync
    let source: LyricsSource
    let lines: [LyricLine]
}
