import Foundation

/// A YouTube or YouTube Music link pasted into Search (0.43.0): what it leads to. Pure.
enum PastedLink: Equatable, Sendable {
    /// A song or a video, by its video id.
    case video(String)
    /// A playlist, by its browse id (VL...).
    case playlist(String)
    /// An album's own list (OLAK5uy_...): its songs name the album page.
    case albumList(String)
    /// MPREb_...
    case album(String)
    /// UC...
    case artist(String)
    /// "/@name": YouTube is asked whose page it is.
    case name(String)
    /// A YouTube link the app has nothing for (a mix, a private list, a search).
    case other

    /// The first YouTube link in `text`; nil when there is none (an ordinary search).
    init?(_ text: String) {
        guard text.range(of: "youtu", options: .caseInsensitive) != nil else { return nil }
        for word in text.split(whereSeparator: \.isWhitespace) {
            if let link = Self.read(String(word)) {
                self = link
                return
            }
        }
        return nil
    }

    private static func read(_ word: String) -> PastedLink? {
        let address = word.contains("://") ? word : "https://" + word
        guard let parts = URLComponents(string: address), let host = parts.host?.lowercased() else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        switch host {
        case "youtu.be", "www.youtu.be":
            guard let id = path.first else { return nil }
            return checkedVideo(id)
        case "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com":
            // The bare address is a search for the word.
            guard let first = path.first else { return nil }
            return page(first, path.dropFirst().first, query: parts.queryItems ?? [])
        default:
            return nil
        }
    }

    private static func page(_ first: String, _ second: String?, query: [URLQueryItem]) -> PastedLink {
        func value(_ name: String) -> String? {
            query.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        switch first {
        case "watch":
            if let id = value("v") { return checkedVideo(id) }
            return value("list").map(readList) ?? .other
        case "playlist":
            return value("list").map(readList) ?? .other
        case "shorts", "live", "embed", "v":
            return second.map(checkedVideo) ?? .other
        case "browse":
            guard let second, BrowseID.isValid(second) else { return .other }
            if second.hasPrefix("MPREb_") { return .album(second) }
            if second.hasPrefix("UC") { return .artist(second) }
            if second.hasPrefix("VL") { return readList(String(second.dropFirst(2))) }
            return .other
        case "channel":
            guard let second, BrowseID.isValid(second), second.hasPrefix("UC") else { return .other }
            return .artist(second)
        default:
            return first.hasPrefix("@") && first.count > 1 ? .name("/" + first) : .other
        }
    }

    private static func checkedVideo(_ id: String) -> PastedLink {
        id.count == 11 && BrowseID.isValid(id) ? .video(id) : .other
    }

    private static func readList(_ id: String) -> PastedLink {
        guard BrowseID.isValid(id) else { return .other }
        if id.hasPrefix("OLAK5uy_") { return .albumList(id) }
        // RDCLAK5uy_ are YouTube's own playlists; other RD lists are mixes made for one listener.
        if id.hasPrefix("RD"), !id.hasPrefix("RDCLAK5uy_") { return .other }
        // Liked and Watch later belong to an account.
        if ["LL", "LM", "WL"].contains(id) { return .other }
        return .playlist("VL" + id)
    }
}

/// Ids of videos and pages: letters, digits, "-" and "_".
enum BrowseID {
    static func isValid(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "A") ... UInt8(ascii: "Z"),
                 UInt8(ascii: "0") ... UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
                true
            default:
                false
            }
        }
    }
}
