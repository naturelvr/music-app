import Testing
@testable import QueueLogic

@Suite("Playback problem (0.26.0)")
struct PlaybackProblemTests {
    @Test("YouTube's reasons win over the network")
    func reasons() {
        #expect(PlaybackProblem.from(ageRestricted: true, unavailable: false, isNetwork: true) == .ageRestricted)
        #expect(PlaybackProblem.from(ageRestricted: false, unavailable: true, isNetwork: true) == .unavailable)
    }

    @Test("Network errors say so; everything else is the general message")
    func others() {
        #expect(PlaybackProblem.from(ageRestricted: false, unavailable: false, isNetwork: true) == .connection)
        #expect(PlaybackProblem.from(ageRestricted: false, unavailable: false, isNetwork: false) == .other)
    }
}
