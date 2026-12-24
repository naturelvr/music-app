import Testing
@testable import BrowseLogic

struct SameSongTests {
    private struct Copy: Equatable {
        let id: String
        let title: String
        var artist = "A"
        var liked = false
    }

    private func key(_ copy: Copy) -> String { SameSong.key(title: copy.title, artist: copy.artist) }

    @Test("Copies of one song have the same key")
    func sameKey() {
        let song = SameSong.key(title: "Flashing Lights", artist: "Kanye West")
        #expect(SameSong.key(title: "Flashing Lights (feat. Dwele)", artist: "Kanye West") == song)
        #expect(SameSong.key(title: "flashing lights", artist: "Kanye West & Dwele", album: "Graduation") == song)
        #expect(SameSong.key(title: "Don’t Speak", artist: "No Doubt") == SameSong.key(title: "Don't Speak", artist: "No Doubt"))
    }

    @Test("Other versions, songs and artists stay apart")
    func otherKeys() {
        let song = SameSong.key(title: "505", artist: "Arctic Monkeys")
        #expect(SameSong.key(title: "505 (Live)", artist: "Arctic Monkeys") != song)
        #expect(SameSong.key(title: "505 (Remix)", artist: "Arctic Monkeys") != song)
        #expect(SameSong.key(title: "505", artist: "Arctic Monkeys", album: "Live at the Royal Albert Hall") != song)
        #expect(SameSong.key(title: "505", artist: "Ramma") != song)
        #expect(SameSong.key(title: "Fireside", artist: "Arctic Monkeys") != song)
    }

    @Test("The first artist, however it is written")
    func artist() {
        #expect(SameSong.artistKey("Kendrick Lamar & SZA") == SameSong.artistKey("kendrick lamar"))
        #expect(SameSong.artistKey("Beyoncé, JAY-Z") == SameSong.artistKey("Beyonce"))
        #expect(SameSong.artistKey("SZA") != SameSong.artistKey("Kendrick Lamar"))
    }

    @Test("An album is one, however a service writes it (0.51.0)")
    func albums() {
        let key = SameSong.albumKey("21", artist: "Adele")
        #expect(SameSong.albumKey("21 (Remastered)", artist: "ADELE") == key)
        #expect(SameSong.albumKey("21", artist: "Nobody") != key)
        #expect(SameSong.albumKey("Hello - Single", artist: "Adele") == SameSong.albumKey("Hello", artist: "Adele, Somebody"))
        #expect(SameSong.isNamedAfter("Hello (feat. Somebody)", album: "Hello - Single"))
        #expect(!SameSong.isNamedAfter("Hello", album: "25"))
    }

    @Test("One group per song in the first copy's place, the liked copy shown")
    func groups() {
        let list = [Copy(id: "1", title: "505"), Copy(id: "2", title: "Les"), Copy(id: "3", title: "505", liked: true),
                    Copy(id: "4", title: "Les")]
        let groups = SameSong.groups(list, key: key, isLiked: \.liked)
        #expect(groups.map(\.shown.id) == ["3", "2"])
        #expect(groups.map { $0.copies.map(\.id) } == [["1", "3"], ["2", "4"]])
    }

    @Test("Recent searches: a song already there keeps its place")
    func placement() {
        let list = [Copy(id: "1", title: "Les"), Copy(id: "2", title: "505"), Copy(id: "3", title: "Knee Socks", liked: true)]
        func place(_ copy: Copy) -> SameSong.Placement {
            SameSong.placement(of: copy, in: list, key: key, isLiked: \.liked)
        }
        #expect(place(Copy(id: "9", title: "Fireside")) == .top)
        #expect(place(Copy(id: "2", title: "505")) == .replace(1))
        #expect(place(Copy(id: "9", title: "505")) == .replace(1))
        #expect(place(Copy(id: "9", title: "Knee Socks")) == .keep)
        #expect(place(Copy(id: "3", title: "Knee Socks", liked: true)) == .replace(2))
    }
}
