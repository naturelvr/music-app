import Foundation
import Testing
@testable import StreamLogic

struct IPFamilyTests {
    @Test func tellsTheFamilies() throws {
        #expect(IPFamily(address: "203.0.113.7") == .v4)
        #expect(IPFamily(address: "2001:db8::1") == .v6)
        #expect(IPFamily(address: "") == nil)
        #expect(IPFamily(link: try #require(URL(string: "https://r1.example/v?ip=2001%3Adb8%3A%3A1&itag=140"))) == .v6)
        #expect(IPFamily(link: try #require(URL(string: "https://r1.example/v?ip=203.0.113.7"))) == .v4)
        #expect(IPFamily(link: try #require(URL(string: "https://r1.example/v?itag=140"))) == nil)
    }
}
