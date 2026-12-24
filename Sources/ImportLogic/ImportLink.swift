import Foundation

/// A Spotify or Apple Music link pasted into Import music. YouTube's are read by `PastedLink`.
enum ImportLink: Equatable, Sendable {
    /// A Spotify playlist's id.
    case spotify(String)
    /// An Apple Music playlist's page.
    case apple(URL)
    /// A short link: where it leads is only known after opening it.
    case short(URL)
    /// Of one of these services, but not a playlist others can open.
    case other(ImportService)

    /// The first link in `text`, which may be a whole shared message.
    init?(_ text: String) {
        for word in text.split(whereSeparator: { $0.isWhitespace || $0 == "<" || $0 == ">" || $0 == "\"" }) {
            if let link = Self.read(String(word)) {
                self = link
                return
            }
        }
        return nil
    }

    private static func read(_ word: String) -> ImportLink? {
        if word.lowercased().hasPrefix("spotify:") {
            return playlist(in: word.split(separator: ":").map(String.init))
        }
        let address = word.contains("://") ? word : "https://" + word
        guard let parts = URLComponents(string: address), let host = parts.host?.lowercased(),
              ["http", "https"].contains(parts.scheme?.lowercased()) else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        switch host {
        case "open.spotify.com", "play.spotify.com", "www.spotify.com", "spotify.com":
            return playlist(in: path)
        case "spotify.link", "spoti.fi", "spotify.app.link":
            guard !path.isEmpty else { return nil }
            var short = URLComponents()
            short.scheme = "https"
            short.host = host
            short.path = parts.path
            return short.url.map(ImportLink.short) ?? .other(.spotify)
        case "music.apple.com", "geo.music.apple.com", "itunes.apple.com", "embed.music.apple.com":
            return applePage(path)
        default:
            return nil
        }
    }

    /// ".../playlist/<id>", also with a language, an owner or "embed" before it.
    private static func playlist(in path: [String]) -> ImportLink {
        guard let place = path.firstIndex(of: "playlist"), place + 1 < path.count else { return .other(.spotify) }
        let id = path[place + 1]
        return id.count == 22 && id.utf8.allSatisfy(isLetterOrDigit) ? .spotify(id) : .other(.spotify)
    }

    /// "/mk/playlist/road-trip/pl.u-..." -> the page without the name. "p." ids are private lists.
    private static func applePage(_ path: [String]) -> ImportLink {
        guard path.contains("playlist"), let id = path.last, id.hasPrefix("pl."), id.count > 6,
              id.utf8.allSatisfy({ isLetterOrDigit($0) || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") })
        else { return .other(.apple) }
        let country = path[0].count == 2 && path[0].utf8.allSatisfy(isLetterOrDigit) ? path[0].lowercased() : "us"
        return URL(string: "https://music.apple.com/\(country)/playlist/\(id)").map(ImportLink.apple) ?? .other(.apple)
    }

    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "A") ... UInt8(ascii: "Z"), UInt8(ascii: "0") ... UInt8(ascii: "9"): true
        default: false
        }
    }
}
