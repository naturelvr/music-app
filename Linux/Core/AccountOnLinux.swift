// What the iPhone's account files (`Sources/Account`) expect and Linux doesn't have.
import CVela
import Foundation
import Glibc

/// What signing in needs, from `server.conf` on this laptop (`Linux/server.sh`, LINUX.md 26). Set once, before anything asks.
enum ServerDetails {
    nonisolated(unsafe) private(set) static var values: [String: String] = [:]

    static func read(_ path: String) {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { values[parts[0]] = parts[1] }
        }
    }

    /// Without them there is no account, and Vela works as before.
    static var areHere: Bool { values["VELA_SERVER_URL"] != nil && values["VELA_SERVER_KEY"] != nil }
}

/// The iPhone's build has them in the app's own list.
struct Bundle {
    static let main = Bundle()
    var infoDictionary: [String: Any]? {
        ["VelaServerURL": ServerDetails.values["VELA_SERVER_URL"] ?? "", "VelaServerKey": ServerDetails.values["VELA_SERVER_KEY"] ?? ""]
    }

    func object(forInfoDictionaryKey key: String) -> Any? { infoDictionary?[key] }
}

/// Foundation on Linux never waits for a connection, and has nothing to set there.
extension URLSessionConfiguration {
    var waitsForConnectivity: Bool {
        get { false }
        set {}
    }
}

/// `AccountForms` writes into the debug screen's log.
@MainActor
enum AppModel {
    @MainActor struct Shared { let metrics = Metrics() }
    static let shared = Shared()
}

extension Metrics {
    func recordQueueEvent(_ line: String) { Log.write(line) }
}

// MARK: The keys

typealias OSStatus = Int32
let errSecSuccess: OSStatus = 0
let errSecParam: OSStatus = -50

/// As in `Sources/Account/AccountKeys.swift`, in GNOME's keyring instead of the iPhone's Keychain.
struct AccountKeys: Codable, Equatable, Sendable {
    var access: String
    var refresh: String
    var expires: Date

    init(_ session: ServerSession, now: Date = Date()) {
        access = session.accessToken
        refresh = session.refreshToken
        expires = now.addingTimeInterval(Double(session.expiresIn))
    }

    enum Read {
        case keys(AccountKeys), missing
        /// The keyring is locked, or there is none.
        case locked(OSStatus)
    }

    static func read() -> Read {
        var secret: UnsafeMutablePointer<CChar>?
        let status = laptop_keyring_read(&secret)
        guard status == 0, let secret else { return status == 2 ? .locked(status) : .missing }
        defer { laptop_keyring_free(secret) }
        return (try? JSONDecoder().decode(AccountKeys.self, from: Data(String(cString: secret).utf8))).map { .keys($0) } ?? .missing
    }

    @discardableResult
    func save() -> OSStatus {
        guard let data = try? JSONEncoder().encode(self) else { return errSecParam }
        return String(decoding: data, as: UTF8.self).withCString { laptop_keyring_save($0) }
    }

    static func remove() { _ = laptop_keyring_remove() }
}

// MARK: Problems

/// What went wrong while signing in, in red, and what to do about it (`Sources/UI/Account/AccountStrings.swift`).
enum AccountStrings {
    static let emailFirst = "Type your email first."

    static func problem(_ problem: ServerProblem) -> (red: String, rest: String?) {
        switch problem {
        case .offline: ("No connection.", "Try again when there is one.")
        case .wrongPassword: ("That email and password don’t match.", "Check both, or set a new password.")
        case .emailTaken: ("There is already an account with this email.", nil)
        case .badEmail: ("No code can be sent to this email.", "Check how it’s spelled.")
        case .badPassword: ("This password is too easy to guess.", nil)
        case .badCode: ("That code is wrong or too old.", nil)
        case let .codeJustSent(seconds): ("A code was sent just now. Try again in \(AccountRules.clock(seconds)).", nil)
        case .tooManyCodes: ("Too many codes were sent.", "Try again in an hour.")
        case .tooManyTries: ("Too many tries.", "Wait a few minutes.")
        case .signUpClosed: ("Vela takes no new accounts right now.", nil)
        case .googleTaken: ("This Google account has a Vela account of its own.", nil)
        case .signedOut: ("You’re signed out.", "Sign in again.")
        case .notConfirmed, .samePassword, .googleConnected, .keyExpired, .otherDevice, .tooBig, .other:
            ("That didn’t work.", "Try again in a moment.")
        }
    }
}

// MARK: Google

/// Google's sign-in page in the laptop's own browser. It comes back to an address on this laptop, which only Vela listens to.
@MainActor
enum GooglePage {
    struct Proof: Sendable {
        let idToken: String
        let accessToken: String?
        let nonce: String
    }

    /// Opens an address in the browser. Set at the start.
    static var open: (URL) -> Void = { _ in }
    private static var door: Door?
    private(set) static var page: URL?

    /// "Open it again"
    static func openAgain() { if let page { open(page) } }

    /// Back: nobody waits for the answer any more.
    static func stop() {
        door?.close()
        door = nil
        page = nil
    }

