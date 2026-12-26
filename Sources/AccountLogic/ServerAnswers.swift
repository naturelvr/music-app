import Foundation

/// Signed in: what the server gives for an email, a code or a Google account.
struct ServerSession: Decodable, Equatable, Sendable {
    let accessToken: String
    let refreshToken: String
    /// Seconds.
    let expiresIn: Int
    let user: ServerPerson

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token", refreshToken = "refresh_token", expiresIn = "expires_in", user
    }
}

struct ServerPerson: Decodable, Equatable, Sendable {
    struct Identity: Decodable, Equatable, Sendable {
        /// To disconnect it with.
        let identityID: String?
        let provider: String

        private enum CodingKeys: String, CodingKey { case identityID = "identity_id", provider }
    }

    let id: String
    let email: String?
    let identities: [Identity]?
    let createdAt: String?
    let confirmationSentAt: String?
    /// From Google.
    let metadata: Metadata?

    struct Metadata: Decodable, Equatable, Sendable {
        let fullName: String?
        let name: String?
        let avatarURL: String?
        let picture: String?

        private enum CodingKeys: String, CodingKey { case fullName = "full_name", name, avatarURL = "avatar_url", picture }

        /// Never fails: a person can't be kept out by an odd name.
        init(from decoder: any Decoder) throws {
            let values = try? decoder.container(keyedBy: CodingKeys.self)
            func text(_ key: CodingKeys) -> String? { (try? values?.decodeIfPresent(String.self, forKey: key)) ?? nil }
            fullName = text(.fullName)
            name = text(.name)
            avatarURL = text(.avatarURL)
            picture = text(.picture)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, email, identities, createdAt = "created_at", confirmationSentAt = "confirmation_sent_at", metadata = "user_metadata"
    }

    /// Connected Google accounts, oldest first: two for the moment one takes the other's place.
    var googleIDs: [String] { (identities ?? []).filter { $0.provider == "google" }.compactMap(\.identityID) }
    var hasGoogle: Bool { (identities ?? []).contains { $0.provider == "google" } }
    var hasPassword: Bool { (identities ?? []).contains { $0.provider == "email" } }

    var givenName: String? { [metadata?.fullName, metadata?.name].compactMap { $0 }.first { !$0.isEmpty } }

    /// Google's picture, as 0.54.0 and 0.55.0 took it. Only to find it again and remove it (0.56.0).
    var photoURL: URL? {
        guard let text = [metadata?.avatarURL, metadata?.picture].compactMap({ $0 }).first(where: { !$0.isEmpty }),
              let url = URL(string: text), url.scheme == "https", let host = url.host, host.hasSuffix(".googleusercontent.com") else { return nil }
        guard let cut = text.range(of: "=s", options: .backwards), text[cut.upperBound...].allSatisfy({ $0.isNumber || $0 == "-" || $0 == "c" }) else { return url }
        return URL(string: String(text[..<cut.lowerBound]) + "=s600-c")
    }

    // MARK: Signing up

    /// The server answers as if all were well, only without a way to sign in.
    var isTaken: Bool { identities?.isEmpty == true }

    /// False: this address signed up before without typing the code. The password typed then would count.
    var isNew: Bool {
        guard let made = createdAt.flatMap(ServerDate.read), let sent = confirmationSentAt.flatMap(ServerDate.read) else { return false }
        return abs(sent.timeIntervalSince(made)) < 10
    }
}

enum ServerDate {
    /// "2026-12-25T03:40:12.123456Z" and "2026-12-25T03:40:12.123456+00:00", with any number of digits.
    static func read(_ text: String) -> Date? {
        var plain = text
        if let dot = plain.firstIndex(of: ".") {
            let end = plain[plain.index(after: dot)...].firstIndex { !$0.isNumber } ?? plain.endIndex
            plain.removeSubrange(dot..<end)
        }
        return ISO8601DateFormatter().date(from: plain)
    }
}

struct ServerPart: Decodable, Equatable, Sendable {
    let name: String
    let data: String
    let number: Int
}

struct ServerPartName: Decodable, Equatable, Sendable {
    let name: String
    let number: Int
}

struct ServerLibrary: Decodable, Equatable, Sendable {
    let syncs: Bool
    let number: Int
}

struct ServerQueueAge: Decodable, Equatable, Sendable {
    let device: String
    let started: Int
}

struct ServerQueue: Decodable, Equatable, Sendable {
    let device: String
    let started: Int
    let version: UUID
    let data: String
    let place: String
}
