import Foundation

/// YouTube hands out two kinds of visitor ID (found 22 Dec 2026). About one in four gives links that
/// serve only the first 1 MB of a file and refuse AVPlayer's open-ended requests. An ID keeps its
/// kind for every song, so asking for the end of one song tells which kind it is.
enum VisitorCheck {
    enum Kind: String, Sendable {
        case good, limited
        /// The check didn't work: song too short, bot check, or another answer.
        case unknown
    }

    /// New IDs to try before leaving the song to YouTubeKit.
    static let maxTries = 6
    /// The limit is 1 MB; a shorter file loads whole with either kind.
    private static let smallestFile = 1_100_000

    /// The range to ask for, or nil if the file is too short to tell.
    static func range(fileLength: Int?) -> String? {
        guard let fileLength, fileLength >= smallestFile else { return nil }
        return "bytes=\(fileLength - 2)-\(fileLength - 1)"
    }

    static func kind(status: Int) -> Kind {
        switch status {
        case 200, 206: .good
        case 403: .limited
        default: .unknown
        }
    }
}

/// How long a song may stay without a single byte before it gets another link. YouTube's servers
/// sometimes never answer. Over a slow VPN a working link needed up to 5 seconds (22 Dec 2026), so 3
/// seconds was too strict. A direct link's server has already answered for the index by then.
enum SilentLink {
    private static let limits: [Double] = [6, 8]

    /// Seconds to wait after `tries` earlier silent links of this song; nil: only the general limit counts.
    static func limit(tries: Int) -> Double? {
        limits.indices.contains(tries) ? limits[tries] : nil
    }
}
