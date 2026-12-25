import Foundation
import Testing
@testable import AccountLogic

@Suite("Saving in parts")
struct LibraryPartsTests {
    @Test func kinds() {
        let id = UUID()
        #expect(LibraryKind.of(LibraryParts.playlist(id)) == .playlists)
        #expect(LibraryKind.of(LibraryParts.cover(id)) == .playlists)
        #expect(LibraryKind.of("plays:0003") == .plays)
        #expect(LibraryKind.of(LibraryParts.imported("appleMusic")) == .imported)
        #expect(LibraryKind.of(LibraryParts.photo) == .profile)
        for kind in [LibraryKind.profile, .settings, .liked, .collections, .history, .searches] { #expect(LibraryKind.of(kind.rawValue) == kind) }
        // From a newer Vela: left alone.
        #expect(LibraryKind.of("concerts") == nil)
        #expect(LibraryKind.of("plays") == nil)
        #expect(LibraryParts.coverID(LibraryParts.cover(id)) == id)
        #expect(LibraryParts.coverID(LibraryParts.playlist(id)) == nil)
    }

    @Test func namesTheServerTakes() throws {
        let allowed = try Regex("[a-z0-9:-]{1,80}")
        for name in [LibraryParts.playlist(UUID()), LibraryParts.cover(UUID()), LibraryParts.imported("appleMusic"), LibraryParts.photo, "plays:0001"] {
            #expect(try allowed.wholeMatch(in: name) != nil, "\(name)")
        }
    }

    @Test func groups() {
        #expect(LibraryParts.groups([Int](), size: { $0 }).isEmpty)
        #expect(LibraryParts.groups([4, 4, 4, 20, 1], size: { $0 }, most: 10) == [[4, 4], [4], [20], [1]])
        #expect(LibraryParts.groups([1, 1, 1], size: { $0 }, most: 10, count: 2) == [[1, 1], [1]])
    }

    @Test func savedLine() {
        let day = Date(timeIntervalSince1970: 1000)
        #expect(SavedLine.of(stop: nil, last: nil) == .saving)
        #expect(SavedLine.of(stop: nil, last: day) == .at(day))
        #expect(SavedLine.of(stop: .offline, last: day) == .waiting)
        #expect(SavedLine.of(stop: .tooBig, last: nil) == .tooBig)
        #expect([0, 1, 2, 3, 9].map(SavedLine.pause) == [30, 30, 120, 600, 600])
    }
}
