import Foundation
import Testing
@testable import AccountLogic

@Suite("Asking the server")
struct ServerCallTests {
    private let server = URL(string: "https://abc.supabase.co")!

    private func body(_ call: ServerCall) throws -> NSDictionary {
        let data = try #require(try call.bodyData())
        return try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    @Test func signingIn() throws {
        let call = ServerCall.signIn(email: "a@b.cc", password: "pass word")
        #expect(call.url(on: server)?.absoluteString == "https://abc.supabase.co/auth/v1/token?grant_type=password")
        #expect(call.method == "POST")
        #expect(!call.isSignedIn)
        #expect(try body(call) == ["email": "a@b.cc", "password": "pass word"])
        #expect(ServerCall.refresh("r1").url(on: server)?.query == "grant_type=refresh_token")
        #expect(ServerCall.signOut.url(on: server)?.absoluteString == "https://abc.supabase.co/auth/v1/logout?scope=local")
    }

    @Test func codes() throws {
        #expect(try body(.check("481923", for: .newEmail, email: "n@b.cc")) == ["type": "email_change", "email": "n@b.cc", "token": "481923"])
        #expect(try body(.sendAgain(.signup, email: "a@b.cc")) == ["type": "signup", "email": "a@b.cc"])
        #expect(ServerCall.sendAgain(.recovery, email: "a@b.cc") == .forgotPassword(email: "a@b.cc"))
    }

    @Test func google() throws {
        let new = ServerCall.google(idToken: "i", accessToken: nil, nonce: "n", connecting: false)
        #expect(try body(new) == ["provider": "google", "id_token": "i", "nonce": "n"])
        #expect(!new.isSignedIn)
        let connecting = ServerCall.google(idToken: "i", accessToken: "a", nonce: "n", connecting: true)
        #expect(try body(connecting)["link_identity"] as? Bool == true)
        #expect(try body(connecting)["access_token"] as? String == "a")
        #expect(connecting.isSignedIn)
    }

    @Test func saving() throws {
        let device = UUID()
        let call = ServerCall.sync([(name: "liked", data: "abc", on: 7), (name: "cover:1", data: nil, on: 0)], device: device)
        let sent = try body(call)
        #expect(sent["device"] as? String == device.uuidString.lowercased())
        let parts = try #require(sent["parts"] as? [NSDictionary])
        #expect(parts[0] == ["name": "liked", "data": "abc", "on": "7"])
        // Really there and null: the server takes the part away.
        #expect(parts[1]["data"] is NSNull)
        #expect(try body(.deleteAccount).count == 0)
        #expect(try body(.opensWithPassword).count == 0)
        #expect(ServerCall.opensWithPassword.isSignedIn)
    }

    @Test func reading() {
        let url = ServerCall.parts(["liked", "playlist:1f"]).url(on: server)?.absoluteString.removingPercentEncoding
        #expect(url == "https://abc.supabase.co/rest/v1/library_parts?select=name,data,number&name=in.(\"liked\",\"playlist:1f\")")
        #expect(ServerCall.partNames(from: 1000).url(on: server)?.query?.contains("offset=1000") == true)
        #expect(ServerCall.parts([]).method == "GET")
        #expect(ServerCall.syncLibrary.url(on: server)?.query?.removingPercentEncoding == "select=syncs,number")
    }
}

@Suite("The server's answers")
struct ServerAnswerTests {
    private func person(_ json: String) throws -> ServerPerson { try JSONDecoder().decode(ServerPerson.self, from: Data(json.utf8)) }

    @Test func session() throws {
        let json = """
        {"access_token":"a","token_type":"bearer","expires_in":3600,"expires_at":1800000000,"refresh_token":"r",
        "user":{"id":"u1","aud":"authenticated","email":"mara@example.com","phone":"",
        "identities":[{"identity_id":"e1","id":"u1","provider":"email"},{"identity_id":"g1","id":"77","provider":"google"}],
        "user_metadata":{"full_name":"Mara Lind","avatar_url":"https://lh3.googleusercontent.com/a/xyz=s96-c","email_verified":true},
        "created_at":"2026-12-25T03:40:12.123456Z"}}
        """
        let session = try JSONDecoder().decode(ServerSession.self, from: Data(json.utf8))
        #expect(session.accessToken == "a" && session.refreshToken == "r" && session.expiresIn == 3600)
        #expect(session.user.googleIDs == ["g1"])
        #expect(session.user.hasGoogle && session.user.hasPassword)
        #expect(session.user.givenName == "Mara Lind")
        #expect(session.user.photoURL?.absoluteString == "https://lh3.googleusercontent.com/a/xyz=s600-c")
    }

