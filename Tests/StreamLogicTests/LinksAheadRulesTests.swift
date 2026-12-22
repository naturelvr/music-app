import Foundation
import Testing
@testable import StreamLogic

struct LinksAheadRulesTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func row(_ id: String, _ y: Double, moved: Int = 1) -> LinksAheadRules.Row {
        .init(videoID: id, y: y, moved: moved)
    }

    @Test func takesTheFirstFiveFromTheTop() {
        let rows = (0..<8).map { row("s\($0)", Double($0) * 64) }.reversed()
        #expect(LinksAheadRules.pick(Array(rows)) { _ in true } == ["s0", "s1", "s2", "s3", "s4"])
    }

    @Test func skipsSongsThatHaveALink() {
        let rows = (0..<8).map { row("s\($0)", Double($0) * 64) }
        #expect(LinksAheadRules.pick(rows) { $0 != "s0" && $0 != "s2" } == ["s1", "s3", "s4", "s5", "s6"])
        #expect(LinksAheadRules.pick(rows) { _ in false } == [])
    }

    @Test func thePageThatMovedLastComesFirst() {
        let rows = [row("behind", 100, moved: 1), row("low", 500, moved: 2), row("high", 200, moved: 2)]
        #expect(LinksAheadRules.pick(rows) { _ in true } == ["high", "low", "behind"])
    }

    @Test func namesASongOnce() {
        #expect(LinksAheadRules.pick([row("a", 1), row("a", 2), row("b", 3)]) { _ in true } == ["a", "b"])
    }

    @Test func limitsRequestsPerTenMinutes() {
        var allowance = LinksAheadAllowance()
        for _ in 0..<40 { #expect(allowance.take(at: now, touched: false)) }
        #expect(!allowance.take(at: now, touched: false))
        for _ in 0..<20 { #expect(allowance.take(at: now, touched: true)) }
        #expect(!allowance.take(at: now, touched: true))
        #expect(!allowance.take(at: now + 599, touched: false))
        #expect(allowance.take(at: now + 600, touched: false))
    }

    @Test func stopsForAnHourAfterABotCheck() {
        var allowance = LinksAheadAllowance()
        allowance.botCheck(at: now)
        #expect(!allowance.take(at: now + 3599, touched: true))
        #expect(allowance.take(at: now + 3600, touched: false))
    }
}
