import AuthenticationServices
import CryptoKit
import Foundation
import UIKit
import os

/// Google's sign-in page over Vela (0.54.0). iOS asks first: "Vela" Wants to Use "google.com" to Sign In.
@MainActor
final class GooglePage: NSObject, ASWebAuthenticationPresentationContextProviding {
    /// Google's word on who this is, for Vela's server.
    struct Proof: Sendable {
        let idToken: String
        let accessToken: String?
        let nonce: String
    }

    private static let shared = GooglePage()
    private var open: ASWebAuthenticationSession?
    private var window: ASPresentationAnchor?

    /// nil: closed without choosing an account.
    static func ask() async throws(ServerProblem) -> Proof? {
        let id = Bundle.main.object(forInfoDictionaryKey: "VelaGoogleID") as? String ?? ""
        guard let google = GoogleSignIn(clientID: id, verifier: random(), nonce: random(), state: random()),
              let page = google.page(sha256: { Data(SHA256.hash(data: $0)) }) else {
            throw .other(status: 0, "no Google ID in this build")
        }
        guard let answer = try await shared.show(page, scheme: google.scheme) else { return nil }
        guard let code = google.code(in: answer) else { return nil }

        var request = URLRequest(url: GoogleSignIn.tokenURL)
        request.httpMethod = "POST"
        request.httpBody = google.tokenBody(code: code)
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

    private func show(_ page: URL, scheme: String) async throws(ServerProblem) -> URL? {
        open?.cancel()
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.compactMap(\.keyWindow).first ?? scenes.first?.windows.first else {
            throw .other(status: 0, "no window")
        }
        self.window = window
        let result: Result<URL?, ServerProblem> = await withCheckedContinuation { continuation in
            let answer = Answer(continuation)
            // Sendable: it may be called on any thread.
            let session = ASWebAuthenticationSession(url: page, callback: .customScheme(scheme)) { @Sendable url, error in
                if let url {
                    answer.give(.success(url))
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    answer.give(.success(nil))
                } else {
                    answer.give(.failure(.other(status: 0, error?.localizedDescription ?? "Google's page didn't open")))
                }
            }
            session.presentationContextProvider = self
            open = session
            if !session.start() { answer.give(.failure(.other(status: 0, "Google's page didn't open"))) }
        }
        open = nil
        return try result.get()
    }

    /// iOS may answer twice when the page can't open; only the first counts.
    private final class Answer: Sendable {
        typealias Waiter = CheckedContinuation<Result<URL?, ServerProblem>, Never>
        private let waiter: OSAllocatedUnfairLock<Waiter?>

        init(_ waiter: Waiter) { self.waiter = OSAllocatedUnfairLock(initialState: waiter) }

        func give(_ result: Result<URL?, ServerProblem>) {
            let waiter = waiter.withLock { (stored: inout Waiter?) -> Waiter? in
                defer { stored = nil }
                return stored
            }
            waiter?.resume(returning: result)
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // Set right before the page opens.
        window!
    }
}
