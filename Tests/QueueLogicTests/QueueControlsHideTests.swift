import Foundation
import Testing
@testable import QueueLogic

@Suite("Queue: hiding the player's buttons")
struct QueueControlsHideTests {
    private func run(_ ys: [Double], max: Double = 1000, from start: QueueControlsHide = QueueControlsHide()) -> QueueControlsHide {
        var hide = start
        for y in ys { _ = hide.scrolled(to: y, maxHidden: max, byFinger: true) }
        return hide
    }

    @Test("Scrolling down hides them, also slowly; a small move doesn't")
    func down() {
        #expect(!run([3, 8, 12]).hidden)
        #expect(run([10, 50]).hidden)
        #expect(run(Array(stride(from: 3.0, through: 40, by: 1))).hidden)
    }

    @Test("Scrolling up or reaching the top brings them back")
    func up() {
        let down = run([10, 300])
        #expect(run([295], from: down).hidden)
        #expect(!run([295, 280], from: down).hidden)
        #expect(!run([0], from: down).hidden)
    }

    @Test("The bounce at the end changes nothing")
    func bounce() {
        #expect(run([10, 990, 1060, 1030, 1000]).hidden)
    }

    @Test("Short lists never hide them; a list that got short brings them back")
    func short() {
        #expect(!run([10, 60], max: 50).hidden)
        var hide = run([10, 300])
        let changed = hide.scrolled(to: 40, maxHidden: -200, byFinger: false)
        #expect(changed)
        #expect(!hide.hidden)
    }

    @Test("Changes of the list itself don't count")
    func notByFinger() {
        var hide = QueueControlsHide()
        _ = hide.scrolled(to: 200, maxHidden: 1000, byFinger: false)
        _ = hide.scrolled(to: 205, maxHidden: 1000, byFinger: true)
        #expect(!hide.hidden)
    }
}
