import Foundation

/// Google's own sign-in page for an installed app: Vela gets a code, and for it Google's word on who this is.
/// https://developers.google.com/identity/protocols/oauth2/native-app
struct GoogleSignIn: Equatable, Sendable {
    /// "123-abc.apps.googleusercontent.com"
    let clientID: String
    /// Random, one time only; the page gets the hash of the first two.
    let verifier: String
    let nonce: String
    let state: String

    static let suffix = ".apps.googleusercontent.com"
    static let isStandIn = UserDefaults.standard.bool(forKey: "GOOGLE_STAND_IN")
    static let tokenURL = URL(string: isStandIn ? "http://127.0.0.1:8787/google/token" : "https://oauth2.googleapis.com/token")!

    /// Only this app gets the answer.
    var scheme: String { "com.googleusercontent.apps." + clientID.dropLast(Self.suffix.count) }
    var redirect: String { scheme + ":/oauth2redirect" }

    init?(clientID: String, verifier: String, nonce: String, state: String) {
        guard clientID.hasSuffix(Self.suffix), clientID.count > Self.suffix.count else { return nil }
        self.clientID = clientID
        self.verifier = verifier
        self.nonce = nonce
        self.state = state
    }

    /// `sha256`: made by the app; there is none in plain Swift.
    func page(sha256: (Data) -> Data) -> URL? {
        var parts = URLComponents(string: Self.isStandIn ? "http://127.0.0.1:8787/google/auth" : "https://accounts.google.com/o/oauth2/v2/auth")
        parts?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: Self.webBase64(sha256(Data(verifier.utf8)))),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            // The server compares it with the nonce it is given.
            URLQueryItem(name: "nonce", value: sha256(Data(nonce.utf8)).map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()),
            URLQueryItem(name: "state", value: state),
            // Several accounts on the iPhone: Google asks which one.
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        return parts?.url
    }

    /// The code in Google's answer; nil: refused, or not an answer to this page.
    func code(in answer: URL) -> String? {
        let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state, let code = value("code"), !code.isEmpty else { return nil }
        return code
    }

    func tokenBody(code: String) -> Data {
        let fields = [("client_id", clientID), ("code", code), ("code_verifier", verifier),
                      ("grant_type", "authorization_code"), ("redirect_uri", redirect)]
        return Data(fields.map { "\($0)=\(Self.form($1))" }.joined(separator: "&").utf8)
    }

    struct Tokens: Decodable, Equatable, Sendable {
        let idToken: String
        let accessToken: String?

        private enum CodingKeys: String, CodingKey { case idToken = "id_token", accessToken = "access_token" }
    }

    static func webBase64(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func form(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }
}
