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
        func takes(_ count: Int, after seconds: Double = 0, touched: Bool) -> [Bool] {
            (0..<count).map { _ in allowance.take(at: now + seconds, touched: touched) }
        }
        let onScreen = takes(41, touched: false)
        #expect(onScreen == Array(repeating: true, count: 40) + [false])
        let touched = takes(21, touched: true)
        #expect(touched == Array(repeating: true, count: 20) + [false])
        let early = takes(1, after: 599, touched: false)
        #expect(early == [false])
        let later = takes(1, after: 600, touched: false)
        #expect(later == [true])
    }

    @Test func stopsForAnHourAfterABotCheck() {
        var allowance = LinksAheadAllowance()
        allowance.botCheck(at: now)
        let during = allowance.take(at: now + 3599, touched: true)
        #expect(!during)
        let after = allowance.take(at: now + 3600, touched: false)
        #expect(after)
    }
}
