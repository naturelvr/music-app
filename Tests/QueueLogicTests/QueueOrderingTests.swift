import Foundation
import Testing
@testable import QueueLogic

/// Ten list songs L0...L9 and four user-added songs A0...A3.
private let L = (0..<10).map { _ in UUID() }
private let A = (0..<4).map { _ in UUID() }
private let added = Set(A)
private func isAdded(_ id: UUID) -> Bool { added.contains(id) }

@Suite("List rule")
struct ListRuleTests {
    @Test("Tapping a song in the middle: the next songs are the list's next ones, not its start")
    func tapMiddle() {
        #expect(QueueOrdering.shown(order: L, current: 4, wrap: false) == Array(L[5...]))
    }

    @Test("Repeat all: after the last song, the list's start follows")
    func repeatAllWraps() {
        #expect(QueueOrdering.shown(order: L, current: 4, wrap: true) == Array(L[5...]) + L[..<4])
    }

    @Test("Last song, no repeat: nothing shown")
    func lastSong() {
        #expect(QueueOrdering.shown(order: L, current: 9, wrap: false).isEmpty)
    }

    @Test("Add to Queue: right after the playing song, then the list continues where it was")
    func addAfterCurrent() {
        let order = QueueOrdering.insertUserAdded([A[0], A[1]], into: L, after: L[4], isUserAdded: isAdded)
        #expect(QueueOrdering.shown(order: order, current: 4, wrap: false) == [A[0], A[1]] + L[5...])
    }

    @Test("A second Add to Queue goes after the first one (order of adding)")
    func secondAddAfterFirst() {
        var order = QueueOrdering.insertUserAdded([A[0]], into: L, after: L[4], isUserAdded: isAdded)
        order = QueueOrdering.insertUserAdded([A[1], A[2]], into: order, after: L[4], isUserAdded: isAdded)
        #expect(QueueOrdering.shown(order: order, current: 4, wrap: false) == [A[0], A[1], A[2]] + L[5...])
    }

    @Test("Add to Queue with no playing song: at the end")
    func addWithoutCurrent() {
        #expect(QueueOrdering.insertUserAdded([A[0]], into: L, after: nil, isUserAdded: isAdded) == L + [A[0]])
    }

    @Test("After the added songs played, the list continues at the next list song")
    func continuesAfterAdded() {
        let order = QueueOrdering.insertUserAdded([A[0], A[1]], into: L, after: L[4], isUserAdded: isAdded)
        // A1 is now playing (index 6): next is L5.
        let current = order.firstIndex(of: A[1])!
        #expect(QueueOrdering.shown(order: order, current: current, wrap: false).first == L[5])
    }

    @Test("Sections: added songs at the top, the rest after")
    func split() {
        let order = QueueOrdering.insertUserAdded([A[0], A[1]], into: L, after: L[4], isUserAdded: isAdded)
        let parts = QueueOrdering.split(shown: QueueOrdering.shown(order: order, current: 4, wrap: false), isUserAdded: isAdded)
        #expect(parts.added == [A[0], A[1]])
        #expect(parts.rest == Array(L[5...]))
    }
}

@Suite("Drag, Move up, Remove, tap")
struct EditTests {
    @Test("Drag: moves within the shown list, songs before the playing one untouched")
    func moveNoWrap() {
        let order = QueueOrdering.move(L[5], to: 2, order: L, current: 4, wrap: false)!
        #expect(Array(order[..<5]) == Array(L[..<5]))
        #expect(QueueOrdering.shown(order: order, current: 4, wrap: false) == [L[6], L[7], L[5], L[8], L[9]])
    }

    @Test("Drag with repeat all: the playing song keeps its index")
    func moveWrap() {
        let order = QueueOrdering.move(L[0], to: 0, order: L, current: 4, wrap: true)!
        #expect(order.count == L.count)
        #expect(order[4] == L[4])
        #expect(QueueOrdering.shown(order: order, current: 4, wrap: true) == [L[0], L[5], L[6], L[7], L[8], L[9], L[1], L[2], L[3]])
    }

    @Test("Drag keeps every song exactly once")
    func moveKeepsSet() {
        for to in 0..<5 {
            let order = QueueOrdering.move(L[7], to: to, order: L, current: 4, wrap: false)!
            #expect(Set(order) == Set(L))
            #expect(order.count == L.count)
            #expect(QueueOrdering.shown(order: order, current: 4, wrap: false)[to] == L[7])
        }
    }

    @Test("Drag of a song that isn't shown: nothing happens")
    func moveUnknown() {
        #expect(QueueOrdering.move(L[2], to: 0, order: L, current: 4, wrap: false) == nil)
        #expect(QueueOrdering.move(L[4], to: 0, order: L, current: 4, wrap: false) == nil)
    }

    @Test("Move up: selected songs right after the playing song, in their order")
    func moveUp() {
        let order = QueueOrdering.moveUp([L[9], L[7]], order: L, current: 4, wrap: false)
        #expect(QueueOrdering.shown(order: order, current: 4, wrap: false) == [L[7], L[9], L[5], L[6], L[8]])
    }

