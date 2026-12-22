import Foundation
import Testing
@testable import QueueLogic

@Suite("Progress bar at a song change")
struct ProgressGlideTests {
    private let a = UUID(), b = UUID(), c = UUID()

    @Test("The first song and normal playing: no glide")
    func plain() {
        var glide = ProgressGlide()
        let first = glide.fraction(song: a, live: 0.5, now: 10) { $0 }
        let later = glide.fraction(song: a, live: 0.6, now: 10.1) { $0 }
        #expect(first == 0.5)
        #expect(later == 0.6)
    }

    @Test("A new song: starts where the bar was, ends at the new place")
    func change() {
        var glide = ProgressGlide()
        _ = glide.fraction(song: a, live: 0.8, now: 10) { $0 }
        let start = glide.fraction(song: b, live: 0, now: 11) { $0 }
        let middle = glide.fraction(song: b, live: 0, now: 11 + ProgressGlide.duration / 2) { $0 }
        let end = glide.fraction(song: b, live: 0.01, now: 11.01 + ProgressGlide.duration) { $0 }
        #expect(start == 0.8)
        #expect(abs(middle - 0.4) < 0.0001)
        #expect(end == 0.01)
    }

    @Test("Another song during a glide goes on from where the bar is")
    func twice() {
        var glide = ProgressGlide()
        _ = glide.fraction(song: a, live: 0.8, now: 10) { $0 }
        _ = glide.fraction(song: b, live: 0, now: 11) { $0 }
        let middle = glide.fraction(song: b, live: 0, now: 11 + ProgressGlide.duration / 2) { $0 }
        let next = glide.fraction(song: c, live: 0, now: 11 + ProgressGlide.duration / 2) { $0 }
        #expect(next == middle)
    }

    @Test("A clock that went back ends the glide")
    func clock() {
        var glide = ProgressGlide()
        _ = glide.fraction(song: a, live: 0.8, now: 10) { $0 }
        _ = glide.fraction(song: b, live: 0, now: 11) { $0 }
        let back = glide.fraction(song: b, live: 0.02, now: 5) { $0 }
        #expect(back == 0.02)
    }
}
