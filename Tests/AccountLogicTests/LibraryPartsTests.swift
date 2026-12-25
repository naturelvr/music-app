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

    @Test func plays() {
        #expect(LibraryParts.plays("").isEmpty)
        let lines = (1...2500).map { "{\"play\":\($0)}" }
        let parts = LibraryParts.plays(lines.joined(separator: "\n") + "\n")
        #expect(parts.map(\.name) == ["plays:0001", "plays:0002", "plays:0003"])
        #expect(parts.map(\.text).joined() == lines.joined(separator: "\n") + "\n")
        // One more play changes only the last part.
        let later = LibraryParts.plays((lines + ["{}"]).joined(separator: "\n"))
        #expect(later[0].text == parts[0].text && later[1].text == parts[1].text && later[2].text != parts[2].text)
    }

    @Test func changes() {
        let saved = ["liked": "1", "playlist:a": "1", "playlist:b": "1", "concerts": "1"]
        let some = LibraryParts.changes(here: ["playlist:a": "2", "playlist:c": "1"], saved: saved, kinds: [.playlists])
        #expect(some.send == ["playlist:a", "playlist:c"])
        // Liked wasn't looked at, and nobody here knows "concerts".
        #expect(some.remove == ["playlist:b"])
        let same = LibraryParts.changes(here: ["liked": "1"], saved: ["liked": "1"], kinds: [.liked])
        #expect(same.send.isEmpty && same.remove.isEmpty)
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
        #expect(SavedLine.of(stop: .elsewhere, last: day) == .elsewhere)
        #expect(SavedLine.of(stop: .tooBig, last: nil) == .tooBig)
        #expect([0, 1, 2, 3, 9].map(SavedLine.pause) == [30, 30, 120, 600, 600])
    }
}