    @Test func oddPeople() throws {
        let bare = try person(#"{"id":"u"}"#)
        #expect(bare.email == nil && !bare.hasGoogle && !bare.hasPassword && bare.photoURL == nil && bare.givenName == nil)
        #expect(!bare.isTaken)
        #expect(try person(#"{"id":"u","user_metadata":{"full_name":7,"name":"Bo"}}"#).givenName == "Bo")
        // Only from Google, and only over https.
        #expect(try person(#"{"id":"u","user_metadata":{"avatar_url":"https://evil.example/a.jpg"}}"#).photoURL == nil)
        #expect(try person(#"{"id":"u","user_metadata":{"picture":"http://lh3.googleusercontent.com/a"}}"#).photoURL == nil)
        #expect(try person(#"{"id":"u","user_metadata":{"picture":"https://lh3.googleusercontent.com/a"}}"#).photoURL != nil)
    }

    @Test func signingUp() throws {
        #expect(try person(#"{"id":"u","identities":[]}"#).isTaken)
        let new = try person(#"{"id":"u","identities":[{"provider":"email"}],"created_at":"2026-12-25T03:40:12.12Z","confirmation_sent_at":"2026-12-25T03:40:12.987654Z"}"#)
        #expect(!new.isTaken && new.isNew)
        let again = try person(#"{"id":"u","identities":[{"provider":"email"}],"created_at":"2026-12-24T03:40:12Z","confirmation_sent_at":"2026-12-25T03:40:12.987654Z"}"#)
        #expect(!again.isNew)
        // Not sure: the password is set once more, which does no harm.
        #expect(try !person(#"{"id":"u"}"#).isNew)
    }

    @Test func dates() {
        #expect(ServerDate.read("2026-12-25T00:00:00Z") == ServerDate.read("2026-12-25T00:00:00.123456+00:00"))
        #expect(ServerDate.read("2026-12-25T01:00:00+01:00") == ServerDate.read("2026-12-25T00:00:00Z"))
        #expect(ServerDate.read("today") == nil)
    }

    @Test func problems() {
        func read(_ status: Int, _ json: String) -> ServerProblem { .read(status: status, Data(json.utf8)) }
        #expect(read(400, #"{"code":"invalid_credentials","message":"Invalid login credentials"}"#) == .wrongPassword)
        // The older form: the number is the status.
        #expect(read(400, #"{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}"#) == .wrongPassword)
        #expect(read(422, #"{"code":"email_exists","message":"x"}"#) == .emailTaken)
        #expect(read(403, #"{"code":"otp_expired","message":"Token has expired or is invalid"}"#) == .badCode)
        #expect(read(429, #"{"code":"over_email_send_rate_limit","message":"For security purposes, you can only request this after 42 seconds."}"#) == .codeJustSent(42))
        #expect(read(429, #"{"code":"over_email_send_rate_limit","message":"email rate limit exceeded"}"#) == .tooManyCodes)
        #expect(read(422, #"{"code":"identity_already_exists","message":"Identity is already linked to another user"}"#) == .googleTaken)
        #expect(read(422, #"{"code":"identity_already_exists","message":"Identity is already linked"}"#) == .googleConnected)
        #expect(read(400, #"{"code":"refresh_token_not_found","message":"Invalid Refresh Token: Refresh Token Not Found"}"#) == .signedOut)
        #expect(read(400, #"{"error":"invalid_grant","error_description":"Invalid Refresh Token: Already Used"}"#) == .signedOut)
        #expect(read(401, #"{"code":"PGRST303","message":"JWT expired","details":null,"hint":null}"#) == .keyExpired)
        #expect(read(400, #"{"code":"P0001","message":"other_device","details":null,"hint":null}"#) == .otherDevice)
        #expect(read(400, #"{"code":"P0001","message":"too_big"}"#) == .tooBig)
        #expect(read(409, #"{"code":"23503","message":"violates foreign key constraint"}"#) == .signedOut)
        #expect(read(503, "<html>") == .other(status: 503, ""))
        #expect(read(500, #"{"message":"boom"}"#) == .other(status: 500, "boom"))
    }
}

@Suite("Google's page")
struct GoogleSignInTests {
    private let google = GoogleSignIn(clientID: "12-ab.apps.googleusercontent.com", verifier: "v", nonce: "n", state: "s")!

    @Test func page() throws {
        #expect(google.scheme == "com.googleusercontent.apps.12-ab")
        let url = try #require(google.page(sha256: { Data([0x0a, 0xff, 0xfe]) + $0 }))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(url.host == "accounts.google.com")
        #expect(value("redirect_uri") == "com.googleusercontent.apps.12-ab:/oauth2redirect")
        #expect(value("scope") == "openid email profile")
        #expect(value("code_challenge") == "Cv_-dg")
        #expect(value("nonce") == "0afffe6e")
        #expect(GoogleSignIn(clientID: "", verifier: "", nonce: "", state: "") == nil)
        #expect(GoogleSignIn(clientID: ".apps.googleusercontent.com", verifier: "", nonce: "", state: "") == nil)
    }

    @Test func answer() throws {
        func code(_ query: String) -> String? {
            URL(string: "com.googleusercontent.apps.12-ab:/oauth2redirect?" + query).flatMap { google.code(in: $0) }
        }
        #expect(code("state=s&code=4%2F0A&scope=email") == "4/0A")
        #expect(code("state=other&code=4") == nil)
        #expect(code("state=s&error=access_denied") == nil)
        #expect(code("code=4") == nil)
    }

    @Test func tokens() throws {
        #expect(String(decoding: google.tokenBody(code: "4/0A"), as: UTF8.self)
            == "client_id=12-ab.apps.googleusercontent.com&code=4%2F0A&code_verifier=v&grant_type=authorization_code&redirect_uri=com.googleusercontent.apps.12-ab%3A%2Foauth2redirect")
        let tokens = try JSONDecoder().decode(GoogleSignIn.Tokens.self, from: Data(#"{"id_token":"i","access_token":"a","expires_in":3599}"#.utf8))
        #expect(tokens.idToken == "i" && tokens.accessToken == "a")
    }
}