    /// nil: not signed in there, or gone back.
    static func ask() async throws(ServerProblem) -> Proof? {
        stop()
        let id = ServerDetails.values["VELA_GOOGLE_ID"] ?? ""
        guard let google = GoogleSignIn(clientID: id, verifier: random(), nonce: random(), state: random()), let door = Door() else {
            throw .other(status: 0, "no Google ID, or no free port")
        }
        // The rules are the iPhone's; only the way back is another one.
        let redirect = "http://127.0.0.1:\(door.port)"
        guard let plain = google.page(sha256: sha256), var parts = URLComponents(url: plain, resolvingAgainstBaseURL: false) else {
            throw .other(status: 0, "no address for Google's page")
        }
        parts.queryItems = parts.queryItems?.map { $0.name == "redirect_uri" ? URLQueryItem(name: $0.name, value: redirect) : $0 }
        // Qt gives "%20" to the browser as a plain space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "%20", with: "+")
        guard let page = parts.url else { throw .other(status: 0, "no address for Google's page") }
        self.door = door
        self.page = page
        open(page)
        let answer = await door.answer { google.code(in: $0) != nil }
        guard self.door === door else { return nil }
        stop()
        guard let code = answer.flatMap({ google.code(in: $0) }) else { return nil }

        var request = URLRequest(url: GoogleSignIn.tokenURL)
        request.httpMethod = "POST"
        var body = URLComponents()
        body.queryItems = [("client_id", id), ("client_secret", ServerDetails.values["VELA_GOOGLE_SECRET"] ?? ""), ("code", code),
                           ("code_verifier", google.verifier), ("grant_type", "authorization_code"), ("redirect_uri", redirect)]
            .filter { !$0.1.isEmpty }.map { URLQueryItem(name: $0.0, value: $0.1) }
        // A plus would be read as a space.
        request.httpBody = body.percentEncodedQuery.map { Data($0.replacingOccurrences(of: "+", with: "%2B").utf8) }
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let (data, status) = try await AccountServer.load(request)
        guard status == 200, let tokens = try? JSONDecoder().decode(GoogleSignIn.Tokens.self, from: data) else {
            throw .other(status: status, "Google gave no token")
        }
        return Proof(idToken: tokens.idToken, accessToken: tokens.accessToken, nonce: google.nonce)
    }

    private static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return GoogleSignIn.webBase64(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    private static func sha256(_ data: Data) -> Data {
        var out = [UInt8](repeating: 0, count: 32)
        data.withUnsafeBytes { laptop_sha256($0.bindMemory(to: UInt8.self).baseAddress, Int64(data.count), &out) }
        return Data(out)
    }
}

/// Listens on this laptop for the browser to come back, at a port nobody uses.
final class Door: @unchecked Sendable {
    let port: UInt16
    private let handle: Int32
    private let lock = NSLock()
    private var isClosed = false

    init?() {
        let handle = socket(AF_INET, Int32(SOCK_STREAM.rawValue) | Int32(SOCK_CLOEXEC.rawValue), 0)
        guard handle >= 0 else { return nil }
        var place = sockaddr_in()
        place.sin_family = sa_family_t(AF_INET)
        place.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isOpen = withUnsafeMutablePointer(to: &place) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(handle, $0, size) == 0 && listen(handle, 8) == 0 && getsockname(handle, $0, &size) == 0
            }
        }
        guard isOpen else {
            Glibc.close(handle)
            return nil
        }
        self.handle = handle
        port = UInt16(bigEndian: place.sin_port)
    }

    func close() { lock.withLock { isClosed = true } }

    /// The first address asked for that `isRight`, or that says no. nil: closed, or nobody came for 15 minutes.
    func answer(_ isRight: @escaping @Sendable (URL) -> Bool) async -> URL? {
        await withCheckedContinuation { continuation in
            Thread.detachNewThread { [self] in
                let end = Date().addingTimeInterval(15 * 60)
                var found: URL?
                while found == nil, Date() < end, !lock.withLock({ isClosed }) {
                    var wait = pollfd(fd: handle, events: Int16(POLLIN), revents: 0)
                    guard poll(&wait, 1, 200) > 0 else { continue }
                    let caller = accept(handle, nil, nil)
                    guard caller >= 0 else { continue }
                    if let url = Self.read(caller, port) {
                        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                        let isIn = isRight(url), isOver = isIn || items.contains { $0.name == "error" }
                        Self.reply(caller, isOver ? (isIn ? "You’re signed in" : "You’re not signed in") : nil)
                        if isOver { found = url }
                    }
                    Glibc.close(caller)
                }
                Glibc.close(handle)
                continuation.resume(returning: found)
            }
        }
    }

    /// The address in "GET /?code=… HTTP/1.1".
    private static func read(_ caller: Int32, _ port: UInt16) -> URL? {
        var patience = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(caller, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        var text = Data(), piece = [UInt8](repeating: 0, count: 4096)
        while !text.contains(0x0A), text.count < 16_384 {
            let count = recv(caller, &piece, piece.count, 0)
            guard count > 0 else { return nil }
            text.append(contentsOf: piece[..<count])
        }
        let words = String(decoding: text, as: UTF8.self).split(separator: "\r\n")[0].split(separator: " ")
        guard words.count >= 2, words[0] == "GET" else { return nil }
        return URL(string: "http://127.0.0.1:\(port)" + words[1])
    }

    /// nil: there is no such page (browsers also ask for an icon).
    private static func reply(_ caller: Int32, _ title: String?) {
        let page = title.map { """
            <!doctype html><html lang="en"><meta charset="utf-8"><title>Vela</title>\
            <body style="margin:0;height:100vh;display:grid;place-content:center;text-align:center;background:#000;color:#f4f6f7;font-family:system-ui">\
            <h1 style="margin:0;font-size:27px">\($0)</h1><p style="margin:8px 0;font-size:15px;opacity:.7">You can close this page and go back to Vela.</p></body></html>
            """ } ?? ""
        let head = "HTTP/1.1 \(title == nil ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
        let bytes = Array((head + page).utf8)
        _ = send(caller, bytes, bytes.count, Int32(MSG_NOSIGNAL))
    }
}