    @Test("Move up with repeat all takes songs from the wrapped part too")
    func moveUpWrap() {
        let order = QueueOrdering.moveUp([L[1]], order: L, current: 4, wrap: true)
        #expect(order[4] == L[4])
        #expect(QueueOrdering.shown(order: order, current: 4, wrap: true).first == L[1])
    }

    @Test("Move up ignores the playing song")
    func moveUpPlaying() {
        let order = QueueOrdering.moveUp([L[4]], order: L, current: 4, wrap: false)
        #expect(order == L)
    }

    @Test("Remove: songs leave, the playing song's index follows")
    func remove() {
        let result = QueueOrdering.remove([L[1], L[6]], order: L, current: 4)
        #expect(result.order == L.filter { $0 != L[1] && $0 != L[6] })
        #expect(result.order[result.current] == L[4])
    }

    @Test("Remove never removes the playing song")
    func removePlaying() {
        let result = QueueOrdering.remove([L[4], L[5]], order: L, current: 4)
        #expect(result.order.contains(L[4]))
        #expect(!result.order.contains(L[5]))
        #expect(result.order[result.current] == L[4])
    }

    @Test("Tap a list row: pending added songs move to right after it")
    func jumpKeepsAdded() {
        let start = QueueOrdering.insertUserAdded([A[0], A[1]], into: L, after: L[4], isUserAdded: isAdded)
        let order = QueueOrdering.jump(to: L[7], order: start, current: 4, wrap: false, isUserAdded: isAdded)!
        #expect(QueueOrdering.shown(order: order, current: 4, wrap: false) == [L[5], L[6], L[7], A[0], A[1], L[8], L[9]])
        // The tapped song then plays; after it come the added songs, then the list goes on.
        let tapped = order.firstIndex(of: L[7])!
        #expect(QueueOrdering.shown(order: order, current: tapped, wrap: false) == [A[0], A[1], L[8], L[9]])
    }

    @Test("Tap an added row: the added songs before it follow it")
    func jumpToAdded() {
        let start = QueueOrdering.insertUserAdded([A[0], A[1], A[2]], into: L, after: L[4], isUserAdded: isAdded)
        let order = QueueOrdering.jump(to: A[1], order: start, current: 4, wrap: false, isUserAdded: isAdded)!
        let tapped = order.firstIndex(of: A[1])!
        #expect(QueueOrdering.shown(order: order, current: tapped, wrap: false) == [A[0], A[2]] + L[5...])
    }
}

@Suite("Shuffle")
struct ShuffleTests {
    private static func reverse(_ ids: [UUID]) -> [UUID] { ids.reversed() }

    @Test("Shuffle on: playing song first, added songs next in order, then the rest shuffled")
    func shuffleOn() {
        let start = QueueOrdering.insertUserAdded([A[0], A[1]], into: L, after: L[4], isUserAdded: isAdded)
        let order = QueueOrdering.shuffleOn(order: start, current: 4, isUserAdded: isAdded, shuffle: Self.reverse)
        #expect(Array(order.prefix(3)) == [L[4], A[0], A[1]])
        #expect(Set(order) == Set(start))
        #expect(order.count == start.count)
    }

    @Test("Shuffle on: an added song that already played is not played next again")
    func shuffleOnPlayedAdded() {
        // A0 played (before the playing L5), A1 still to play.
        let start = [L[0], A[0], L[5], A[1], L[6]]
        let order = QueueOrdering.shuffleOn(order: start, current: 2, isUserAdded: isAdded, shuffle: Self.reverse)
        #expect(Array(order.prefix(2)) == [L[5], A[1]])
        #expect(Array(order[2...]) == [L[6], A[0], L[0]])
    }

    @Test("Shuffle off: the list order from the playing song, added songs right after it")
    func shuffleOff() {
        // Original: L0...L9 with A0 added after L2 earlier; now shuffled and L7 is playing, A0 still to play.
        let original = QueueOrdering.insertUserAdded([A[0]], into: L, after: L[2], isUserAdded: isAdded)
        let shuffled = [L[3], L[7], L[1], A[0], L[9], L[0], L[2], L[4], L[5], L[6], L[8]]
        let order = QueueOrdering.shuffleOff(order: shuffled, current: 1, original: original, isUserAdded: isAdded)
        let current = order.firstIndex(of: L[7])!
        #expect(QueueOrdering.shown(order: order, current: current, wrap: false) == [A[0], L[8], L[9]])
        #expect(Set(order) == Set(original))
    }

    @Test("Shuffle on then off without edits: the original order")
    func roundTrip() {
        let on = QueueOrdering.shuffleOn(order: L, current: 4, isUserAdded: isAdded) { $0.shuffled() }
        let off = QueueOrdering.shuffleOff(order: on, current: 0, original: L, isUserAdded: isAdded)
        #expect(off == L)
    }

    @Test("Shuffle: the shown list is the stored order, added songs first")
    func shownInShuffle() {
        let start = QueueOrdering.insertUserAdded([A[0]], into: L, after: L[4], isUserAdded: isAdded)
        let order = QueueOrdering.shuffleOn(order: start, current: 4, isUserAdded: isAdded, shuffle: Self.reverse)
        let shown = QueueOrdering.shown(order: order, current: 0, wrap: false)
        #expect(shown == Array(order[1...]))
        #expect(shown.first == A[0])
    }
}
