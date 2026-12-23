import Foundation

/// Where a cover can be fetched in the size it is shown, best first (0.39.0). Pure; tested on Ubuntu.
enum CoverAddress {
    /// Up to this many pixels the still that YouTube's lists name (400 x 225) is sharp enough.
    static let listStillPixels = 225

    /// A video's stills, largest first. The first two don't exist for every video (HTTP 404).
    private static let stills = ["maxresdefault", "hq720", "sddefault", "hqdefault"]

    static func candidates(_ address: String, width: Int, height: Int) -> [String] {
        if let video = stillID(address) {
            guard max(width, height) > listStillPixels else { return [address] }
            return stills.map { "https://i.ytimg.com/vi/\(video)/\($0).jpg" } + [address]
        }
        let sized = resized(address, width: width, height: height)
        return sized == address ? [address] : [sized, address]
    }

    /// The video whose still this is: `https://i.ytimg.com/vi/<id>/hqdefault.jpg?sqp=…`.
    static func stillID(_ address: String) -> String? {
        guard let match = address.firstMatch(of: #/^https?://i\d*\.ytimg\.com/vi(?:_webp)?/([A-Za-z0-9_-]{11})//#) else { return nil }
        return String(match.1)
    }

    /// Google's image server takes the size in the address: `=w120-h120-l90-rj`, `=w120-c-h120-k-…`, `=s576`.
    private static func resized(_ address: String, width: Int, height: Int) -> String {
        guard address.contains("googleusercontent.com/") || address.contains("ggpht.com/") else { return address }
        if let match = address.firstMatch(of: #/=w\d+(-c)?-h\d+/#) {
            return address.replacingCharacters(in: match.range, with: "=w\(width)\(match.1 ?? "")-h\(height)")
        }
        guard let match = address.firstMatch(of: #/=s\d+(?=-|$)/#) else { return address }
        return address.replacingCharacters(in: match.range, with: "=s\(max(width, height))")
    }
}
