import Foundation

/// Talks to Vela's server (0.54.0, `Server/SETUP.md`). Keeps the person's keys and gets new ones when they are old.
actor AccountServer {
    static let shared = AccountServer()

    private let address: URL?
    private let appKey: String
    private let session: URLSession
    private var keys: AccountKeys?
    /// False: a new password comes first; closing Vela before it starts again.
    private var isKept = true
    private var refreshing: Task<Result<AccountKeys, ServerProblem>, Never>?
    /// Debug report.
    private(set) var note = "not asked yet"

    /// Both are put in when Vela is built; they aren't in the project, which is public.
    private init() {
        let info = Bundle.main.infoDictionary
        address = (info?["VelaServerURL"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        appKey = info?["VelaServerKey"] as? String ?? ""
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 30
        settings.waitsForConnectivity = false
        session = URLSession(configuration: settings)
    }

    // MARK: Keys

    /// `isKept` false: only until Vela is closed, or `keep()`.
    func take(_ new: ServerSession, isKept: Bool = true) {
        keys = AccountKeys(new)
        self.isKept = isKept
        if isKept { store() }
    }

    func keep() {
        isKept = true
        store()
    }

    func forget() {
        keys = nil
        isKept = true
        AccountKeys.remove()
    }

    /// Signs this iPhone out. The keys are gone here at once, whatever the server says.
    func signOut() async {
        var old = keys
        if old == nil, case let .keys(saved) = AccountKeys.read() { old = saved }
        forget()
        guard var last = old else { return }
        if last.expires < Date().addingTimeInterval(60) {
            guard let data = try? await ask(.refresh(last.refresh), key: nil),
                  let new = try? JSONDecoder().decode(ServerSession.self, from: data) else { return }
            last = AccountKeys(new)
        }
        _ = try? await ask(.signOut, key: last.access)
    }

    private func store() {
        guard let status = keys?.save(), status != errSecSuccess else { return }
        note = "keys not kept (\(status))"
    }

    private func freshKeys() async throws(ServerProblem) -> AccountKeys {
        if keys == nil {
            switch AccountKeys.read() {
            case let .keys(saved): keys = saved
            case .missing: throw .signedOut
            case let .locked(status):
                note = "keys can't be read (\(status))"
                throw .other(status: 0, "keychain \(status)")
            }
        }
        guard let keys else { throw .signedOut }
        return keys.expires > Date().addingTimeInterval(60) ? keys : try await renew()
    }

    /// One at a time: each old key works once.
    private func renew() async throws(ServerProblem) -> AccountKeys {
        if let refreshing { return try await refreshing.value.get() }
        guard let old = keys else { throw .signedOut }
        let task = Task { await self.askForKeys(old) }
        refreshing = task
        let result = await task.value
        refreshing = nil
        return try result.get()
    }

    private func askForKeys(_ old: AccountKeys) async -> Result<AccountKeys, ServerProblem> {
        do throws(ServerProblem) {
            let data = try await ask(.refresh(old.refresh), key: nil)
            guard let new = try? JSONDecoder().decode(ServerSession.self, from: data) else {
                return .failure(.other(status: 200, "no keys in the answer"))
            }
            // Signed out, or in as someone else, in the meantime.
            guard keys == old else { return .failure(.signedOut) }
            let fresh = AccountKeys(new)
            keys = fresh
            if isKept { store() }
            return .success(fresh)
        } catch {
            return .failure(error)
        }
    }

    // MARK: The live line (0.58.0)

    nonisolated var lineAddress: URL? {
        guard let address, var parts = URLComponents(url: address, resolvingAgainstBaseURL: false) else { return nil }
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        parts.path = "/realtime/v1/websocket"
        parts.queryItems = [URLQueryItem(name: "apikey", value: appKey), URLQueryItem(name: "vsn", value: "1.0.0")]
        return parts.url
    }

    /// Nil: there is none now.
    func lineKey() async -> (access: String, expires: Date)? {
        (try? await freshKeys()).map { (access: $0.access, expires: $0.expires) }
    }

    // MARK: Asking

    @discardableResult
    func send(_ call: ServerCall) async throws(ServerProblem) -> Data {
        guard call.isSignedIn else { return try await ask(call, key: nil) }
        let key = try await freshKeys().access
        do throws(ServerProblem) {
            return try await ask(call, key: key)
        } catch {
            guard error == .keyExpired else { throw error }
        }
        // The clock of the iPhone may be wrong: once more with a new one.
        let new = try await renew().access
        do throws(ServerProblem) {
            return try await ask(call, key: new)
        } catch {
            throw error == .keyExpired ? .signedOut : error
        }
    }

    func send<Answer: Decodable & Sendable>(_ call: ServerCall, for type: Answer.Type) async throws(ServerProblem) -> Answer {
        let data = try await send(call)
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw .other(status: 200, "unexpected answer to \(call.path)")
        }
    }

    private func ask(_ call: ServerCall, key: String?) async throws(ServerProblem) -> Data {
        guard let address, let url = call.url(on: address) else { throw .other(status: 0, "no server in this build") }
        var request = URLRequest(url: url)
        request.httpMethod = call.method
        request.setValue(appKey, forHTTPHeaderField: "apikey")
        // Problems come with a name.
        request.setValue("2024-01-01", forHTTPHeaderField: "X-Supabase-Api-Version")
        if let key { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        if let body = try? call.bodyData() {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, status) = try await Self.load(request, in: session)
        guard (200..<300).contains(status) else {
            let problem = ServerProblem.read(status: status, data)
            note = "\(call.path): \(status) \(problem)"
            throw problem
        }
        note = "\(call.path): \(status)"
        return data
    }

    static func load(_ request: URLRequest, in session: URLSession = .shared) async throws(ServerProblem) -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            switch (error as? URLError)?.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
                throw .offline
            default:
                throw .other(status: 0, error.localizedDescription)
            }
        }
    }
}
