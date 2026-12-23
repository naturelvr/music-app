import Foundation
import Testing
@testable import QueueLogic

@Suite("Crossfade: when and how")
struct CrossfadeRulesTests {
    private func obstacle(_ change: (inout CrossfadeRules.Situation) -> Void) -> String? {
        var s = CrossfadeRules.Situation(length: 200, nextLength: 180)
        change(&s)
        return CrossfadeRules.obstacle(s)
    }

    @Test("Two normal songs fade")
    func fades() {
        #expect(obstacle { _ in } == nil)
    }

    @Test("Everything that prevents a fade")
    func noFade() {
        #expect(obstacle { $0.isOn = false } != nil)
        #expect(obstacle { $0.repeatsOne = true } != nil)
        #expect(obstacle { $0.stopsAfterSong = true } != nil)
        #expect(obstacle { $0.hasNext = false } != nil)
        #expect(obstacle { $0.nextIsReady = false } != nil)
        #expect(obstacle { $0.length = nil } != nil)
        #expect(obstacle { $0.nextLength = nil } != nil)
        #expect(obstacle { $0.length = 20 } != nil)
        #expect(obstacle { $0.nextLength = 29 } != nil)
        #expect(obstacle { $0.isOnAirPlay = true } != nil)
    }

    @Test("Starts at 6 s left, later if the next song loads slowly, never under 3 s")
    func steps() {
        #expect(CrossfadeRules.step(left: 12, length: 6, loaded: true) == .wait)
        #expect(CrossfadeRules.step(left: 5.9, length: 6, loaded: true) == .fade(5.9))
        #expect(CrossfadeRules.step(left: 5.9, length: 6, loaded: false) == .wait)
        #expect(CrossfadeRules.step(left: 4, length: 6, loaded: true) == .fade(4))
        #expect(CrossfadeRules.step(left: 2.9, length: 6, loaded: true) == .giveUp)
        #expect(CrossfadeRules.step(left: 90, length: 6, loaded: true) == .giveUp)
    }

    @Test("Every length fades, checked ten times a second", arguments: CrossfadeRules.lengths)
    func everyLength(_ seconds: Int) {
        let length = Double(seconds)
        let start = CrossfadeRules.prepareWithin(for: length)
        #expect(start - length == 10)
        #expect(CrossfadeRules.step(left: start, length: length, loaded: true) == .wait)
        // The first check after the fade's start.
        #expect(CrossfadeRules.step(left: length - 0.1, length: length, loaded: true) == .fade(length - 0.1))
        let shortest = CrossfadeRules.shortest(for: length)
        #expect(shortest > 0 && shortest < length)
        #expect(CrossfadeRules.step(left: shortest - 0.1, length: length, loaded: true) == .giveUp)
    }

    @Test("The stored length: 6 s if missing, never outside 1 to 12")
    func storedLength() {
        #expect(CrossfadeRules.length(stored: nil) == 6)
        #expect(CrossfadeRules.length(stored: 9) == 9)
        #expect(CrossfadeRules.length(stored: 0) == 1)
        #expect(CrossfadeRules.length(stored: 40) == 12)
    }

    @Test("Volumes: from old to new, same power all the way")
    func levels() {
        let start = CrossfadeRules.levels(0), end = CrossfadeRules.levels(1)
        #expect(start.old == 1 && start.new == 0)
        #expect(end.old == 0 && end.new == 1)
        for p in stride(from: 0.0, through: 1, by: 0.1) {
            let v = CrossfadeRules.levels(p)
            #expect(abs(v.old * v.old + v.new * v.new - 1) < 0.001)
        }
        let past = CrossfadeRules.levels(3)
        #expect(past.old == 0 && past.new == 1)
    }
}
