import Foundation
import Testing
@testable import BrowseLogic

@Suite("Moving covers: the blurred copy")
struct MovingFramesTests {
    /// One grey pixel per value.
    private func frames(_ values: [UInt8], duration: Double) throws -> MovingFrames {
        let data = Data(values.flatMap { [$0, $0, $0] })
        return try #require(MovingFrames(data: data, width: 1, height: 1, count: values.count, duration: duration))
    }

    private func grey(_ frames: MovingFrames, _ position: Double, overlap: Double = 0, limit: Double = 1) -> Int {
        Int(frames.picture(at: position, overlap: overlap, limit: limit)[0])
    }

    @Test("Data that isn't whole")
    func broken() {
        #expect(MovingFrames(data: Data([1, 2]), width: 1, height: 1, count: 1, duration: 1) == nil)
        #expect(MovingFrames(data: Data(), width: 1, height: 1, count: 0, duration: 1) == nil)
        #expect(MovingFrames(data: Data([1, 2, 3]), width: 1, height: 1, count: 1, duration: 0) == nil)
    }

    @Test("Between two pictures: a mix, also from the last to the first")
    func mix() throws {
        let frames = try frames([0, 100, 200, 40], duration: 4)
        #expect(grey(frames, 0) == 0)
        #expect(grey(frames, 0.5) == 50)
        #expect(grey(frames, 2) == 200)
        #expect(grey(frames, 3.5) == 20)
        #expect(grey(frames, 4) == 0)
        #expect(frames.picture(at: 1, overlap: 0, limit: 1) == [100, 100, 100, 255])
    }

    @Test("At the end the start blends in")
    func overlap() throws {
        let frames = try frames([0, 0, 0, 0, 200, 200, 200, 200], duration: 8)
        #expect(grey(frames, 6, overlap: 2) == 200)
        #expect(grey(frames, 7, overlap: 2) == 100)
        #expect(grey(frames, 7.99, overlap: 2) < 3)
    }

    @Test("Never brighter than the limit, darker ones stay")
    func limit() throws {
        let frames = try frames([51, 204], duration: 2)
        #expect(grey(frames, 0, limit: 0.4) == 51)
        #expect(grey(frames, 1, limit: 0.4) == 102)
    }

    @Test("Flashes and cuts are evened out, over the loop's end too")
    func evened() {
        let flash: [MovingFrames.Picture] = (0..<20).map { $0 == 0 ? [240] : [0] }
        let calm = MovingFrames.evened(flash, window: 4)
        #expect(calm.count == 20)
        #expect(calm.allSatisfy { $0[0] <= 60 })
        #expect(calm.filter { $0[0] == 60 }.count == 4)
        #expect(calm[19][0] == 60)
        let flat: [MovingFrames.Picture] = Array(repeating: [7, 9], count: 5)
        #expect(MovingFrames.evened(flat, window: 13) == flat)
        #expect(MovingFrames.evened([[5]], window: 13) == [[5]])
    }

    @Test("Brightness and number of pictures")
    func levels() {
        #expect(MovingFrames.levels([0, 100, 255], scale: 0.48, lift: 28) == [28, 76, 150])
        #expect(MovingFrames.levels([0, 100, 255], scale: 0.6, lift: 0) == [0, 60, 153])
        let pictures: [MovingFrames.Picture] = (0..<9).map { [UInt8($0)] }
        #expect(MovingFrames.thinned(pictures, to: 3) == [[0], [3], [6]])
        #expect(MovingFrames.thinned(pictures, to: 20) == pictures)
    }

    @Test("Made smaller: averages, with the colours in the right order")
    func shrunk() {
        // 4 x 2, one unused pixel per row. Left half: blue 200 and 100. Right half: red 50.
        let row: [UInt8] = [200, 0, 0, 255, 100, 0, 0, 255, 0, 0, 50, 255, 0, 0, 50, 255, 9, 9, 9, 9]
        let small = (row + row).withUnsafeBytes {
            MovingFrames.shrunk($0, width: 4, height: 2, bytesPerRow: 20, to: (width: 2, height: 1))
        }
        #expect(small == [0, 0, 150, 50, 0, 0])
        let wrong = row.withUnsafeBytes {
            MovingFrames.shrunk($0, width: 4, height: 2, bytesPerRow: 20, to: (width: 2, height: 1))
        }
        #expect(wrong.isEmpty)
    }

