import Testing
@testable import QueueLogic

@Suite("Long names")
struct NameScrollTests {
    @Test("Only a name that doesn't fit moves")
    func long() {
        #expect(!NameScroll.isLong(250, room: 250))
        #expect(!NameScroll.isLong(250.8, room: 250))
        #expect(NameScroll.isLong(260, room: 250))
        #expect(!NameScroll.isLong(260, room: 0)) // not measured yet
    }

    @Test("One run ends where the copy stands at the beginning")
    func run() {
        let duration = NameScroll.duration(276)
        #expect(duration == 10)
        #expect(NameScroll.shift(after: 0, length: 276) { $0 } == 0)
        #expect(NameScroll.shift(after: 5, length: 276) { $0 } == 160)
        #expect(NameScroll.shift(after: 11, length: 276) { $0 } == 320)
        #expect(NameScroll.shift(after: -1, length: 276) { $0 } == 0)
    }

    @Test("The left edge is soft only while the name passes it")
    func edge() {
        #expect(NameScroll.leftEdge(shift: 0, length: 276) == 0)
        #expect(NameScroll.leftEdge(shift: 6, length: 276) == 6)
        #expect(NameScroll.leftEdge(shift: 100, length: 276) == 14)
        #expect(NameScroll.leftEdge(shift: 284, length: 276) == 6)
        #expect(NameScroll.leftEdge(shift: 300, length: 276) == 0)
        #expect(NameScroll.leftEdge(shift: 320, length: 276) == 0)
    }
}
