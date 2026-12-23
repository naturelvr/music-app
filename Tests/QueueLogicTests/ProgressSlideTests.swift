import Foundation
import Testing
@testable import QueueLogic

@Suite("A finger on the progress bar")
struct ProgressSlideTests {
    private let song = UUID()

    private func touch(at fraction: Double, finger: Double = 100) throws -> ProgressSlide {
        try #require(ProgressSlide(song: song, fraction: fraction, length: 200, finger: finger))
    }

    @Test("A touch moves nothing, wherever it lands")
    func still() throws {
        let slide = try touch(at: 0.25, finger: 340)
        #expect(slide.fraction == 0.25)
        #expect(slide.target == nil)
    }

    @Test("A tap with a shaky finger doesn't move the song")
    func tap() throws {
        var slide = try touch(at: 0.25)
        slide.move(to: 102, width: 352)
        slide.move(to: 99, width: 352)
        #expect(slide.target == nil)
    }

    @Test("Sliding moves the song by the finger's way, both directions")
    func both() throws {
        var slide = try touch(at: 0.5)
        slide.move(to: 100 + 88, width: 352)
        #expect(slide.fraction == 0.75)
        #expect(slide.target == 150)
        slide.move(to: 100 - 88, width: 352)
        #expect(slide.fraction == 0.25)
        #expect(slide.target == 50)
    }

    @Test("Back to where it began is still a slide")
    func back() throws {
        var slide = try touch(at: 0.5)
        slide.move(to: 180, width: 352)
        slide.move(to: 100, width: 352)
        #expect(slide.target == 100)
    }

    @Test("Not past the ends, and back from there with the finger")
    func ends() throws {
        var slide = try touch(at: 0.9)
        slide.move(to: 100 + 176, width: 352)
        #expect(slide.fraction == 1)
        #expect(slide.target == 200)
        slide.move(to: 100 - 352, width: 352)
        #expect(slide.fraction == 0)
        slide.move(to: 100, width: 352)
        #expect(slide.fraction == 0.9)
    }

    @Test("No slide while the length isn't known")
    func unknown() {
        #expect(ProgressSlide(song: song, fraction: 0, length: 0, finger: 10) == nil)
    }
}