    @Test("Blur: keeps a plain colour and the overall brightness, and spreads a spot evenly")
    func blurred() {
        let plain = MovingFrames.Picture(repeating: 80, count: 10 * 12 * 3)
        #expect(MovingFrames.blurred(plain, width: 10, height: 12, sigma: 3) == plain)

        var spot = MovingFrames.Picture(repeating: 0, count: 21 * 21 * 3)
        spot[(10 * 21 + 10) * 3 + 1] = 255
        let soft = MovingFrames.blurred(spot, width: 21, height: 21, sigma: 1)
        func green(_ x: Int, _ y: Int) -> UInt8 { soft[(y * 21 + x) * 3 + 1] }
        #expect(green(10, 10) == 41)
        #expect(green(9, 10) == green(11, 10))
        #expect(green(9, 10) == green(10, 9))
        #expect(green(9, 10) < green(10, 10))
        #expect(green(3, 10) == 0)
        #expect(soft.enumerated().allSatisfy { $0.offset % 3 == 1 || $0.element == 0 })
    }
}

@Suite("Moving covers: starting over")
struct MovingLoopTests {
    @Test("A long blend only where the end doesn't meet the start")
    func jumps() {
        let circle: [MovingFrames.Picture] = (0..<60).map { [UInt8(128 + 100 * sin(Double($0) / 60 * 2 * .pi))] }
        #expect(!MovingLoop.jumps(circle))
        let ramp: [MovingFrames.Picture] = (0..<60).map { [UInt8($0 * 4)] }
        #expect(MovingLoop.jumps(ramp))
        #expect(!MovingLoop.jumps(Array(repeating: [9], count: 10)))
        #expect(!MovingLoop.jumps([[0], [255]]))
        #expect(MovingLoop.overlap(jumps: true, duration: 10) == 0.6)
        #expect(MovingLoop.overlap(jumps: false, duration: 10) == 0.12)
        #expect(MovingLoop.overlap(jumps: true, duration: 2) == 0.5)
    }

    @Test("The next round begins where the blend has got to")
    func advance() {
        #expect(MovingLoop.advance(1, by: 0.5, duration: 10, overlap: 0.6) == 1.5)
        #expect(abs(MovingLoop.advance(9.9, by: 0.2, duration: 10, overlap: 0.6) - 0.7) < 1e-9)
        #expect(abs(MovingLoop.advance(9.9, by: 9.6, duration: 10, overlap: 0.6) - 0.7) < 1e-9)
        #expect(MovingLoop.advance(3, by: 1, duration: 1, overlap: 1) == 0)
    }

    @Test("The blend")
    func blend() {
        #expect(MovingLoop.blend(-1, overlap: 0.6) == 0)
        #expect(MovingLoop.blend(0.3, overlap: 0.6) == 0.5)
        #expect(MovingLoop.blend(0.6, overlap: 0.6) == 1)
        #expect(MovingLoop.blend(0, overlap: 0) == 1)
    }
}

@Suite("Moving covers: which stay on the phone")
struct MovingCoverRulesTests {
    private func saved(_ id: Int, _ bytes: Int, _ day: Double) -> MovingCoverRules.Saved {
        .init(albumID: id, bytes: bytes, lastUsed: Date(timeIntervalSince1970: day * 86400))
    }

    @Test("The longest unused go first, never the one in use")
    func room() {
        let all = [saved(1, 40, 3), saved(2, 40, 1), saved(3, 40, 2), saved(4, 40, 4)]
        #expect(MovingCoverRules.toRemove(all, inUse: nil, limit: 160) == [])
        #expect(MovingCoverRules.toRemove(all, inUse: nil, limit: 100) == [2, 3])
        #expect(MovingCoverRules.toRemove(all, inUse: 2, limit: 100) == [3, 1])
        #expect(MovingCoverRules.toRemove([saved(1, 900, 1)], inUse: 1, limit: 100) == [])
    }

    @Test("The picture goes on below its edge, mirrored")
    func extended() {
        // One pixel wide, three rows.
        let pixels: [UInt8] = [1, 1, 1, 255, 2, 2, 2, 255, 3, 3, 3, 255]
        let more = MovingFrames.extended(pixels, width: 1, height: 3, to: 5)
        #expect(more.map { all in stride(from: 0, to: all.count, by: 4).map { all[$0] } } == [1, 2, 3, 3, 2])
        #expect(MovingFrames.extended(pixels, width: 1, height: 3, to: 7) == nil)
        #expect(MovingFrames.extended(pixels, width: 2, height: 3, to: 5) == nil)
    }

    @Test("Three bytes a pixel become four")
    func fourBytes() {
        #expect(MovingFrames.fourBytes([1, 2, 3, 4, 5, 6]) == [1, 2, 3, 255, 4, 5, 6, 255])
    }
}
