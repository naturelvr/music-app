import Testing
@testable import AccountLogic

@Suite("Finding Google's picture again")
struct SamePictureTests {
    /// A light letter on a colour, as Google draws it.
    private func letter(_ colour: [UInt8], shift: Int = 0) -> [UInt8] {
        let side = SamePicture.side
        return (0..<side * side).flatMap { point -> [UInt8] in
            let x = point % side - shift
            return (6...8).contains(x) && (4...11).contains(point / side) ? [255, 255, 255] : colour
        }
    }

    @Test func savedAgainAsJPEG() {
        let google = letter([156, 77, 179])
        #expect(SamePicture.isSame(google, google))
        let saved = google.enumerated().map { UInt8(clamping: Int($1) + [-3, 2, 0, 3, -1][$0 % 5]) }
        #expect(SamePicture.isSame(google, saved))
    }

    @Test func ownPhotosStay() {
        let google = letter([156, 77, 179])
        #expect(!SamePicture.isSame(google, letter([120, 77, 179])))
        #expect(!SamePicture.isSame(google, letter([156, 77, 179], shift: 3)))
        // The same all over, only a little darker: another picture.
        #expect(!SamePicture.isSame(google, google.map { UInt8(clamping: Int($0) - 9) }))
        let photo = (0..<google.count).map { UInt8($0 * 7 % 256) }
        #expect(!SamePicture.isSame(google, photo))
    }

    @Test func nothingToCompare() {
        #expect(!SamePicture.isSame([], []))
        #expect(!SamePicture.isSame([1, 2, 3], [1, 2]))
    }
}
