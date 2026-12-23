import Foundation

/// The two kinds of internet address. YouTube signs an audio link for the address that asked for it.
enum IPFamily: String, Sendable {
    case v4 = "IPv4"
    case v6 = "IPv6"

    /// The family of an address as text, or nil if it is neither.
    init?(address: String) {
        if address.contains(":") {
            self = .v6
        } else if address.split(separator: ".").count == 4 {
            self = .v4
        } else {
            return nil
        }
    }

    /// The family an audio link was made for, from its `ip` parameter.
    init?(link: URL) {
        guard let address = URLComponents(url: link, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "ip" })?.value else { return nil }
        self.init(address: address)
    }
}
