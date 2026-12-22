import Foundation
import Testing
@testable import StreamLogic

struct HTTPAnswerTests {
    private func answer(_ text: String) -> HTTPAnswer? { HTTPAnswer(Data(text.utf8)) }

    @Test func waitsForTheHead() {
        #expect(answer("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n") == nil)
        #expect(answer("nonsense\r\n\r\n") == nil)
    }

    @Test func readsABodyWithALength() {
        let part = answer("HTTP/1.1 206 Partial Content\r\nContent-Length: 4\r\nContent-Range: bytes 0-3/9\r\n\r\nab")
        #expect(part?.status == 206)
        #expect(part?.headers["content-range"] == "bytes 0-3/9")
        #expect(part?.isComplete == false)
        let whole = answer("HTTP/1.1 206 Partial Content\r\nContent-Length: 4\r\n\r\nabcdX")
        #expect(whole?.body == Data("abcd".utf8))
        #expect(whole?.isComplete == true)
        #expect(answer("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n")?.isComplete == true)
    }

    @Test func joinsChunks() {
        let head = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
        let whole = answer(head + "3\r\nabc\r\nA;x=1\r\n0123456789\r\n0\r\n\r\n")
        #expect(whole?.body == Data("abc0123456789".utf8))
        #expect(whole?.isComplete == true)
        let part = answer(head + "3\r\nabc\r\nA\r\n0123")
        #expect(part?.body == Data("abc".utf8))
        #expect(part?.isComplete == false)
        #expect(answer(head + "zz\r\n")?.isComplete == false)
    }

    @Test func readsASliceOfALargerBuffer() {
        let bytes = Data("junkHTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nhi\r\n0\r\n\r\n".utf8)
        #expect(HTTPAnswer(bytes.dropFirst(4))?.body == Data("hi".utf8))
    }

    @Test func tellsTheFamilies() throws {
        #expect(IPFamily(address: "203.0.113.7") == .v4)
        #expect(IPFamily(address: "2001:db8::1") == .v6)
        #expect(IPFamily(address: "") == nil)
        #expect(IPFamily(link: try #require(URL(string: "https://r1.example/v?ip=2001%3Adb8%3A%3A1&itag=140"))) == .v6)
        #expect(IPFamily(link: try #require(URL(string: "https://r1.example/v?ip=203.0.113.7"))) == .v4)
        #expect(IPFamily(link: try #require(URL(string: "https://r1.example/v?itag=140"))) == nil)
    }
}
