import Testing
@testable import StreamLogic

struct VisitorCheckTests {
    @Test func asksForTheLastTwoBytes() {
        #expect(VisitorCheck.range(fileLength: 3_521_080) == "bytes=3521078-3521079")
    }

    @Test func shortFilesTellNothing() {
        #expect(VisitorCheck.range(fileLength: 1_048_576) == nil)
        #expect(VisitorCheck.range(fileLength: nil) == nil)
    }

    @Test func readsTheAnswer() {
        #expect(VisitorCheck.kind(status: 206) == .good)
        #expect(VisitorCheck.kind(status: 200) == .good)
        #expect(VisitorCheck.kind(status: 403) == .limited)
        #expect(VisitorCheck.kind(status: 503) == .unknown)
    }

    @Test func silentLinksGetMoreTimeThenTheGeneralLimit() {
        #expect(SilentLink.limit(tries: 0) == 6)
        #expect(SilentLink.limit(tries: 1) == 8)
        #expect(SilentLink.limit(tries: 2) == nil)
    }
}
