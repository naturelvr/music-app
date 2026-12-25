import Foundation
import Testing
@testable import AccountLogic

@Suite("Email, password and code")
struct AccountRulesTests {
    @Test func emails() {
        #expect(AccountRules.email(" Mara@Example.com ") == "mara@example.com")
        #expect(AccountRules.email("a.b+c@mail.example.co.uk") == "a.b+c@mail.example.co.uk")
        for wrong in ["", "mara", "mara@", "@example.com", "mara@example", "mara@example.", "mara@.com", "ma ra@example.com", "a@b@example.com", "mara@example.c"] {
            #expect(AccountRules.email(wrong) == nil, "\(wrong)")
        }
    }

    @Test func passwords() {
        #expect(!AccountRules.isPassword("1234567"))
        #expect(AccountRules.isPassword("12345678"))
        #expect(AccountRules.isPassword(String(repeating: "a", count: 72)))
        #expect(!AccountRules.isPassword(String(repeating: "a", count: 73)))
        // 40 letters, but 80 bytes.
        #expect(!AccountRules.isPassword(String(repeating: "ш", count: 40)))
    }

    @Test func codes() {
        #expect(AccountRules.code("481 923") == "481923")
        #expect(AccountRules.code("Your code: 481923.") == "481923")
        #expect(AccountRules.code("48192377") == "481923")
        #expect(AccountRules.code("abc") == "")
    }

    @Test func waiting() {
        let sent = Date(timeIntervalSince1970: 1000)
        #expect(AccountRules.wait(since: sent, now: sent) == 60)
        #expect(AccountRules.wait(since: sent, now: sent.addingTimeInterval(17.4)) == 43)
        #expect(AccountRules.wait(since: sent, now: sent.addingTimeInterval(60)) == 0)
        #expect(AccountRules.wait(since: sent, now: sent.addingTimeInterval(500)) == 0)
        // The clock was set back.
        #expect(AccountRules.wait(since: sent, now: sent.addingTimeInterval(-500)) == 60)
        #expect(AccountRules.wait(since: sent, for: 12, now: sent) == 12)
        #expect(AccountRules.clock(60) == "1:00")
        #expect(AccountRules.clock(42) == "0:42")
        #expect(AccountRules.clock(7) == "0:07")
    }
}
