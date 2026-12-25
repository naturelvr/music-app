import Foundation

/// Why the server said no, as far as Vela does something about it.
enum ServerProblem: Error, Equatable, Sendable {
    /// No connection, or it broke off.
    case offline
    case wrongPassword
    /// Another account has this address.
    case emailTaken
    case badEmail
    case badPassword
    case badCode
    /// A code was sent a moment ago; seconds until the next one.
    case codeJustSent(Int)
    /// The mailbox sends no more codes for now.
    case tooManyCodes
    case tooManyTries
    /// The code was never typed.
    case notConfirmed
    /// It is the password already.
    case samePassword
    case signUpClosed
    /// That Google account belongs to another Vela account, or is already connected.
    case googleTaken
    case googleConnected
    /// The person's key is too old: a new one, then once more.
    case keyExpired
    /// The account is gone, or its password was changed on another device.
    case signedOut
    /// The account syncs, and this was asked the way of versions before 0.58.0.
    case otherDevice
    /// Over 40 MB.
    case tooBig
    /// Everything else, for the debug report.
    case other(status: Int, String)

    private struct Answer: Decodable {
        let code: String?
        let errorCode: String?
        let message: String?

        private enum Key: String, CodingKey {
            case code, errorCode = "error_code", msg, message, error, description = "error_description"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            func text(_ key: Key) -> String? { (try? values.decodeIfPresent(String.self, forKey: key)) ?? nil }
            code = text(.code)
            errorCode = text(.errorCode)
            message = text(.description) ?? text(.msg) ?? text(.message) ?? text(.error)
        }
    }

    static func read(status: Int, _ data: Data) -> ServerProblem {
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        let message = answer?.message ?? ""
        switch answer?.errorCode ?? answer?.code ?? "" {
        case "invalid_credentials": return .wrongPassword
        case "email_exists", "user_already_exists": return .emailTaken
        case "email_address_invalid", "email_address_not_authorized": return .badEmail
        case "weak_password": return .badPassword
        case "otp_expired", "otp_disabled": return .badCode
        case "over_email_send_rate_limit":
            // "For security purposes, you can only request this after 42 seconds."
            let number = message.split { !$0.isNumber }.first.flatMap { Int($0) }
            return number.map { .codeJustSent(min($0, 3600)) } ?? .tooManyCodes
        case "over_request_rate_limit": return .tooManyTries
        case "email_not_confirmed", "provider_email_needs_verification": return .notConfirmed
        case "same_password": return .samePassword
        case "signup_disabled", "email_provider_disabled": return .signUpClosed
        case "identity_already_exists": return message.contains("another user") ? .googleTaken : .googleConnected
        case "bad_jwt", "no_authorization", "PGRST301", "PGRST302", "PGRST303": return .keyExpired
        case "refresh_token_not_found", "refresh_token_already_used", "session_not_found", "session_expired", "user_not_found", "user_banned":
            return .signedOut
        default: break
        }
        // From the functions in `Server/vela.sql` and `sync.sql`.
        switch message {
        case "signed_out": return .keyExpired
        case "other_device": return .otherDevice
        case "too_big": return .tooBig
        default: break
        }
        // A library can't be saved for an account that is gone.
        if answer?.code == "23503" { return .signedOut }
        if message.contains("refresh_token_not_found") || message.contains("Invalid Refresh Token") { return .signedOut }
        if status == 429 { return .tooManyTries }
        if status == 401 { return .keyExpired }
        return .other(status: status, String((message.isEmpty ? answer?.code ?? "" : message).prefix(200)))
    }
}
