import Foundation

/// One request to Vela's server: Supabase's sign-in (`/auth/v1`) and the library's tables (`/rest/v1`).
struct ServerCall: Equatable, Sendable {
    enum Code: String, Sendable {
        /// A new account, a forgotten password, a new address.
        case signup, recovery
        case newEmail = "email_change"
    }

    var method = "POST"
    var path: String
    var query: [URLQueryItem] = []
    var body: [String: Value]?
    /// With the person's own key.
    var isSignedIn = false

    enum Value: Equatable, Sendable, Encodable {
        case text(String)
        case yes
        case null
        case list([[String: Value]])

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case let .text(text): try container.encode(text)
            case .yes: try container.encode(true)
            case .null: try container.encodeNil()
            case let .list(list): try container.encode(list)
            }
        }
    }

    func bodyData() throws -> Data? {
        guard let body else { return nil }
        return try JSONEncoder().encode(body)
    }

    func url(on server: URL) -> URL? {
        var parts = URLComponents(url: server.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            parts?.queryItems = query
            // A plus would be read as a space.
            let safe = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            parts?.percentEncodedQuery = safe
        }
        return parts?.url
    }

    // MARK: Signing in

    static func signUp(email: String, password: String) -> ServerCall {
        ServerCall(path: "auth/v1/signup", body: ["email": .text(email), "password": .text(password)])
    }

    static func signIn(email: String, password: String) -> ServerCall {
        token("password", ["email": .text(email), "password": .text(password)])
    }

    static func refresh(_ token: String) -> ServerCall {
        self.token("refresh_token", ["refresh_token": .text(token)])
    }

    /// `connecting`: to the account that is signed in.
    static func google(idToken: String, accessToken: String?, nonce: String, connecting: Bool) -> ServerCall {
        var body: [String: Value] = ["provider": .text("google"), "id_token": .text(idToken), "nonce": .text(nonce)]
        if let accessToken { body["access_token"] = .text(accessToken) }
        if connecting { body["link_identity"] = .yes }
        var call = token("id_token", body)
        call.isSignedIn = connecting
        return call
    }

    private static func token(_ grant: String, _ body: [String: Value]) -> ServerCall {
        ServerCall(path: "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: grant)], body: body)
    }

    static func check(_ code: String, for kind: Code, email: String) -> ServerCall {
        ServerCall(path: "auth/v1/verify", body: ["type": .text(kind.rawValue), "email": .text(email), "token": .text(code)])
    }

    static func forgotPassword(email: String) -> ServerCall {
        ServerCall(path: "auth/v1/recover", body: ["email": .text(email)])
    }

    /// Not for a new address: that is asked for again.
    static func sendAgain(_ kind: Code, email: String) -> ServerCall {
        kind == .recovery ? forgotPassword(email: email)
            : ServerCall(path: "auth/v1/resend", body: ["type": .text(kind.rawValue), "email": .text(email)])
    }

    // MARK: The account

    static let person = ServerCall(method: "GET", path: "auth/v1/user", isSignedIn: true)

    static func newPassword(_ password: String) -> ServerCall {
        ServerCall(method: "PUT", path: "auth/v1/user", body: ["password": .text(password)], isSignedIn: true)
    }

    static func newEmail(_ email: String) -> ServerCall {
        ServerCall(method: "PUT", path: "auth/v1/user", body: ["email": .text(email)], isSignedIn: true)
    }

    static func disconnect(_ identity: String) -> ServerCall {
        ServerCall(method: "DELETE", path: "auth/v1/user/identities/\(identity)", isSignedIn: true)
    }

    /// true or false; with true, the server lets Google go.
    static let opensWithPassword = ServerCall(path: "rest/v1/rpc/opens_with_password", body: [:], isSignedIn: true)

    /// This iPhone only.
    static let signOut = ServerCall(path: "auth/v1/logout", query: [URLQueryItem(name: "scope", value: "local")], isSignedIn: true)

    static let deleteAccount = ServerCall(path: "rest/v1/rpc/delete_account", body: [:], isSignedIn: true)

    // MARK: The library

    /// Whether the account syncs, and its library's number: it goes up with every save (`Server/sync.sql`).
    static let syncLibrary = ServerCall(method: "GET", path: "rest/v1/libraries",
                                        query: [URLQueryItem(name: "select", value: "syncs,number")], isSignedIn: true)

    /// Switches the account over to syncing (0.58.0). Versions before that save nothing to it from then on.
    static let startSyncing = ServerCall(path: "rest/v1/rpc/start_syncing", body: [:], isSignedIn: true)

    /// All of them are saved, or none. nil as data: the part is taken away. `on`: the number it was made from; the server
    /// answers null if it has a newer one.
    static func sync(_ parts: [(name: String, data: String?, on: Int)], device: UUID) -> ServerCall {
        ServerCall(path: "rest/v1/rpc/sync_parts", body: [
            "device": .text(device.uuidString.lowercased()),
            "parts": .list(parts.map { ["name": .text($0.name), "data": $0.data.map(Value.text) ?? Value.null, "on": .text(String($0.on))] }),
        ], isSignedIn: true)
    }

    /// The server gives at most this many rows at once.
    static let rowsAtOnce = 1000

    static func partNames(from start: Int) -> ServerCall {
        ServerCall(method: "GET", path: "rest/v1/library_parts",
                   query: [URLQueryItem(name: "select", value: "name,number"), URLQueryItem(name: "order", value: "name"),
                           URLQueryItem(name: "limit", value: String(rowsAtOnce)), URLQueryItem(name: "offset", value: String(start))],
                   isSignedIn: true)
    }

    static func parts(_ names: [String]) -> ServerCall {
        let list = names.map { "\"\($0)\"" }.joined(separator: ",")
        return ServerCall(method: "GET", path: "rest/v1/library_parts",
                          query: [URLQueryItem(name: "select", value: "name,data,number"), URLQueryItem(name: "name", value: "in.(\(list))")],
                          isSignedIn: true)
    }

    // MARK: The queue (0.59.0, `Server/queue.sql`)

    static let queue = queue(selecting: "device,started,version,data,place")
    /// Whether it is newer than the one here, without its songs.
    static let queueAge = queue(selecting: "device,started")

    private static func queue(selecting columns: String) -> ServerCall {
        ServerCall(method: "GET", path: "rest/v1/queues", query: [URLQueryItem(name: "select", value: columns)], isSignedIn: true)
    }

    /// `data` nil: the songs are the same, only the place is another.
    static func saveQueue(device: String, started: Int, version: UUID, data: String?, place: String) -> ServerCall {
        ServerCall(path: "rest/v1/rpc/save_queue", body: [
            "device": .text(device), "started": .text(String(started)), "version": .text(version.uuidString.lowercased()),
            "data": data.map(Value.text) ?? .null, "place": .text(place),
        ], isSignedIn: true)
    }
}
