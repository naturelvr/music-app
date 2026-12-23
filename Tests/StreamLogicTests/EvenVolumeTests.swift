import Foundation
import Testing
@testable import StreamLogic

@Suite("Even volume")
struct EvenVolumeTests {
    @Test("Loud songs go down, quiet and unknown ones stay")
    func levels() {
        #expect(EvenVolume.level(loudness: nil) == 1)
        #expect(EvenVolume.level(loudness: 0) == 1)
        #expect(EvenVolume.level(loudness: -8) == 1)
        #expect(abs(EvenVolume.level(loudness: 6.0206) - 0.5) < 0.001)
        #expect(abs(EvenVolume.level(loudness: 0.99) - 0.892) < 0.001)
    }

    @Test("A wrong value can't make a song silent")
    func wrongValues() {
        #expect(EvenVolume.level(loudness: 400) == EvenVolume.level(loudness: EvenVolume.most))
        #expect(EvenVolume.level(loudness: 400) > 0.17)
        #expect(EvenVolume.level(loudness: .nan) == 1)
    }

    @Test("Going down is over before the song ends")
    func glide() {
        #expect(EvenVolume.fall < EvenVolume.lead)
        #expect(EvenVolume.glide(from: 1, to: 0.5, progress: 0) == 1)
        #expect(EvenVolume.glide(from: 1, to: 0.5, progress: 0.5) == 0.75)
        #expect(EvenVolume.glide(from: 0.5, to: 1, progress: 3) == 1)
        #expect(EvenVolume.glide(from: 1, to: 0.5, progress: -1) == 1)
    }
}
