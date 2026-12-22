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
        #expect(obstacle { $0.staysOnAlbum = true } != nil)
        #expect(obstacle { $0.isOnAirPlay = true } != nil)
    }

    @Test("Same album needs two known names")
    func album() {
        #expect(CrossfadeRules.sameAlbum("Blue", "Blue"))
        #expect(!CrossfadeRules.sameAlbum("Blue", "Red"))
        #expect(!CrossfadeRules.sameAlbum(nil, nil))
        #expect(!CrossfadeRules.sameAlbum("", ""))
    }

    @Test("Starts at 6 s left, later if the next song loads slowly, never under 3 s")
    func steps() {
        #expect(CrossfadeRules.step(left: 12, loaded: true) == .wait)
        #expect(CrossfadeRules.step(left: 5.9, loaded: true) == .fade(5.9))
        #expect(CrossfadeRules.step(left: 5.9, loaded: false) == .wait)
        #expect(CrossfadeRules.step(left: 4, loaded: true) == .fade(4))
        #expect(CrossfadeRules.step(left: 2.9, loaded: true) == .giveUp)
        #expect(CrossfadeRules.step(left: 90, loaded: true) == .giveUp)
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
